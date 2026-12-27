// SPDX-License-Identifier: MIT
// Exercise the actual curl callback wiring with a memory-only transfer.
// This translation unit substitutes the transfer call. No socket is opened.
#include <curl/curl.h>
#include <cassert>
#include <cstring>
#include <iostream>
#include <string>
#include <type_traits>
#include <vector>

namespace fixture {
struct Reply {
    long status=200, timeout=0;
    bool direct=false, noRedirect=false, peer=false, hostname=false, fresh=false;
    bool approvedSocket=false, checkOptions=true;
    std::vector<std::string> headers{"Content-Type: text/html; charset=UTF-8\r\n"};
    std::vector<std::string> chunks{"<p>Read ", "this</p>"};
    std::vector<std::string> sent;
    CURLcode result=CURLE_OK;
    curl_write_callback body=nullptr, header=nullptr;
    void* userdata=nullptr;
};
Reply state;
int attempts=0;
template<class V> CURLcode option(CURL* curl,CURLoption key,V value) {
    if constexpr(std::is_same_v<V,long>) {
        if(key==CURLOPT_SSL_VERIFYPEER)state.peer=value==1;
        if(key==CURLOPT_SSL_VERIFYHOST)state.hostname=value==2;
        if(key==CURLOPT_FOLLOWLOCATION)state.noRedirect=value==0;
        if(key==CURLOPT_FRESH_CONNECT)state.fresh=value==1;
        if(key==CURLOPT_TIMEOUT_MS)state.timeout=value;
    }
    if constexpr(std::is_convertible_v<V,const char*>)
        if(key==CURLOPT_PROXY)state.direct=!*value;
    if constexpr(std::is_convertible_v<V,curl_opensocket_callback>)
        if(key==CURLOPT_OPENSOCKETFUNCTION)state.approvedSocket=true;
    if constexpr(std::is_convertible_v<V,curl_write_callback>) {
        if(key==CURLOPT_WRITEFUNCTION)state.body=value;
        if(key==CURLOPT_HEADERFUNCTION)state.header=value;
    }
    if constexpr(std::is_convertible_v<V,void*>)
        if(key==CURLOPT_WRITEDATA)state.userdata=value;
    if constexpr(std::is_same_v<V,curl_slist*>)
        if(key==CURLOPT_HTTPHEADER)for(auto p=value;p;p=p->next)state.sent.emplace_back(p->data);
    return curl_easy_setopt(curl,key,value);
}
CURLcode info(CURL*,CURLINFO key,long* value) {
    assert(key==CURLINFO_RESPONSE_CODE||key==CURLINFO_HTTP_CONNECTCODE);
    *value=key==CURLINFO_RESPONSE_CODE ? state.status : 0;
    return CURLE_OK;
}
CURLcode perform(CURL*) {
    ++attempts;
    if(state.checkOptions) {
        assert(state.direct&&state.noRedirect&&state.peer&&state.hostname&&state.fresh&&state.approvedSocket);
        assert(state.timeout>0&&state.timeout<=20000);
        const std::vector<std::string> expected{"Accept: text/html,text/plain", "Expect:", "Accept-Encoding: identity"};
        assert(state.sent==expected);
    }
    if(!state.status)return state.result;
    auto send=[](std::string line) {
        return state.header(line.data(),1,line.size(),state.userdata)==line.size();
    };
    if(!send("HTTP/1.1 103 Early Hints\r\n")||!send("Content-Type: text/plain\r\n")||!send("\r\n")
        ||!send("HTTP/1.1 "+std::to_string(state.status)+" Status\r\n"))return CURLE_WRITE_ERROR;
    for(const auto& line:state.headers)if(!send(line))return CURLE_WRITE_ERROR;
    if(!send("\r\n"))return CURLE_WRITE_ERROR;
    for(auto& packet:state.chunks)
        if(state.body(packet.data(),1,packet.size(),state.userdata)!=packet.size())return CURLE_WRITE_ERROR;
    return state.result;
}
}
#undef curl_easy_setopt
#undef curl_easy_getinfo
#define curl_easy_setopt fixture::option
#define curl_easy_getinfo fixture::info
#define curl_easy_perform fixture::perform
#include "../src/network.cpp"
#undef curl_easy_perform
#undef curl_easy_setopt
#undef curl_easy_getinfo

