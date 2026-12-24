// SPDX-License-Identifier: MIT
#include "platform.h"
#include "transfer-file.h"
#include <dpapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <fstream>
#include <stdexcept>
#include <vector>

namespace vey::windows {

namespace {
void ensure(bool value) {
    if (!value) throw std::runtime_error("platform");
}
struct Data {
    DATA_BLOB value{};
    ~Data() {
        if (value.pbData) {
            SecureZeroMemory(value.pbData,value.cbData);
            LocalFree(value.pbData);
        }
    }
};
DATA_BLOB blob(const std::string& bytes) {
    return {static_cast<DWORD>(bytes.size()),reinterpret_cast<BYTE*>(const_cast<char*>(bytes.data()))};
}
fs::path record(const std::string& name) {
    ensure(!name.empty() && name.size() <= 80 && name.find_first_not_of(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")==std::string::npos);
    return directory()/L"records"/wide(name);
}
std::string load(const fs::path& path,std::size_t maxBytes) {
    auto count = fs::file_size(path);
    ensure(count <= maxBytes);
    std::string data(static_cast<std::size_t>(count),'\0');
    std::ifstream file(path,std::ios::binary);
    ensure(file.good() && file.read(data.data(),static_cast<std::streamsize>(count)).good());
    return data;
}
} // namespace

std::wstring wide(std::string_view text) {
    if (text.empty()) return {};
    int count = MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text.data(),static_cast<int>(text.size()),nullptr,0);
    ensure(count>0);
    std::wstring result(count,L'\0');
    ensure(MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text.data(),static_cast<int>(text.size()),
                              result.data(),count)==count);
    return result;
}
std::string utf8(std::wstring_view text) {
    if (text.empty()) return {};
    int count = WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,text.data(),static_cast<int>(text.size()),
                                    nullptr,0,nullptr,nullptr);
    ensure(count>0);
    std::string result(count,'\0');
    ensure(WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,text.data(),static_cast<int>(text.size()),
                               result.data(),count,nullptr,nullptr)==count);
    return result;
}

fs::path directory() {
    static auto root=[]{
        PWSTR raw = nullptr;
        ensure(SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData,KF_FLAG_CREATE,nullptr,&raw)));
        fs::path path(raw);
        CoTaskMemFree(raw);
        path /= L"Vey";
        fs::create_directories(path/L"records");
        return path;
    }();
    return root;
}
fs::path executableDir() {
    std::wstring path(32768,L'\0');
    auto n=GetModuleFileNameW(nullptr,path.data(),static_cast<DWORD>(path.size()));
    ensure(n>0 && n<path.size());
    path.resize(n);
    return fs::path(path).parent_path();
}

Bytes WindowsHost::read(const std::string& name) {
    auto path = record(name);
    if (!fs::exists(path)) return {};
    auto bytes=load(path,12*1024*1024);
    auto salt = blob(name), encoded = blob(bytes);
    Data clear;
    ensure(CryptUnprotectData(&encoded,nullptr,&salt,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&clear.value));
    return {reinterpret_cast<char*>(clear.value.pbData),clear.value.cbData};
}
void WindowsHost::write(const std::string& name,const Bytes& bytes) {
    auto path=record(name);
    auto pending=path;
    pending += L".pending";
    auto salt = blob(name), clear = blob(bytes);
    Data encoded;
    ensure(CryptProtectData(&clear,L"Vey",&salt,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&encoded.value));
    auto file=CreateFileW(pending.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
    ensure(file != INVALID_HANDLE_VALUE);
    DWORD written=0;
    bool ok = WriteFile(file,encoded.value.pbData,encoded.value.cbData,&written,nullptr) &&
              written==encoded.value.cbData && FlushFileBuffers(file);
    CloseHandle(file);
    ensure(ok && MoveFileExW(pending.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH));
}
void WindowsHost::erase(const std::string& name) {
    auto path=record(name);
    fs::remove(path);
    path += L".pending";
    fs::remove(path);
}

void clipboard(HWND owner,const std::string& text) {
    auto value = wide(text);
    size_t bytes = (value.size()+1)*sizeof(wchar_t);
    HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE,bytes);
    ensure(memory!=nullptr);
    auto ptr=GlobalLock(memory);
    if (!ptr) {GlobalFree(memory);ensure(false);}
    std::memcpy(ptr,value.c_str(),bytes);
    GlobalUnlock(memory);
    if (!OpenClipboard(owner)) {GlobalFree(memory);ensure(false);}
    bool ok = EmptyClipboard() && SetClipboardData(CF_UNICODETEXT,memory);
    CloseClipboard();
    if (!ok) GlobalFree(memory);
    ensure(ok);
}

