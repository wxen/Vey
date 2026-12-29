// SPDX-License-Identifier: MIT
#pragma once
#include "recording-audio.h"

namespace vey::windows::recording {
class WindowsDevice {
    WindowsHost& host;
    const HWND& window;

    static fs::path folder() {return directory()/L"records";}
    static void regular(const fs::path& path) {
        if (!fs::exists(path)) return;
        DWORD flags=GetFileAttributesW(path.c_str());
        require(flags!=INVALID_FILE_ATTRIBUTES &&
                !(flags&(FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DIRECTORY)),"recording_io");
    }
    bool visible() const {return GetForegroundWindow()==window && !IsIconic(window);}
public:
    WindowsDevice(WindowsHost& host,const HWND& window):host(host),window(window) {}
    bool initialize() {return SUCCEEDED(CoInitializeEx(nullptr,COINIT_MULTITHREADED));}
    void uninitialize() {CoUninitialize();}
    bool exists(const std::string& name) {return fs::exists(folder()/wide(name));}
    std::string read(const std::string& name) {
        regular(folder()/wide(name));
        return host.read(name);
    }
    void write(const std::string& name,const std::string& bytes) {
        auto path=folder()/wide(name);
        regular(path);
        regular(path+=L".pending");
        host.write(name,bytes);
    }
    void erase(const std::string& name) {
        regular(folder()/wide(name));
        host.erase(name);
    }
    std::vector<std::string> names() {
        std::vector<std::string> list;
        for (const auto& entry : fs::directory_iterator(folder())) {
            auto name=entry.path().filename().native();
            if (name.size()<=80 && name.rfind(L"voice1_",0)==0 &&
                name.find_first_not_of(L"0123456789abcdefvoic_")==std::wstring::npos)
                list.push_back(utf8(name));
        }
        return list;
    }
    void clearPending() {
        for (const auto& entry : fs::directory_iterator(folder())) {
            auto path=entry.path();
            if (path.extension()!=L".pending") continue;
            auto stem=path.stem().native();
            if (stem==L"voice_retention_v1" ||
                (stem.size()<=80 && stem.rfind(L"voice1_",0)==0 && Clip::parse(utf8(stem)))) {
                regular(path);
                fs::remove(path);
            }
        }
    }
    std::string nonce() {
        GUID id{};
        require(SUCCEEDED(CoCreateGuid(&id)),"recording_io");
        std::string text;
        constexpr auto hex="0123456789abcdef";
        for (size_t i=0;i<sizeof(id);i++) {
            auto b=reinterpret_cast<const unsigned char*>(&id)[i];
            text+=hex[b>>4];
            text+=hex[b&15];
        }
        return text;
    }
    void record(Take& take,const Check& stop,const Progress& progress) {
        capture(take,[&]{return stop() || !visible();},progress);
    }
    void play(const Take& take,const Check& stop) {
        playback(take,[&]{return stop() || !visible();});
    }
    bool supported(const std::string& locale) {
        try {return desktopEngine(locale).Get()!=nullptr;}
        catch (...) {return false;}
    }
    std::string transcribe(const Take& take,const std::string& locale,const Check& cancelled) {
        return recognize(take,locale,[&]{return cancelled() || !visible();});
    }
};
} // namespace vey::windows::recording
