// SPDX-License-Identifier: MIT
// Fixture for history.cjs. It never opens a socket or reads device data.
#include "../native/engine.h"
#include <cassert>
#include <iostream>
#include <string>
using namespace vey::client;
class LocalHost final : public Host {
public:
    Json sent;
    Json events=Json::array();
    int calls=0;
    Bytes profile,response;
    std::string url;
    bool proxied=false;
    Bytes read(const std::string& name) override {
        assert(name=="services");
        if(!profile.empty())return profile;
        return R"({"revision":3,"services":[{"id":"local","name":"Offline test","apiKey":"","provider":"openai","model":"chat-demo","baseURL":"https://demo.invalid/v1","stream":false,"proxyId":""}],"proxies":[]})";
    }
    void write(const std::string& name,const Bytes& value)override {
        assert(!profile.empty()&&name=="services");profile=value;
    }
    void erase(const std::string&)override {assert(false);}
    void emit(const Json& e) override {events.push_back(e);}
    Response request(const Request& req,const Sink& receive,const std::atomic_bool& stopped) override {
        assert(!stopped&&req.modelRequest);
        assert(req.url=="https://demo.invalid/v1/chat/completions"||
            (!profile.empty()&&req.url=="https://long.invalid/v1/chat/completions"));
        url=req.url;proxied=!req.proxy.empty();
        assert(!proxied||(!profile.empty()&&req.proxy=="https://fixture:unused@relay.invalid:443"));
        assert(req.method=="POST"&&!req.headers.contains("Authorization"));
        ++calls;
        sent=Json::parse(req.body);
        if(response.empty())receive(R"({"choices":[{"message":{"role":"assistant","content":"fixture"},"finish_reason":"stop"}]})");
        else receive(response);
        return {200,0,{},{}};
    }
};

int main(){
    std::string payload;
    while(std::getline(std::cin,payload)){
        LocalHost fixture;
        if(payload.rfind("{\"testProfile\":",0)==0) {
            auto line=Json::parse(payload);
            fixture.profile=line.at("testProfile").dump();
            fixture.response=line.value("testResponse","");
            payload=line.at("command").dump();
        }
        auto reply=Json::parse(run(fixture,payload));
        Json result={{"reply",std::move(reply)},{"events",std::move(fixture.events)},
            {"calls",fixture.calls},{"url",fixture.url},{"proxied",fixture.proxied},{"sent",std::move(fixture.sent)}};
        std::cout<<result.dump()<<'\n';
    }
}
