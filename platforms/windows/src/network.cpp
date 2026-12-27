// SPDX-License-Identifier: MIT
#include "engine.h"
#include "local-model.h"
#include "public-page.h"
#ifdef _WIN32
#include "platform.h"
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <strings.h>
#include <netinet/in.h>
#include <sys/socket.h>
#define _strnicmp strncasecmp
#endif
#include <curl/curl.h>
#include <algorithm>
#include <memory>
#include <stdexcept>

namespace vey::windows {
using namespace vey::client;
namespace {
// The public reader owns no account and accepts only one complete text
// representation. Header metadata is reset for each informational block.
struct PublicPage {
    page::Payload payload;
    page::Format type{};
    std::string contentType, encoding;
    bool complete=false, invalid=false, denied=false, opened=false;
    const std::atomic_bool* cancelled=nullptr;

    bool header(std::string_view line) {
        if (line.substr(0,5)=="HTTP/") {
            type={};
            complete=invalid=false;
            contentType.clear();
            encoding.clear();
            return true;
        }
        if (!line.empty() && line.back()=='\n') line.remove_suffix(1);
        if (!line.empty() && line.back()=='\r') line.remove_suffix(1);
        if (line.empty()) {
            complete=true;
            type=page::format(contentType,encoding);
            return true;
        }
        if (line.front()==' ' || line.front()=='\t') return false;
        const auto colon=line.find(':');
        if (colon==line.npos || colon==0) return false;
        const auto key=line.substr(0,colon);
        if (page::same(key,"content-range") || page::trim(key)!=key) return false;
        const bool mime=page::same(key,"content-type");
        if (mime || page::same(key,"content-encoding")) {
            const auto value=page::trim(line.substr(colon+1));
            auto& target=mime ? contentType : encoding;
            if (complete || !target.empty() || value.empty()) return false;
            target=value;
        }
        return true;
    }

    static bool peer(const curl_sockaddr& a) noexcept {
        if (a.socktype!=SOCK_STREAM || (a.protocol!=0 && a.protocol!=IPPROTO_TCP) ||
            a.family!=a.addr.sa_family) return false;
        if (a.family==AF_INET && a.addrlen==sizeof(sockaddr_in)) {
            const auto& v4=*reinterpret_cast<const sockaddr_in*>(&a.addr);
            return ntohs(v4.sin_port)==443 && page::publicAddress(
                reinterpret_cast<const unsigned char*>(&v4.sin_addr),sizeof(v4.sin_addr));
        }
        if (a.family==AF_INET6 && a.addrlen==sizeof(sockaddr_in6)) {
            const auto& v6=*reinterpret_cast<const sockaddr_in6*>(&a.addr);
            return ntohs(v6.sin6_port)==443 && !v6.sin6_scope_id && page::publicAddress(
                reinterpret_cast<const unsigned char*>(&v6.sin6_addr),sizeof(v6.sin6_addr));
        }
        return false;
    }
    // libcurl supplies the resolved address for this socket. No separate
    // lookup, connect-to-host override or proxy is involved.
    static curl_socket_t openSocket(void* data,curlsocktype purpose,curl_sockaddr* address) noexcept {
        auto& self=*static_cast<PublicPage*>(data);
        if (self.cancelled && self.cancelled->load()) return CURL_SOCKET_BAD;
        if (purpose!=CURLSOCKTYPE_IPCXN || !address || !peer(*address)) {
            self.denied=true;
            return CURL_SOCKET_BAD;
        }
        auto fd=::socket(address->family,address->socktype,address->protocol);
        if (fd!=CURL_SOCKET_BAD) self.opened=true;
        return fd;
    }
};

struct Transfer {
    CURL* curl;
    const Sink& receive;
    const std::atomic_bool& cancelled;
    std::string session;
    bool catalog=false;
    std::string redirect;
    bool modelRequest=false;
    Bytes problem{};
    PublicPage* reader=nullptr;

