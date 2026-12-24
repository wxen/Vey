// SPDX-License-Identifier: MIT
#include "../native/engine.h"
#include <cassert>
#include <iostream>
#include <map>
#include <stdexcept>

using namespace vey::client;

struct Mock final : Host {
    std::map<std::string,Bytes> data;
    std::vector<Json> events;
    std::vector<Request> requests;
    using Callback = std::function<Response(const Request&, const Sink&)>;
    Callback transport;
    bool grant = false;
    int sequence = 0;
    Bytes read(const std::string& name) override {return data[name];}
    void write(const std::string& name,const Bytes& value) override {data[name]=value;}
    void erase(const std::string& name) override {data.erase(name);}
    void emit(const Json& e) override {
        events.push_back(e);
        if (e.at("event") == "permission") {
            assert(!answer(e["id"],"stale",true));
            assert(answer(e["id"],e["value"]["challenge"],grant));
            assert(!answer(e["id"],e["value"]["challenge"],true));
        }
    }
    Response request(const Request& req,const Sink& sink,const std::atomic_bool& stopped) override {
        assert(!stopped);
        requests.push_back(req);
        if (!transport) throw std::logic_error("unexpected request");
        return transport(req,sink);
    }
    Json call(Json payload,std::string error = "") {
        payload["id"] = "test-"+std::to_string(++sequence);
        auto reply = Json::parse(run(*this,payload.dump()));
        if (reply.value("ok",false) != error.empty() || reply.value("error","") != error) {
            std::cerr << payload.at("op") << ": expected '" << error << "', got "
                      << reply.value("error","success") << "\n";
            std::abort();
        }
        for (const std::string needle : {"syntheticSecret","userX:onlyForMock"}) {
            assert(reply.dump().find(needle) == std::string::npos);
            for (auto& event : events) assert(event.dump().find(needle) == std::string::npos);
        }
        return reply.value("value",Json());
    }
};

Json demoService() {
    return {{"id","model"},{"name","Gateway"},{"provider","openai"},
        {"baseURL","https://gateway.example/v1"},{"apiKey","syntheticSecret"},
        {"model","chat-demo"},{"stream",true}};
}
Json chat() {
    return {{"op","chat"},{"serviceId","model"},{"messages",Json::array({
        {{"role","user"},{"content","Calculate 6 × 7."}}})},{"tools",true},{"depth","high"}};
}
Response plain(const Sink& sink,std::string text) {
    Json message{{"role","assistant"},{"content",text}};
    sink(Json{{"choices",Json::array({{{"message",message},{"finish_reason","stop"}}})}}.dump());
    return {200,0,{},{}};
}
Response stream(const Sink& sink,bool finish=true) {
    std::string body = "data: {\"choices\":[{\"delta\":{\"content\":\"Good 晚上\"}}]}\n\n";
    if (finish) body += "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n";
    for (char c : body) if (!sink(std::string_view(&c,1))) break;
    return {200,0,{},{}};
}
Response callTool(const Sink& sink,std::string name,Json params) {
    Json function{{"name",name},{"arguments",params.dump()}};
    Json call{{"id","abc"},{"type","function"},{"function",function}};
    Json message{{"role","assistant"},{"content",""},{"tool_calls",Json::array({call})}};
    sink(Json{{"choices",Json::array({{{"message",message},{"finish_reason","tool_calls"}}})}}.dump());
    return {200,0,{},{}};
}

