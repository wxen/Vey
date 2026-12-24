// SPDX-License-Identifier: MIT
// Manual application screenshot for a dedicated empty test profile.
// Only accepts the fixed Vey window owned by the sibling Vey.exe. No whole-screen
// capture, command parameters, input injection, background capture or network.
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <dwmapi.h>
#include <gdiplus.h>
#include <array>
#include <filesystem>
#include <string>

namespace fs=std::filesystem;
namespace {
constexpr int width=1536, height=960;
bool owned(HWND window,const fs::path& app) {
    DWORD process=0;
    if (!window || !GetWindowThreadProcessId(window,&process)) return false;
    HANDLE handle=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,process);
    if (!handle) return false;
    std::wstring location(32768,L'\0');
    DWORD size=static_cast<DWORD>(location.size());
    bool ok=QueryFullProcessImageNameW(handle,0,location.data(),&size);
    CloseHandle(handle);
    location.resize(size);
    return ok && fs::equivalent(fs::path(location),app);
}
bool clearView(HWND window) {
    if(GetForegroundWindow()!=window || !IsWindowVisible(window) || IsIconic(window)) return false;
    POINT point{};
    if (!ClientToScreen(window,&point)) return false;
    for(int y=0;y<=6;++y) for(int x=0;x<=8;++x) {
        POINT sample{point.x+1+x*(width-3)/8,point.y+1+y*(height-3)/6};
        if (GetAncestor(WindowFromPoint(sample),GA_ROOT)!=window) return false;
    }
    return true;
}
bool save(HWND window,const fs::path& target) {
    // WebView2 is composited. GetDC(window) alone can yield an empty white
    // surface. Read only the verified, visible Vey client rectangle.
    POINT origin{};
    if (!ClientToScreen(window,&origin) || !clearView(window)) return false;
    HDC local=GetDC(nullptr);
    if (!local) return false;
    HDC dc=CreateCompatibleDC(local);
    HBITMAP dib=CreateCompatibleBitmap(local,width,height);
    HGDIOBJ old=SelectObject(dc,dib);
    bool ok=dib && old && BitBlt(dc,0,0,width,height,local,origin.x,origin.y,SRCCOPY);
    if (old) SelectObject(dc,old);
    DeleteDC(dc);
    ReleaseDC(nullptr,local);
    if (ok && clearView(window)) {
        Gdiplus::Bitmap image(dib,nullptr);
        const CLSID png={0x557cf406,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
        ok=image.GetLastStatus()==Gdiplus::Ok && image.Save(target.c_str(),&png,nullptr)==Gdiplus::Ok;
    } else ok=false;
    if (dib) DeleteObject(dib);
    return ok;
}
int grab() {
    std::wstring path(32768,L'\0');
    auto n=GetModuleFileNameW(nullptr,path.data(),static_cast<DWORD>(path.size()));
    if (!n || n>=path.size()) return 1;
    path.resize(n);
    auto folder=fs::path(path).parent_path();
    auto window=FindWindowW(L"Vey.Windows.Host",L"Vey");
    if (!owned(window,folder/L"Vey.exe")) return 2;
    auto evidence=folder/L"AppScreenshots";
    fs::create_directories(evidence);
    fs::path output;
    for (int i=1;i<=50;++i) {
        auto candidate=evidence/(L"Vey-"+std::to_wstring(i)+L".png");
        if (!fs::exists(candidate)) {output=candidate;break;}
    }
    if(output.empty()) return 3;
    MONITORINFO info{sizeof(info)};
    if(!GetMonitorInfoW(MonitorFromWindow(window,MONITOR_DEFAULTTONEAREST),&info))return 4;
    RECT frame{0,0,width,height};
    if(!AdjustWindowRectExForDpi(&frame,static_cast<DWORD>(GetWindowLongPtrW(window,GWL_STYLE)),FALSE,
        static_cast<DWORD>(GetWindowLongPtrW(window,GWL_EXSTYLE)),GetDpiForWindow(window)))return 5;
    int dx=frame.right-frame.left,dy=frame.bottom-frame.top;
    RECT area=info.rcWork;
    if (dx>area.right-area.left || dy>area.bottom-area.top) return 6;
    ShowWindow(window,SW_RESTORE);
    SetWindowPos(window,HWND_TOP,(area.left+area.right-dx)/2,(area.top+area.bottom-dy)/2,dx,dy,0);
    SetForegroundWindow(window);
    // Let the renderer and compositor finish the size transition.
    Sleep(500);
    DwmFlush();
    RECT client{};
    if (!GetClientRect(window,&client)||client.right!=width||client.bottom!=height) return 7;
    if (!owned(window,folder/L"Vey.exe") || !clearView(window)) return 8;
    return save(window,output)?0:9;
}
LRESULT CALLBACK events(HWND frame,UINT msg,WPARAM wp,LPARAM lp) {
    if(msg==WM_CREATE) {
        CreateWindowW(L"BUTTON",L"Capture Vey",WS_TABSTOP|WS_VISIBLE|WS_CHILD|BS_PUSHBUTTON,
            10,10,166,42,frame,reinterpret_cast<HMENU>(1),GetModuleHandleW(nullptr),nullptr);
        return 0;
    }
    if(msg==WM_COMMAND && LOWORD(wp)==1 && HIWORD(wp)==BN_CLICKED) {
        int result=11;
        try {result=grab();} catch (...) {}
        std::wstring status=result==0?L"Saved":L"Failed "+std::to_wstring(result);
        SetWindowTextW(frame,(std::wstring(L"Vey QA · ")+status).c_str());
        return 0;
    }
    if(msg==WM_DESTROY){PostQuitMessage(0);return 0;}
    return DefWindowProcW(frame,msg,wp,lp);
}
int run() {
    RECT workspace{};
    SystemParametersInfoW(SPI_GETWORKAREA,0,&workspace,0);
    if(workspace.right-workspace.left<2200 || workspace.bottom-workspace.top<1100) return 2;
    WNDCLASSW wc{};
    wc.hInstance=GetModuleHandleW(nullptr);
    wc.lpfnWndProc=events;
    wc.hbrBackground=GetSysColorBrush(COLOR_WINDOW);
    wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);
    wc.lpszClassName=L"Vey.QA.Control";
    if(!RegisterClassW(&wc))return 3;
    HWND frame=CreateWindowW(wc.lpszClassName,L"Vey QA",WS_CAPTION|WS_SYSMENU|WS_VISIBLE,
        (workspace.left+workspace.right)/2+830,(workspace.top+workspace.bottom)/2-64,
        202,101,nullptr,nullptr,wc.hInstance,nullptr);
    if(!frame)return 4;
    MSG m{};
    while(GetMessageW(&m,nullptr,0,0)>0){TranslateMessage(&m);DispatchMessageW(&m);}
    return 0;
}
}
int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR,int) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    Gdiplus::GdiplusStartupInput input;
    ULONG_PTR token=0;
    if (Gdiplus::GdiplusStartup(&token,&input,nullptr)!=Gdiplus::Ok) return 10;
    int code=11;
    try {code=run();} catch (...) {}
    Gdiplus::GdiplusShutdown(token);
    return code;
}
