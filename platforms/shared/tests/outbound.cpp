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
    int calls=0,discovery=0;
    Bytes profile,response;
    Json webPackets;
    size_t nextPacket=0;
    std::string url;
    bool proxied=false,declineWeb=false,deepSeekWeb=false;
    Bytes read(const std::string& name) override {
        if(name=="data-prefs"&&deepSeekWeb)return R"({"model":"local","modelVersion":1})";
        if(name=="data-prefs"&&webPackets.is_array())
            return R"({"model":"local","readId":"reader","searchId":"reader"})";
        if(name=="data-prefs")return {};
        assert(name=="services");
        if(!profile.empty())return profile;
        return R"({"revision":3,"services":[{"id":"local","name":"Offline test","apiKey":"","provider":"openai","model":"chat-demo","baseURL":"https://demo.invalid/v1","stream":false,"proxyId":""},
            {"id":"search","name":"Search","provider":"exa","baseURL":"https://lookup.invalid","apiKey":""},
            {"id":"reader","name":"Reader","provider":"tavily","baseURL":"https://api.tavily.com","keyless":true},
            {"id":"mcp","name":"External","provider":"mcp","baseURL":"https://mcp.invalid","apiKey":""}],"proxies":[]})";
    }
    void write(const std::string& name,const Bytes& value)override {
        assert(!profile.empty()&&name=="services");profile=value;
    }
    void erase(const std::string&)override {assert(false);}
    void emit(const Json& e) override {
        if(webPackets.is_array()&&e.at("event")=="permission") {
            assert(declineWeb&&e.at("value").contains("web"));
            assert(answer(e.at("id"),e.at("value").at("challenge"),false));
        }
        events.push_back(e);
    }
    Response request(const Request& req,const Sink& receive,const std::atomic_bool& stopped) override {
        assert(!stopped);
        if(webPackets.is_array()) {
            const auto& packet=webPackets.at(nextPacket++);
            assert(req.method=="POST"&&req.proxy.empty());
            if(deepSeekWeb)assert(req.body.find("RejectedMarker")==std::string::npos);
            if(req.modelRequest) {
                assert(packet.at("to")=="model"&&(req.url=="https://demo.invalid/v1/chat/completions"||
                    req.url=="https://api.deepseek.com/v1/chat/completions"));
                if(packet.contains("excerpts")) {
                    const auto body=Json::parse(req.body);
                    int found=0;
                    for(const auto& row:body.at("messages"))
                        if(row.at("role")=="tool"&&row.at("content").get<std::string>().find("PrivateMarker")!=std::string::npos)
                            ++found;
                    assert(found==packet.at("excerpts"));
                    assert(req.body.find("modelAfterSearch")==std::string::npos);
                }
                ++calls;
            } else {
                const bool search=packet.at("to")=="search";
                assert(search||packet.at("to")=="read");
                if(deepSeekWeb)assert(req.url==(search?"https://api.deepseek.com/v1/tools/search":"https://api.deepseek.com/v1/tools/fetch"));
                else assert(req.url==(search?"https://api.tavily.com/search":"https://api.tavily.com/extract")||
                    req.url==(search?"https://api.exa.ai/search":"https://api.exa.ai/contents"));
                const auto& last=events.back();
                assert(last.at("event")=="webStatus"&&last.at("value").at("stage")==(search?"searching":"reading"));
            }
            if(packet.contains("error"))return {0,0,packet.at("error"),{}};
            if(packet.contains("status"))return {packet.at("status"),packet.value("proxyStatus",0),
                packet.value("transportError",""),{},packet.value("errorBody","")};
            receive(packet.contains("stream")?packet.at("stream").get<std::string>():packet.at("body").dump());
            return {200,0,{},{}};
        }
        if(!req.modelRequest) {
            assert(req.url=="https://mcp.invalid"&&req.method=="POST");
            const auto query=Json::parse(req.body);
            const auto method=query.value("method","");
            assert(method=="server/discover"||method=="tools/list");
            Json result=Json::object();
            if(method=="tools/list")
                result["tools"]=Json::array({{{"name","lookup"},{"inputSchema",{{"type","object"}}}}});
            receive(Json{{"jsonrpc","2.0"},{"id",query.at("id")},{"result",result}}.dump());
            ++discovery;
            return {200,0,{},{}};
        }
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
            if(line.contains("testWeb"))fixture.webPackets=line.at("testWeb");
            fixture.declineWeb=line.value("testDeclineWeb",false);
            fixture.deepSeekWeb=line.value("testDeepSeekWeb",false);
            payload=line.at("command").dump();
        }
        auto reply=Json::parse(run(fixture,payload));
        if(fixture.webPackets.is_array())assert(fixture.nextPacket==fixture.webPackets.size());
        Json result={{"reply",std::move(reply)},{"events",std::move(fixture.events)},
            {"calls",fixture.calls},{"discovery",fixture.discovery},{"url",fixture.url},{"proxied",fixture.proxied},{"sent",std::move(fixture.sent)}};
        std::cout<<result.dump()<<'\n';
    }
}
