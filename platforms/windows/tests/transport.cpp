// SPDX-License-Identifier: MIT
// Credential-free Windows transport probe. Only public catalog status and
// package shape are displayed. Run this separately from the release app.
#include "platform.h"
#include <curl/curl.h>
#include <sstream>

using namespace vey::windows;
int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR,int) {
    if (curl_global_init(CURL_GLOBAL_DEFAULT)!=CURLE_OK) return 1;
    auto* handle=curl_easy_init();
    if (!handle) return 2;
    std::wostringstream report;
    report<<L"Build check for removed .netrc option: "
          <<static_cast<int>(curl_easy_setopt(handle,CURLOPT_NETRC,static_cast<long>(CURL_NETRC_IGNORED)))
          <<L"\n";
    curl_easy_cleanup(handle);
    const char* addresses[]={
        "https://raw.githubusercontent.com/wxen/vey-plugins/main/index.json",
        "https://gitee.com/wxever/vey-plugins/raw/main/index.json"
    };
    bool usable=false;
    WindowsHost host([](std::string){});
    std::atomic_bool stop{false};
    for (int i=0;i<2;i++) {
        Request req{"probe","GET",addresses[i],Json::object(),{},{}};
        std::string data;
        auto result=host.request(req,[&](std::string_view piece){
            if(data.size()+piece.size()>512*1024) return false;
            data.append(piece);
            return true;
        },stop);
        auto payload=Json::parse(data,nullptr,false);
        bool valid=result.status==200 && result.error.empty() && payload.is_object() &&
                   payload.value("schema",0)==1 && payload.contains("plugins") && payload["plugins"].is_array();
        usable |= valid;
        report<<(i==0?L"GitHub":L"Gitee")<<L": HTTP "<<result.status<<L" / "
              <<wide(result.error)<<L" / "<<data.size()<<L" bytes / "<<(valid?L"valid":L"unavailable")<<L"\n";
    }
    curl_global_cleanup();
    MessageBoxW(nullptr,report.str().c_str(),L"Vey transport check",MB_OK|MB_SETFOREGROUND);
    return usable?0:3;
}
