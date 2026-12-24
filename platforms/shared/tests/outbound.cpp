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
    Bytes read(const std::string& name) override {
        assert(name=="services");
        return R"({"revision":3,"services":[{"id":"local","name":"Offline test","apiKey":"","provider":"openai","model":"chat-demo","baseURL":"https://demo.invalid/v1","stream":false,"proxyId":""}],"proxies":[]})";
    }
    void write(const std::string&,const Bytes&)override {assert(false);}
    void erase(const std::string&)override {assert(false);}
    void emit(const Json& e) override {events.push_back(e);}
    Response request(const Request& req,const Sink& receive,const std::atomic_bool& stopped) override {
        assert(!stopped&&req.proxy.empty()&&req.url=="https://demo.invalid/v1/chat/completions");
        assert(req.method=="POST"&&!req.headers.contains("Authorization"));
        ++calls;
        sent=Json::parse(req.body);
        receive(R"({"choices":[{"message":{"role":"assistant","content":"fixture"},"finish_reason":"stop"}]})");
        return {200,0,{},{}};
    }
};

int main(){
    std::string payload;
    while(std::getline(std::cin,payload)){
        LocalHost fixture;
        auto reply=Json::parse(run(fixture,payload));
        Json result={{"reply",std::move(reply)},{"events",std::move(fixture.events)},
            {"calls",fixture.calls},{"sent",std::move(fixture.sent)}};
        std::cout<<result.dump()<<'\n';
    }
}