std::string selectFile(HWND owner,bool writing,const std::string& text,bool encrypted) {
    if (writing && encrypted && !transfer::valid(text)) throw std::runtime_error("transferInvalid");
    ComPtr<IFileDialog> dialog;
    auto cls = writing ? CLSID_FileSaveDialog : CLSID_FileOpenDialog;
    ensure(SUCCEEDED(CoCreateInstance(cls,nullptr,CLSCTX_INPROC_SERVER,IID_IFileDialog,
                                      reinterpret_cast<void**>(dialog.GetAddressOf()))));
    FILEOPENDIALOGOPTIONS opts{};
    ensure(SUCCEEDED(dialog->GetOptions(&opts)));
    ensure(SUCCEEDED(dialog->SetOptions(opts|FOS_FORCEFILESYSTEM|FOS_DONTADDTORECENT|FOS_NOCHANGEDIR|
                       (writing ? FOS_OVERWRITEPROMPT : FOS_FILEMUSTEXIST))));
    COMDLG_FILTERSPEC filter[]={{writing ? L"Markdown" : L"UTF-8",
        writing ? L"*.md" : L"*.txt;*.md;*.csv;*.json;*.xml;*.py;*.js;*.cpp;*.log"}};
    const COMDLG_FILTERSPEC transferFilter[]={{L"Vey",L"*.veytransfer"}};
    ensure(SUCCEEDED(dialog->SetFileTypes(1,encrypted ? transferFilter : filter)));
    if (writing) {
        ensure(SUCCEEDED(dialog->SetDefaultExtension(encrypted ? L"veytransfer" : L"md")));
        ensure(SUCCEEDED(dialog->SetFileName(encrypted ? L"Vey.veytransfer" : L"Vey.md")));
    }
    if (FAILED(dialog->Show(owner))) throw std::runtime_error("cancelled");
    ComPtr<IShellItem> item;
    ensure(SUCCEEDED(dialog->GetResult(item.GetAddressOf())));
    PWSTR raw=nullptr;
    ensure(SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH,&raw)));
    fs::path path(raw);
    CoTaskMemFree(raw);
    if (!encrypted && transfer::protectedName(path.filename().native()))
        throw std::runtime_error("transferWrongPicker");
    if (writing) {
        std::ofstream file(path,std::ios::binary);
        file.write(text.data(),static_cast<std::streamsize>(text.size()));
        file.close();
        ensure(!file.fail());
        return {};
    }
    if (encrypted) {
        if (fs::file_size(path)>transfer::limit) throw std::runtime_error("transferLarge");
        auto bytes=load(path,transfer::limit);
        if (!transfer::valid(bytes)) throw std::runtime_error("transferInvalid");
        return bytes;
    }
    if (fs::file_size(path)>256*1024) throw std::runtime_error("large");
    auto bytes=load(path,256*1024);
    if (bytes.find('\0')!=std::string::npos) throw std::runtime_error("file");
    if (transfer::containsEnvelope(bytes)) throw std::runtime_error("transferWrongPicker");
    wide(bytes);
    return bytes;
}
} // namespace vey::windows
