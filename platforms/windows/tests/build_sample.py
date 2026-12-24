#!/usr/bin/env python3
"""Build a local-only Windows screenshot fixture outside release package assembly."""
from pathlib import Path
import argparse
import subprocess
import sys
import tempfile

HERE=Path(__file__).resolve().parent
WINDOWS=HERE.parent
SRC=WINDOWS/"src"
ROOT=WINDOWS.parents[1]
sys.path.insert(0,str(WINDOWS))
from dependencies import CURL_VERSION, WEBVIEW_VERSION


def once(text:str, marker:str, replacement:str)->str:
    if text.count(marker)!=1: raise RuntimeError("Update test shell integration for "+marker)
    return text.replace(marker,replacement)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--cache",type=Path,default=ROOT/".build/windows/dependencies")
    p.add_argument("--build",type=Path,default=ROOT/".build/windows")
    p.add_argument("--output",type=Path,required=True)
    mode=p.add_mutually_exclusive_group()
    mode.add_argument("--images",action="store_true",help="Exercise a generated image in the local test shell")
    mode.add_argument("--transfer",action="store_true",help="Exercise an isolated encrypted file round trip")
    args=p.parse_args()
    expected="VeyTransfer.exe" if args.transfer else "VeyPictures.exe" if args.images else "VeySample.exe"
    if args.output.name!=expected: p.error(f"Output filename must be {expected}")
    objects=args.build/"x64"
    webview=args.cache/f"webview2-{WEBVIEW_VERSION}"/"build/native/include"
    curl=args.cache/f"curl-{CURL_VERSION}"
    with tempfile.TemporaryDirectory(dir=args.build) as tmp:
        work=Path(tmp)
        records=(SRC/"records.cpp").read_text()
        a,b=records.index("Bytes WindowsHost::read("),records.index("void clipboard(")
        records=records[:a]+records[b:]
        records=once(records,'path /= L"Vey";','path /= L"VeyOfflineSample";')
        if args.transfer:
            import transfer_case
            records=transfer_case.file_bridge(records)
        (work/"sample-records.cpp").write_text(records)
        frame=(HERE/"window.cpp").read_text()
        frame=frame[:frame.index("LRESULT CALLBACK events(")]+"}\n"
        frame=frame.replace('L"Vey.exe"','L"VeySample.exe"').replace('L"Vey.Windows.Host"','L"Vey.Sample.Window"')
        frame=frame.replace('L"AppScreenshots"','L"SampleScreenshots"')
        frame=frame.replace("Sleep(500);","")
        frame+='''
namespace vey::windows {
bool prepareSample(int);
static int scene=0;
static bool snapshot() {
    Gdiplus::GdiplusStartupInput input;
    ULONG_PTR token=0;
    if(Gdiplus::GdiplusStartup(&token,&input,nullptr)!=Gdiplus::Ok)return false;
    auto result=grab();
    Gdiplus::GdiplusShutdown(token);
    return result==0;
}
}
'''
        app=(SRC/"main.cpp").read_text()
        app=app.replace('L"Vey.Windows.Host"','L"Vey.Sample.Window"')
        app=app.replace('Vey.NativeShell.v1','Vey.OfflineSample.v1')
        app=once(app,"    void initialize() {",'    void initialize() {\n        if(!prepareSample(0))throw std::runtime_error("sample");')
        app=once(app,'if (op=="ready") {','if (op=="ready") {\n                SetTimer(window,77,2200,nullptr);')
        app=once(app,'case WM_DESTROY:', '''case WM_TIMER:
                    if(wp==77) {
                        KillTimer(handle,77);
                        if (!snapshot() || ++scene>=3 || !prepareSample(scene))
                            PostMessageW(handle,WM_CLOSE,0,0);
                        else self->view->Reload();
                    }
                    return 0;
                case WM_DESTROY:''')
        app=once(app,"        ShowWindow(window,mode);",'''        RECT fixed{0,0,1536,960};
        AdjustWindowRectExForDpi(&fixed,WS_OVERLAPPEDWINDOW,FALSE,0,GetDpiForWindow(window));
        int dx=fixed.right-fixed.left,dy=fixed.bottom-fixed.top;
        SetWindowPos(window,HWND_TOP,(area.left+area.right-dx)/2,(area.top+area.bottom-dy)/2,dx,dy,0);
        ShowWindow(window,mode);''')
        app=app.replace('#include "platform.h"','#include "platform.h"\n'+frame)
        if args.images:
            import image_case
            app=image_case.integrate(app)
        if args.transfer: app=transfer_case.integrate(app)
        (work/"sample-main.cpp").write_text(app)
        # This test substitutes memory records and an offline transport. It
        # links neither the production network object nor the DPAPI record code.
        sources=[work/"sample-main.cpp",work/"sample-records.cpp",HERE/("image_sample.cpp" if args.images else "sample.cpp")]
        command=["x86_64-w64-mingw32-clang++","-std=c++17","-Os","-DNDEBUG","-DUNICODE","-D_UNICODE",
            "-D_WIN32_WINNT=0x0A00","-DNTDDI_VERSION=0x0A000006","-DCURL_STATICLIB","-I"+str(curl/"include"),
            "-I"+str(webview),"-I"+str(SRC),"-I"+str(ROOT/"vendor"),"-I"+str(ROOT/"platforms/shared/native"),
            "-static","-municode","-mwindows","-s",*sources,
            *[objects/(name+".o") for name in ["engine","agents","tools","ai_providers","photo"]],
            args.cache/f"curl-{CURL_VERSION}-x64"/"lib/libcurl.a",
            "-lsapi","-lwindowscodecs","-lole32","-loleaut32","-luuid","-ldwmapi","-lshell32","-lgdi32","-lgdiplus",
            "-ladvapi32","-lbcrypt","-lcrypt32","-lsecur32","-lws2_32","-liphlpapi","-o",args.output]
        subprocess.run(command,check=True)

if __name__=="__main__":
    main()
