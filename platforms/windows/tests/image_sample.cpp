// SPDX-License-Identifier: MIT
// Local integration fixture for the product's WIC encoder and provider codecs.
// Both the picture and the provider response originate in this test process.
#include "platform.h"
#include "photo.h"
#include <gdiplus.h>
#include <wincrypt.h>
#include <fstream>
#include <map>

namespace vey::windows {
namespace {
struct GraphicsSession {
    ULONG_PTR token=0;
    GraphicsSession() {
        Gdiplus::GdiplusStartupInput input;
        if(Gdiplus::GdiplusStartup(&token,&input,nullptr)!=Gdiplus::Ok)
            throw std::runtime_error("GDI startup");
    }
    ~GraphicsSession(){Gdiplus::GdiplusShutdown(token);}
};

std::map<std::string,Bytes> records;
const char* locales[]={"en","zh","ja"};
const char* labels[]={"Local demo","本地演示","ローカルデモ"};
const char* answers[]={"The upper half is teal. The lower half is coral.",
    "上半部分是青绿色，下半部分是珊瑚红。","上半分は青緑色で、下半分はコーラルレッドです。"};
std::atomic<int> current{0},sent{0};
fs::path selected;

Bytes createJPEG() {
    GraphicsSession session;
    Gdiplus::Bitmap image(2400,1200,PixelFormat24bppRGB);
    {
        Gdiplus::Graphics canvas(&image);
        Gdiplus::SolidBrush red(Gdiplus::Color(255,242,86,61));
        canvas.Clear(Gdiplus::Color(255,21,151,138));
        canvas.FillRectangle(&red,1200,0,1200,1200);
    }
    ComPtr<IStream> stream;
    if(FAILED(CreateStreamOnHGlobal(nullptr,TRUE,stream.GetAddressOf())))return {};
    const CLSID jpeg={0x557cf401,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
    if(image.Save(stream.Get(),&jpeg,nullptr)!=Gdiplus::Ok)return {};
    STATSTG info{};
    if(FAILED(stream->Stat(&info,STATFLAG_NONAME)) || info.cbSize.QuadPart>1024*1024)return {};
    Bytes raw(static_cast<size_t>(info.cbSize.QuadPart),'\0');
    LARGE_INTEGER start{};
    ULONG count=0;
    if(FAILED(stream->Seek(start,STREAM_SEEK_SET,nullptr)) ||
       FAILED(stream->Read(raw.data(),static_cast<ULONG>(raw.size()),&count)) || count!=raw.size()) return {};
    // A synthetic EXIF orientation 6 and test camera marker. No user data.
    const unsigned char exif[]={
        'E','x','i','f',0,0,'I','I',42,0,8,0,0,0,2,0,
        15,1,2,0,19,0,0,0,38,0,0,0,
        18,1,3,0,1,0,0,0,6,0,0,0,0,0,0,0,
        'V','E','Y','S','Y','N','T','H','E','T','I','C','M','A','R','K','E','R',0
    };
    Bytes addition("\xff\xe1\x00",3);
    addition.push_back(static_cast<char>(sizeof(exif)+2));
    addition.append(reinterpret_cast<const char*>(exif),sizeof(exif));
    raw.insert(2,addition);
    return raw;
}

bool verifyJPEG(const std::string& inlineURL) {
    const std::string head="data:image/jpeg;base64,";
    if(inlineURL.rfind(head,0)!=0)return false;
    auto encoded=inlineURL.substr(head.size());
    DWORD size=0;
    if(!CryptStringToBinaryA(encoded.c_str(),0,CRYPT_STRING_BASE64,nullptr,&size,nullptr,nullptr) ||
       size>photo::maxOutput) return false;
    Bytes data(size,'\0');
    if(!CryptStringToBinaryA(encoded.c_str(),0,CRYPT_STRING_BASE64,
                            reinterpret_cast<BYTE*>(data.data()),&size,nullptr,nullptr))return false;
    data.resize(size);
    if(data.find("VEYSYNTHETICMARKER")!=Bytes::npos ||
       photo::strip(data,photo::maxOutput,photo::maxSide).pixels!=data)return false;
    GraphicsSession session;
    ComPtr<IStream> stream;
    if(FAILED(CreateStreamOnHGlobal(nullptr,TRUE,stream.GetAddressOf())))return false;
    ULONG written=0;
    LARGE_INTEGER start{};
    if(FAILED(stream->Write(data.data(),size,&written)) || written!=size ||
       FAILED(stream->Seek(start,STREAM_SEEK_SET,nullptr)))return false;
    Gdiplus::Bitmap image(stream.Get());
    if(image.GetWidth()!=768 || image.GetHeight()!=1536)return false;
    Gdiplus::Color top,bottom;
    return image.GetPixel(200,200,&top)==Gdiplus::Ok && image.GetPixel(200,1300,&bottom)==Gdiplus::Ok &&
           top.GetR()<60 && bottom.GetR()>200;
}
} // namespace

Bytes WindowsHost::read(const std::string& name) {return records[name];}
void WindowsHost::write(const std::string& name,const Bytes& data) {records[name]=data;}
void WindowsHost::erase(const std::string& name) {records.erase(name);}
Response WindowsHost::request(const Request& req,const Sink& sink,const std::atomic_bool& cancelled) {
    if(cancelled || !req.proxy.empty() || req.headers.contains("Authorization") ||
       req.url!="https://demo.invalid/v1/chat/completions")return {403,0,{},{}};
    auto body=Json::parse(req.body);
    const auto& last=body.at("messages").back().at("content");
    const int index=sent++;
    if(index==0) {
        if(!last.is_array() || last.size()!=2 ||
            !verifyJPEG(last.at(1).at("image_url").at("url")))return {422,0,{},{}};
    } else if(index>4 || !last.is_string() || req.body.find("data:image/")!=Bytes::npos)
        return {422,0,{},{}};
    std::string answer=index==0?answers[current.load()]:"OK";
    if(index==2)answer="The LANTERN73 gate is QUARTZ-9284.";
    if(index==3) {
        answer.clear();
        while(answer.size()<106000)answer+="An unrelated entry about the weather. ";
    }
    if(index==4) {
        const auto& query=last.get_ref<const std::string&>();
        if (query.find("QUARTZ-9284")==std::string::npos ||
            query.find("Which gate for LANTERN73?")==std::string::npos)return {422,0,{},{}};
        const auto& messages=body.at("messages");
        for (size_t i=0; i+1<messages.size(); ++i)
            if(messages.at(i).dump().find("QUARTZ-9284")!=Bytes::npos)return {422,0,{},{}};
        answer="Earlier evidence present";
    }
    Json choice{{"index",0},{"delta",{{"content",answer}}},{"finish_reason","stop"}};
    sink("data: "+Json{{"choices",Json::array({choice})}}.dump()+"\n\ndata: [DONE]\n\n");
    return {200,0,{},{}};
}
bool prepareSample(int locale) {
    if (locale==0) {
        auto path=executableDir()/L"SampleScreenshots";
        fs::create_directories(path);
        selected=path/(L"test-"+std::to_wstring(GetCurrentProcessId())+L".jpg");
        if (fs::exists(selected)) return false;
        auto jpeg=createJPEG();
        if (jpeg.empty())return false;
        std::ofstream out(selected,std::ios::binary);
        out.write(jpeg.data(),jpeg.size());
        out.close();
        if (!out.good())return false;
    }
    sent=0;
    current=locale;
    records.clear();
    WindowsHost host([](std::string){});
    Json service{{"id","sample"},{"provider","openai"},{"name",labels[locale]},
        {"baseURL","https://demo.invalid/v1"},{"model","image-fixture"},{"stream",true},{"images",true}};
    Json save{{"op","service.save"},{"id","setup"},{"value",service}};
    auto saved=Json::parse(vey::client::run(host,save.dump()));
    if(!saved.value("ok",false))return false;
    records["data-prefs"]=Json{{"language",locales[locale]},{"model","sample"}}.dump();
    return true;
}
fs::path samplePicture(){return selected;}
bool sampleCount(int desired){return sent==desired;}
void sampleReport(const char* outcome) {
    std::ofstream log(executableDir()/L"SampleScreenshots"/L"test-results.txt",std::ios::app);
    log<<locales[current.load()]<<" "<<outcome<<" "<<sent<<'\n';
}
void sampleCleanup() {
    std::error_code ec;
    if(!selected.empty() && selected.parent_path()==executableDir()/L"SampleScreenshots")
        fs::remove(selected,ec);
}
} // namespace vey::windows