    static int progress(void* raw,curl_off_t,curl_off_t,curl_off_t,curl_off_t) noexcept {
        return static_cast<Transfer*>(raw)->cancelled.load() ? 1 : 0;
    }
    static size_t header(char* ptr,size_t size,size_t count,void* raw) noexcept {
        try {
            auto& self=*static_cast<Transfer*>(raw);
            std::string_view line(ptr,size*count);
            if (line.size() > 8192) return 0;
            if (self.reader) {
                if (self.reader->header(line)) return line.size();
                self.reader->invalid=true;
                return 0;
            }
            if (self.catalog && line.size()>9 && _strnicmp(ptr,"Location:",9)==0) {
                auto value=line.substr(9);
                while (!value.empty() && (value.front()==' ' || value.front()=='\t')) value.remove_prefix(1);
                while (!value.empty() && (value.back()=='\r' || value.back()=='\n' || value.back()==' ')) value.remove_suffix(1);
                if (!self.redirect.empty() || value.size()>4096) {
                    self.redirect="invalid";
                    return 0;
                }
                self.redirect=std::string(value);
            }
            if (line.size() > 15 && _strnicmp(ptr,"Mcp-Session-Id:",15)==0) {
                auto value=line.substr(15);
                while (!value.empty() && (value.front()==' ' || value.front()=='\t')) value.remove_prefix(1);
                while (!value.empty() && (value.back()=='\r' || value.back()=='\n' || value.back()==' ')) value.remove_suffix(1);
                if (!self.session.empty() || value.size()>256) return 0;
                self.session=std::string(value);
            }
            return size*count;
        } catch (...) {return 0;}
    }
    static size_t body(char* ptr,size_t size,size_t count,void* raw) noexcept {
        try {
            auto& self=*static_cast<Transfer*>(raw);
            if (self.cancelled) return 0;
            long code=0;
            curl_easy_getinfo(self.curl,CURLINFO_RESPONSE_CODE,&code);
            if (self.reader) {
                if (code!=200 || !self.reader->complete || self.reader->type.mime.empty()) return 0;
                return self.reader->payload.append({ptr,size*count}) ? size*count : 0;
            }
            if (self.modelRequest&&(code==400||code==402||code==403||code==422||code==429)) {
                if(size*count>modelErrorLimit-self.problem.size())return 0;
                self.problem.append(ptr,size*count);
                return size*count;
            }
            if (code<200 || code>=300) return 0;
            return self.receive({ptr,size*count}) ? size*count : 0;
        } catch (...) {return 0;}
    }
};
struct Headers {
    curl_slist* list=nullptr;
    void add(const std::string& header) {
        auto* value=curl_slist_append(list,header.c_str());
        if (!value) throw std::bad_alloc();
        list=value;
    }
    ~Headers() {curl_slist_free_all(list);}
};
} // namespace

Response sendHTTP(const Request& req,const Sink& sink,const std::atomic_bool& cancelled) {
    if(req.publicPage && !page::permitted(req)) return {0,0,"page_destination",{}};
    if(req.publicPage && cancelled) return {0,0,"cancelled",{}};
    if(req.localChat) {
        if(req.method!="POST"||!req.proxy.empty()||!local::matches(req.url,true,true))
            return {0,0,"endpoint",{}};
    } else if(req.url.compare(0,8,"https://")!=0)return {0,0,"endpoint",{}};
    std::unique_ptr<CURL,decltype(&curl_easy_cleanup)> handle(curl_easy_init(),curl_easy_cleanup);
    if (!handle) return {0,0,"network",{}};
    bool configured=true;
    auto set=[&](CURLoption key, auto value){
        if (configured && curl_easy_setopt(handle.get(),key,value)!=CURLE_OK) configured=false;
    };
    // Only the unauthenticated, built-in Gitee index uses a temporary URL.
    // The redirect is never logged and provider headers never cross origins.
    bool catalog=req.method=="GET" && req.body.empty() && req.headers.empty() &&
                 req.url=="https://gitee.com/wxever/vey-plugins/raw/main/index.json";
    Transfer tx{handle.get(),sink,cancelled,{},catalog,{},req.acceptsModelError()};
    PublicPage reader;
    if(req.publicPage) {
        reader.cancelled=&cancelled;
        tx.reader=&reader;
        set(CURLOPT_OPENSOCKETFUNCTION,&PublicPage::openSocket);
        set(CURLOPT_OPENSOCKETDATA,&reader);
        set(CURLOPT_FRESH_CONNECT,1L);
        set(CURLOPT_FORBID_REUSE,1L);
        set(CURLOPT_MAXFILESIZE_LARGE,static_cast<curl_off_t>(page::byteLimit));
    }
    Headers headers;
    for (const auto& h : req.headers.items()) headers.add(h.key()+": "+h.value().get<std::string>());
    headers.add("Expect:");
    headers.add("Accept-Encoding: identity");
    set(CURLOPT_URL,req.url.c_str());
    set(CURLOPT_PROTOCOLS_STR,req.localChat&&req.url.compare(0,7,"http://")==0?"http":"https");
    if(req.localChat)set(CURLOPT_IPRESOLVE,static_cast<long>(CURL_IPRESOLVE_V4));
    set(CURLOPT_FOLLOWLOCATION,0L);
    // .netrc support is compiled out. Its setter is also absent in that build.
    set(CURLOPT_HTTPHEADER,headers.list);
    set(CURLOPT_HEADEROPT,static_cast<long>(CURLHEADER_SEPARATE));
    set(CURLOPT_SUPPRESS_CONNECT_HEADERS,1L);
    set(CURLOPT_SSL_VERIFYPEER,1L);
    set(CURLOPT_SSL_VERIFYHOST,2L);
    set(CURLOPT_PROXY,req.proxy.c_str());
    set(CURLOPT_NOPROXY,req.localChat?"*":"");
    if (!req.proxy.empty()) {
        set(CURLOPT_PROXYTYPE,static_cast<long>(CURLPROXY_HTTPS));
        set(CURLOPT_PROXYAUTH,static_cast<long>(CURLAUTH_BASIC));
        set(CURLOPT_HTTPPROXYTUNNEL,1L);
        set(CURLOPT_PROXY_SSL_VERIFYPEER,1L);
        set(CURLOPT_PROXY_SSL_VERIFYHOST,2L);
    }
    const bool sustained=req.timeoutMillis>0&&req.modelRequest&&!req.localChat;
    if(req.timeoutMillis<0||req.timeoutMillis>(sustained?7200000:300000))return {0,0,"timeout",{}};
    if(req.publicPage)set(CURLOPT_TIMEOUT_MS,static_cast<long>(req.timeoutMillis>0 ?
        std::min(req.timeoutMillis,page::timeoutMillis):page::timeoutMillis));
    else if(req.timeoutMillis>0)set(CURLOPT_TIMEOUT_MS,static_cast<long>(req.timeoutMillis));
    else set(CURLOPT_TIMEOUT,300L);
    set(CURLOPT_CONNECTTIMEOUT,20L);
    if(!sustained) {
        set(CURLOPT_LOW_SPEED_LIMIT,1L);
        set(CURLOPT_LOW_SPEED_TIME,90L);
    }
    set(CURLOPT_NOPROGRESS,0L);
    set(CURLOPT_XFERINFOFUNCTION,&Transfer::progress);
    set(CURLOPT_XFERINFODATA,&tx);
    set(CURLOPT_HEADERFUNCTION,&Transfer::header);
    set(CURLOPT_HEADERDATA,&tx);
    set(CURLOPT_WRITEFUNCTION,&Transfer::body);
    set(CURLOPT_WRITEDATA,&tx);
    if (req.method=="POST") {
        set(CURLOPT_POSTFIELDSIZE_LARGE,static_cast<curl_off_t>(req.body.size()));
        set(CURLOPT_POSTFIELDS,req.body.data());
    }
    if (!configured) return {0,0,"network",{}};
    CURLcode status=curl_easy_perform(handle.get());
    long code=0,proxy=0;
    curl_easy_getinfo(handle.get(),CURLINFO_RESPONSE_CODE,&code);
    curl_easy_getinfo(handle.get(),CURLINFO_HTTP_CONNECTCODE,&proxy);
    if (code==302 && tx.catalog && !cancelled && tx.redirect.rfind(
            "https://raw.giteeusercontent.com/wxever/vey-plugins/raw/main/index.json?",0)==0 &&
            std::all_of(tx.redirect.begin(),tx.redirect.end(),[](unsigned char ch){
                return ch>32 && ch<127 && ch!='#' && ch!='@' && ch!='\\';
            })) {
        auto next=req;
        next.url=std::move(tx.redirect);
        handle.reset();
        return sendHTTP(next,sink,cancelled);
    }
    std::string error;
    if (status==CURLE_PEER_FAILED_VERIFICATION || status==CURLE_SSL_CONNECT_ERROR) error="tls";
    else if (status==CURLE_COULDNT_RESOLVE_HOST || status==CURLE_COULDNT_RESOLVE_PROXY) error="dns";
    else if (status==CURLE_OPERATION_TIMEDOUT) error="timeout";
    else if (status!=CURLE_OK) error="network";
    if(req.publicPage) {
        if (!code && reader.denied && !reader.opened) error="page_destination";
        else if (code>=300 && status==CURLE_WRITE_ERROR) error.clear();
        else if (status==CURLE_FILESIZE_EXCEEDED) error="large";
        else if (reader.invalid || (code>=200 && code<300 &&
                 (code!=200 || reader.type.mime.empty()) && status==CURLE_WRITE_ERROR)) error="page_type";
        return reader.payload.deliver(static_cast<int>(code),std::move(error),reader.type,sink,cancelled);
    }
    if(status!=CURLE_OK)tx.problem.clear();
    return {static_cast<int>(code),static_cast<int>(proxy),error,tx.session,std::move(tx.problem)};
}
#ifdef _WIN32
Response WindowsHost::request(const Request& req,const Sink& sink,const std::atomic_bool& cancelled) {
    return sendHTTP(req,sink,cancelled);
}
#endif
} // namespace vey::windows
