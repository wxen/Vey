// SPDX-License-Identifier: MIT
#include "platform.h"
#include "photo.h"
#include <wincodec.h>
#include <shobjidl.h>
#include <propvarutil.h>
#include <algorithm>
#include <cmath>
#include <fstream>
#include <vector>

namespace vey::windows {
namespace {
void require(bool supported) {
    if (!supported) throw std::runtime_error("image");
}
void done(HRESULT value) {require(SUCCEEDED(value));}
void bounded(bool valid) {if(!valid) throw std::runtime_error("image_large");}

struct WorkerCOM {
    WorkerCOM() {done(CoInitializeEx(nullptr,COINIT_MULTITHREADED));}
    ~WorkerCOM() {CoUninitialize();}
};

unsigned orientation(IWICBitmapFrameDecode* frame) {
    ComPtr<IWICMetadataQueryReader> reader;
    if(FAILED(frame->GetMetadataQueryReader(reader.GetAddressOf())))return 1;
    for (auto tag : {L"/app1/ifd/{ushort=274}",L"/ifd/{ushort=274}",L"/eXIf/ifd/{ushort=274}"}) {
        PROPVARIANT value{};
        bool found=SUCCEEDED(reader->GetMetadataByName(tag,&value));
        unsigned mode=found && value.vt==VT_UI2 ? value.uiVal : 0;
        PropVariantClear(&value);
        if (mode>=1 && mode<=8) return mode;
    }
    return 1;
}

Bytes imageData(IWICImagingFactory* factory, IWICBitmapFrameDecode* frame,
                UINT width,UINT height,unsigned mode,UINT side,float quality) {
    double factor=std::min(1.0,static_cast<double>(side)/std::max(width,height));
    UINT w=std::max(1U,static_cast<UINT>(std::lround(width*factor)));
    UINT h=std::max(1U,static_cast<UINT>(std::lround(height*factor)));
    UINT destW=mode>4?h:w, destH=mode>4?w:h;
    ComPtr<IWICBitmapScaler> scaler;
    done(factory->CreateBitmapScaler(scaler.GetAddressOf()));
    done(scaler->Initialize(frame,w,h,WICBitmapInterpolationModeFant));
    ComPtr<IWICFormatConverter> converter;
    done(factory->CreateFormatConverter(converter.GetAddressOf()));
    done(converter->Initialize(scaler.Get(),GUID_WICPixelFormat32bppPBGRA,WICBitmapDitherTypeNone,
        nullptr,0.0,WICBitmapPaletteTypeCustom));
    std::vector<BYTE> row(w*4),pixels(destW*destH*3);
    // Convert in scanlines. Flatten premultiplied alpha against white.
    for(UINT y=0;y<h;y++) {
        WICRect region{0,static_cast<INT>(y),static_cast<INT>(w),1};
        done(converter->CopyPixels(&region,w*4,static_cast<UINT>(row.size()),row.data()));
        for(UINT x=0;x<w;x++) {
            UINT dx=x,dy=y;
            switch(mode) {
                case 2:dx=w-1-x;break;
                case 3:dx=w-1-x;dy=h-1-y;break;
                case 4:dy=h-1-y;break;
                case 5:dx=y;dy=x;break;
                case 6:dx=h-1-y;dy=x;break;
                case 7:dx=h-1-y;dy=w-1-x;break;
                case 8:dx=y;dy=w-1-x;break;
                default:break;
            }
            auto* dst=&pixels[(dy*destW+dx)*3];
            const BYTE* src=&row[x*4];
            for(UINT channel=0;channel<3;channel++)
                dst[channel]=static_cast<BYTE>(std::min(255,src[channel]+255-src[3]));
        }
    }
    ComPtr<IStream> stream;
    done(CreateStreamOnHGlobal(nullptr,TRUE,stream.GetAddressOf()));
    ComPtr<IWICBitmapEncoder> encoder;
    done(factory->CreateEncoder(GUID_ContainerFormatJpeg,nullptr,encoder.GetAddressOf()));
    done(encoder->Initialize(stream.Get(),WICBitmapEncoderNoCache));
    ComPtr<IWICBitmapFrameEncode> encoded;
    ComPtr<IPropertyBag2> options;
    done(encoder->CreateNewFrame(encoded.GetAddressOf(),options.GetAddressOf()));
    if (options) {
        PROPBAG2 option{};
        wchar_t label[]=L"ImageQuality";
        option.pstrName=label;
        VARIANT value{};
        value.vt=VT_R4;value.fltVal=quality;
        done(options->Write(1,&option,&value));
    }
    done(encoded->Initialize(options.Get()));
    done(encoded->SetSize(destW,destH));
    WICPixelFormatGUID format=GUID_WICPixelFormat24bppBGR;
    done(encoded->SetPixelFormat(&format));
    require(format==GUID_WICPixelFormat24bppBGR);
    done(encoded->WritePixels(destH,destW*3,static_cast<UINT>(pixels.size()),pixels.data()));
    done(encoded->Commit());
    done(encoder->Commit());
    STATSTG stat{};
    done(stream->Stat(&stat,STATFLAG_NONAME));
    bounded(stat.cbSize.QuadPart<=8*1024*1024);
    Bytes output(static_cast<size_t>(stat.cbSize.QuadPart),'\0');
    LARGE_INTEGER begin{};
    done(stream->Seek(begin,STREAM_SEEK_SET,nullptr));
    ULONG count=0;
    done(stream->Read(output.data(),static_cast<ULONG>(output.size()),&count));
    require(count==output.size());
    return output;
}
} // namespace

fs::path selectPhoto(HWND owner) {
    ComPtr<IFileOpenDialog> picker;
    done(CoCreateInstance(CLSID_FileOpenDialog,nullptr,CLSCTX_INPROC_SERVER,IID_IFileOpenDialog,
        reinterpret_cast<void**>(picker.GetAddressOf())));
    FILEOPENDIALOGOPTIONS flags{};
    done(picker->GetOptions(&flags));
    done(picker->SetOptions(flags|FOS_FORCEFILESYSTEM|FOS_FILEMUSTEXIST|FOS_NOCHANGEDIR|
                            FOS_DONTADDTORECENT|FOS_NODEREFERENCELINKS));
    COMDLG_FILTERSPEC items[]={{L"JPEG, PNG",L"*.jpeg;*.jpg;*.png"}};
    done(picker->SetFileTypes(1,items));
    if(FAILED(picker->Show(owner))) throw std::runtime_error("cancelled");
    ComPtr<IShellItem> item;
    done(picker->GetResult(item.GetAddressOf()));
    PWSTR path=nullptr;
    done(item->GetDisplayName(SIGDN_FILESYSPATH,&path));
    fs::path result(path);
    CoTaskMemFree(path);
    return result;
}

Json preparePhoto(const std::string& token,const fs::path& path) {
    WorkerCOM com;
    // Scope the decoder to the exact file the native picker selected.
    require(path.is_absolute() && path.native().rfind(L"\\\\",0)!=0);
    auto drive=GetDriveTypeW(path.root_path().c_str());
    require(drive==DRIVE_FIXED || drive==DRIVE_REMOVABLE || drive==DRIVE_RAMDISK);
    auto size=fs::file_size(path);
    bounded(size>0 && size<=photo::maxInput);
    std::vector<BYTE> input(static_cast<size_t>(size));
    std::ifstream stream(path,std::ios::binary);
    require(stream.good() && stream.read(reinterpret_cast<char*>(input.data()),
            static_cast<std::streamsize>(size)).good());
    ComPtr<IWICImagingFactory> factory;
    done(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_IWICImagingFactory,
        reinterpret_cast<void**>(factory.GetAddressOf())));
    ComPtr<IWICStream> source;
    done(factory->CreateStream(source.GetAddressOf()));
    done(source->InitializeFromMemory(input.data(),static_cast<DWORD>(input.size())));
    ComPtr<IWICBitmapDecoder> decoder;
    done(factory->CreateDecoderFromStream(source.Get(),nullptr,WICDecodeMetadataCacheOnDemand,decoder.GetAddressOf()));
    GUID kind{};
    done(decoder->GetContainerFormat(&kind));
    require(kind==GUID_ContainerFormatPng || kind==GUID_ContainerFormatJpeg);
    UINT count=0;
    done(decoder->GetFrameCount(&count));
    require(count==1);
    ComPtr<IWICBitmapFrameDecode> frame;
    done(decoder->GetFrame(0,frame.GetAddressOf()));
    UINT w=0,h=0;
    done(frame->GetSize(&w,&h));
    bounded(w && h && std::max(w,h)<=8192 && static_cast<uint64_t>(w)*h<=36000000);
    auto mode=orientation(frame.Get());
    auto encoded=imageData(factory.Get(),frame.Get(),w,h,mode,1536,0.84f);
    if(encoded.size()>photo::maxOutput) encoded=imageData(factory.Get(),frame.Get(),w,h,mode,1024,0.72f);
    bounded(encoded.size()<=photo::maxOutput);
    return photo::stage(token,encoded,imageData(factory.Get(),frame.Get(),w,h,mode,192,0.76f));
}
} // namespace vey::windows
