// SPDX-License-Identifier: MIT
#pragma once
#include <string>
#include <string_view>

namespace vey::local {

// This is an exact numeric route, never a DNS decision. The HTTP exception
// is limited to one OpenAI-compatible text path. TLS keeps OS verification.
inline bool matches(std::string_view url,bool http,bool request=false) {
    constexpr std::string_view plain="http://127.0.0.1:";
    constexpr std::string_view secure="https://127.0.0.1:";
    if(url.substr(0,secure.size())==secure)url.remove_prefix(secure.size());
    else if(http&&url.substr(0,plain.size())==plain)url.remove_prefix(plain.size());
    else return false;
    auto slash=url.find('/');
    auto port=url.substr(0,slash);
    if(port.empty()||port.size()>5||port[0]=='0')return false;
    unsigned value=0;
    for(char c:port) {
        if(c<'0'||c>'9')return false;
        value=value*10+static_cast<unsigned>(c-'0');
    }
    if(!value||value>65535)return false;
    if(slash==url.npos)return !request;
    return url.substr(slash)==(request?"/v1/chat/completions":"/v1");
}

inline bool reserved(std::string_view url) {
    if(url.substr(0,7)=="http://")return url.substr(0,17)=="http://127.0.0.1:";
    if(url.substr(0,8)!="https://")return false;
    url.remove_prefix(8);
    std::string name(url.substr(0,url.find_first_of(":/?#")));
    for(auto& c:name)if(c>='A'&&c<='Z')c+='a'-'A';
    if(name.empty()||name=="localhost"||name=="0.0.0.0"||
       (name.substr(0,2)=="0x"&&name.find_first_not_of("0123456789abcdefx.")==name.npos)||
       (name.size()>10&&name.compare(name.size()-10,10,".localhost")==0))return true;
    if(name.find_first_not_of("0123456789.")!=name.npos)return false;
    return name.substr(0,4)=="127."||name[0]=='0'||
        name.find('.')==name.npos||name.substr(0,5)=="0177.";
}
} // namespace vey::local