using namespace vey::client;
static void addresses() {
    auto check=[](std::initializer_list<unsigned char> v,bool expected) {
        assert(page::publicAddress(v.begin(),v.size())==expected);
    };
    for(auto ip:std::vector<std::vector<unsigned char>>{{0,0,0,0},{10,0,0,1},{100,64,0,1},{100,127,255,255},
        {127,0,0,1},{169,254,0,1},{172,16,0,1},{172,31,255,255},{192,0,0,9},{192,0,2,1},{192,31,196,2},
        {192,52,193,1},{192,88,99,2},{192,168,0,2},{192,175,48,1},{198,18,0,1},{198,19,0,1},{198,51,100,2},
        {203,0,113,3},{224,0,0,1},{255,255,255,255}})
        assert(!page::publicAddress(ip.data(),ip.size()));
    check({100,128,0,1},true);
    check({172,32,0,1},true);
    auto v6=[](unsigned a,unsigned b,unsigned c,bool expected) {
        unsigned char bytes[16]={};
        bytes[0]=a>>8;bytes[1]=a;bytes[2]=b>>8;bytes[3]=b;bytes[4]=c>>8;bytes[5]=c;bytes[15]=1;
        assert(page::publicAddress(bytes,sizeof(bytes))==expected);
    };
    for(auto prefix:{0x0000,0x0064,0x0100,0x2001,0x2002,0x3fff,0x5f00,0xfc00,0xfd00,0xfe80,0xff00})
        v6(prefix,0,0,false);
    v6(0x2001,0xdb8,0,false);
    v6(0x2620,0x004f,0x8000,false);
    v6(0x2001,0x0200,0,true);
    v6(0x2601,0,0,true);
    curl_sockaddr ip{};
    ip.family=AF_INET;ip.socktype=SOCK_STREAM;ip.protocol=IPPROTO_TCP;
    ip.addrlen=sizeof(sockaddr_in);
    sockaddr_in address{};
    address.sin_family=AF_INET;address.sin_port=htons(443);address.sin_addr.s_addr=htonl(0xac200001);
    static_assert(sizeof(address)==sizeof(ip.addr));
    std::memcpy(&ip.addr,&address,sizeof(address));
    assert(vey::windows::PublicPage::peer(ip));
    address.sin_port=htons(80);
    std::memcpy(&ip.addr,&address,sizeof(address));
    assert(!vey::windows::PublicPage::peer(ip));
    vey::windows::PublicPage test;
    assert(vey::windows::PublicPage::openSocket(&test,CURLSOCKTYPE_IPCXN,&ip)==CURL_SOCKET_BAD);
    assert(test.denied&&!test.opened);
    std::atomic_bool cancelled{true};
    test.denied=false;
    test.cancelled=&cancelled;
    assert(vey::windows::PublicPage::openSocket(&test,CURLSOCKTYPE_IPCXN,&ip)==CURL_SOCKET_BAD);
    assert(!test.denied&&!test.opened);
}
int main() {
    addresses();
    assert(curl_global_init(CURL_GLOBAL_DEFAULT)==CURLE_OK);
    Request request{"page","GET","https://reader.example.org/news",{{"Accept","text/html,text/plain"}},"",""};
    request.publicPage=true;
    const auto original=request;
    std::atomic_bool cancelled{false};
    using fixture::state;
    int tests=0;
    auto run=[&](std::string error,std::string mime="",std::string text="") {
        ++tests;
        int calls=0;
        auto response=vey::windows::sendHTTP(request,[&](std::string_view piece) {
            ++calls;assert(piece==text);return true;
        },cancelled);
        assert(calls==static_cast<int>(!mime.empty()));
        assert(response.error==error&&response.pageMime==mime);
        assert(!response.proxyStatus&&response.session.empty()&&response.modelError.empty());
        auto copy=std::move(state);
        state=fixture::Reply{};
        return copy;
    };
    for(auto invalid:{"http://reader.example.org/","https://localhost/","https://a.local/","https://127.0.0.1/",
        "https://name@reader.example.org/","https://reader.example.org:8000/","https://reader.example.org/?a",
        "https://reader.example.org/#letter","https://reader.example.org/news%20today"}) {
        request.url=invalid;
        run("page_destination");
    }
    request=original;request.method="POST";run("page_destination");
    request=original;request.headers["X-Reader"]="sample";run("page_destination");
    request=original;request.proxy="https://relay.example.org";run("page_destination");
    request=original;request.body="note";run("page_destination");
    request=original;request.localChat=true;run("page_destination");
    request=original;request.modelRequest=true;run("page_destination");
    request=original;request.modelDiscovery=true;run("page_destination");
    request=original;cancelled=true;run("cancelled");cancelled=false;
    assert(fixture::attempts==0);
    assert(run("","text/html","<p>Read this</p>").timeout==20000);
    request.timeoutMillis=1200;
    state.headers={"content-TYPE: Text/Plain; CHARSET = \"UtF-8\"\r\n","Content-Encoding: Identity\r\n",
                   "Mcp-Session-Id: irrelevant\r\n"};
    state.chunks={"\xe6","\x97","\xa5","\xe6\x9c","\xac"};
    assert(run("","text/plain","日本").timeout==1200);
    request.timeoutMillis=300000;
    state.headers={"Content-Type: text/plain;charset=US-ASCII\r\n"};
    assert(run("","text/plain","<p>Read this</p>").timeout==20000);
    for(auto type:{"application/pdf","application/json","image/png","text/html; charset=utf-16",
                   "text/html; charset=utf-8;charset=latin1","text/plain, text/html","text/plain; x=abc"}) {
        state.headers={std::string("Content-Type: ")+type+"\r\n"};run("page_type");
    }
    state.headers.clear();run("page_type");
    state.headers.emplace_back("Content-Type: text/plain\r\n");run("page_type");
    state.headers.emplace_back("Content-Encoding: gzip\r\n");run("page_type");
    state.headers.emplace_back("Content-Range: bytes 0-12/*\r\n");run("page_type");
    state.headers={"Content-Type: text/plain; charset=ascii\r\n"};state.chunks={"漢"};run("page_type");
    for(auto tail:{"\xc3","\x80","\xc0\x80","\xe0\x80\x80","\xed\xa0\x80","\xf4\x90\x80\x80"}) {
        state.chunks={"partial",tail};run("page_type");
    }
    state.chunks={std::string("a\0b",3)};run("page_type");
    state.status=206;run("page_type");
    state.chunks={std::string(page::byteLimit,'a'),"b"};run("large");
    state.chunks={std::string(page::byteLimit,'a')};run("","text/html",state.chunks.front());
    state.result=CURLE_OPERATION_TIMEDOUT;run("timeout");
    state.result=CURLE_PARTIAL_FILE;run("network");
    state.status=0;state.result=CURLE_PEER_FAILED_VERIFICATION;run("tls");
    state.status=0;state.result=CURLE_COULDNT_RESOLVE_HOST;run("dns");
    int before=fixture::attempts;
    state.status=302;state.headers={"Location: https://another.example.org/\r\n"};run("");
    assert(fixture::attempts==before+1);
    state.status=404;run("");
    state.status=416;state.headers.emplace_back("Content-Range: bytes */42\r\n");run("");
    curl_global_cleanup();
    std::cout<<tests<<" synthetic public page transport checks passed.\n";
}