void policies() {
    Mock m;
    auto s = demoService();
    auto save = [&](std::string expected = "") {return m.call({{"op","service.save"},{"value",s}},expected);};
    assert(save().at("services").at(0).at("hasKey") == true);
    s["apiKey"] = "";
    s["baseURL"] = "https://other.example/v1";
    save("replace_key");
    for (auto unsafe : {"http://plain.example","https://u:p@host.test","https://host.test?key=1",
                         "https://example.org/../test","https://host.test:99555/api","https://host.test/#part"}) {
        s["baseURL"] = unsafe;
        save("endpoint");
    }
    s = demoService();
    s["proxyId"] = "relay";
    save("missing");
    Json relay{{"id","relay"},{"name","Proxy 1"},{"url","https://userX:onlyForMock@proxy.example:443"}};
    m.call({{"op","proxy.save"},{"value",relay}});
    save();
    m.call({{"op","proxy.delete"},{"value",{{"id","relay"}}}},"in_use");
    m.call({{"op","read"},{"record","services"}},"invalid");
    m.call({{"op","read"},{"record",".."}},"invalid");
    m.call({{"op","write"},{"record","thread-123"},{"value",{{"text","hello"}}}});
    assert(m.call({{"op","read"},{"record","thread-123"}})["text"]=="hello");
    m.call({{"op","erase"},{"record","thread-123"}});
    assert(m.call({{"op","read"},{"record","thread-123"}}).is_null());
    m.transport = [](const Request& req,const Sink& sink) {
        assert(req.headers.at("Authorization") == "Bearer syntheticSecret");
        if (!req.proxy.empty()) return Response{0,407,{},{}};
        return stream(sink);
    };
    m.call(chat(),"proxy_auth");
    assert(m.requests.size()==1);
    s["fallback"]=true;
    save();
    auto reply=m.call(chat());
    assert(reply.at("text")=="Good 晚上" && m.requests.size()==3);
    assert(!m.requests[1].proxy.empty() && m.requests[2].proxy.empty());
    auto stats=m.call({{"op","config"}})["proxies"][0];
    assert(stats["fallbacks"]==1 && stats["requests"]==2);
    m.transport=[](const Request&, const Sink&){return Response{0,0,"tls",{}};};
    m.call(chat(),"tls");
    assert(m.requests.size()==4);
    m.transport=[](const Request&, const Sink&){return Response{407,0,{},{}};};
    m.call(chat(),"http");
    assert(m.requests.size()==5);
    m.transport=[](const Request&, const Sink& sink){return stream(sink,false);};
    m.call(chat(),"truncated");
    m.transport=[](const Request& req, const Sink&){cancel(req.id);return Response{0,0,"network",{}};};
    m.call(chat(),"cancelled");
    m.call({{"op","routes"},{"value",{{"id","batch"},{"ids",{"model"}},{"proxyId",""}}}});
    m.call({{"op","proxy.delete"},{"value",{{"id","relay"}}}});
    m.transport=[](const Request& req,const Sink& sink) {
        assert(req.proxy.empty());
        assert(req.headers.empty());
        sink(R"({"schema":1,"plugins":[{"kind":"model-provider","adapter":"sub2api","id":"sub2api","name":"Mystery","version":"1.0.0","url":"https://untrusted.example","command":"unsafe"}]})");
        return Response{200,0,{},{}};
    };
    auto entries=m.call({{"op","catalog"},{"url","https://repo.example/index.json"}});
    assert(entries.size()==1 && entries[0]["name"]=="Sub2API" && !entries[0].contains("url") &&
           !entries[0].contains("command"));
}
void localLoop() {
    Mock m;
    auto s=demoService();
    s["stream"]=false;
    m.call({{"op","service.save"},{"value",s}});
    int turns=0;
    m.transport=[&](const Request& req,const Sink& sink) {
        auto body=Json::parse(req.body);
        if (turns++==0) {
            assert(body.contains("tools"));
            return callTool(sink,"calculate",{{"a",6},{"b",7},{"operation","multiply"}});
        }
        auto last=body.at("messages").back();
        assert(last.at("role")=="tool");
        assert(Json::parse(last["content"].get<std::string>())["result"]==42);
        return plain(sink,"42");
    };
    auto r=m.call(chat());
    assert(turns==2 && r.at("text")=="42" && r["info"]["calls"]==1);
}
void externalLoop(bool allow) {
    Mock m;
    m.grant=allow;
    auto s=demoService();
    s["stream"]=false;
    m.call({{"op","service.save"},{"value",s}});
    m.call({{"op","service.save"},{"value",{{"id","extra"},{"name","External"},{"provider","mcp"},
        {"baseURL","https://mcp.example/endpoint"},{"apiKey","mcp-credential"}}}});
    int turns=0, dispatched=0;
    m.transport=[&](const Request& req,const Sink& sink) {
        auto body=Json::parse(req.body);
        if (req.url=="https://mcp.example/endpoint") {
            assert(req.headers.at("Authorization")=="Bearer mcp-credential");
            Json result=Json::object();
            if (body.at("method")=="tools/list") {
                result=Json::parse(R"({"tools":[{"name":"find","description":"Look up a clue.","inputSchema":{"type":"object","properties":{}}}]})");
            } else if (body.at("method")=="tools/call") {
                ++dispatched;
                result=Json::parse(R"({"content":[{"type":"text","text":"Known"}]})");
            }
            sink(Json{{"jsonrpc","2.0"},{"id",body.at("id")},{"result",result}}.dump());
            return Response{200,0,{},{}};
        }
        if (turns++==0) return callTool(sink,"remote__find",Json::object());
        assert(body.at("messages").back().at("content").get<std::string>().find(
            allow?"Known":"user_declined") != std::string::npos);
        return plain(sink,"done");
    };
    auto payload=chat();
    payload["mcpId"]="extra";
    m.call(payload);
    assert(turns==2 && dispatched==(allow ? 1 : 0));
}
int main() {
    policies();
    localLoop();
    externalLoop(false);
    externalLoop(true);
    std::cout << "Cross-platform engine checks passed.\n";
}
