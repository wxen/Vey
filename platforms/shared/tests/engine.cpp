// SPDX-License-Identifier: MIT
#include "../native/engine.h"
#include "../native/photo.h"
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
    std::function<void(const Json&)> pendingApproval;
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
            if(pendingApproval)pendingApproval(e);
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
        if(payload.value("op","")=="chat" && !payload.contains("approvedRevision")) {
            payload["approvedService"]=payload.at("serviceId");
            payload["approvedRevision"]=Json::parse(data.at("services")).value("revision",0);
        }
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
    m.call({{"op","catalog"},{"url","https://repo.example/index.json"}},"catalog");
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
// Synthetic marker stream, only for testing the post-encoder boundary.
Bytes markerFixture() {
    Bytes value;
    for(unsigned byte : {0xff,0xd8,0xff,0xe1,0,8,65,66,67,68,69,70,0xff,0xfe,0,4,71,72,
                        0xff,0xc0,0,11,8,0,2,0,4,1,1,0x11,0,
                        0xff,0xda,0,8,1,1,0,0,63,0,0x23,0xff,0,0x20,0xff,0xd9,0x01})
        value.push_back(static_cast<char>(byte));
    return value;
}
void media() {
    assert(photo::base64("any carnal pleasure.")=="YW55IGNhcm5hbCBwbGVhc3VyZS4=");
    auto source=markerFixture();
    auto normal=photo::strip(source,1024,64);
    assert(normal.width==4 && normal.height==2 && normal.pixels.find("ABCDEF")==std::string::npos &&
           normal.pixels.find("GH")==std::string::npos && normal.pixels.back()==static_cast<char>(0xd9));
    auto encoded=photo::base64(normal.pixels);
    for (size_t n=0;n<source.size()-1;n++) {
        try {
            photo::strip(source.substr(0,n),1024,64);
            assert(false);
        } catch (const std::exception&) {}
    }
    try {photo::strip(source,1024,3);assert(false);} catch(const std::exception&) {}
    try {photo::strip(source,1,64);assert(false);} catch(const std::exception&) {}
    Mock m;
    auto profile=demoService();
    profile["stream"]=false;
    auto first=m.call({{"op","service.save"},{"value",profile}});
    auto payload=chat();
    payload["tools"]=false;
    payload["imageToken"]="frame";
    payload["approvedImage"]="frame";
    auto staged=photo::stage("frame",source,source);
    assert(staged["width"]==4 && staged["height"]==2 && !staged.contains("data"));
    m.call(payload,"unsupported_image");
    profile["images"]=true;
    m.call({{"op","service.save"},{"value",profile}});
    auto mismatch=payload;
    mismatch["approvedService"]="model";
    mismatch["approvedRevision"]=first["revision"];
    m.call(mismatch,"consent");
    mismatch["approvedService"]="other";
    mismatch["approvedRevision"]=first["revision"].get<int>()+1;
    m.call(mismatch,"consent");
    mismatch=payload;
    mismatch["approvedImage"]="another";
    m.call(mismatch,"consent");
    mismatch=payload;
    mismatch["research"]=true;
    m.call(mismatch,"consent");
    assert(m.requests.empty());
    m.transport=[&](const Request& req,const Sink& sink){
        auto body=Json::parse(req.body);
        const auto& parts=body.at("messages").back().at("content");
        assert(parts.size()==2 && parts.at(0).at("type")=="text" &&
            parts.at(1).at("image_url").at("url")==std::string("data:image/jpeg;base64,")+encoded);
        return plain(sink,"Recognized");
    };
    assert(m.call(payload).at("text")=="Recognized");
    m.call(payload,"image_expired");
    assert(m.requests.size()==1);
    for (auto& entry:m.data) assert(entry.second.find(encoded)==std::string::npos);
    for (auto& event:m.events) assert(event.dump().find(encoded)==std::string::npos);
    photo::stage("other",source,source);
    photo::discard("unrelated");
    assert(photo::take("other")==encoded);
    photo::stage("last",source,source);
    m.call({{"op","image.clear"},{"token","last"}});
    assert(photo::take("last").empty());
    for (const std::string type : {"openai-responses","anthropic","google","deepseek"}) {
        profile["provider"]=type;
        profile["model"]=type=="google"?"gemini-2.5-flash":"demo";
        auto visible=m.call({{"op","service.save"},{"value",profile}});
        assert(visible.at("services").at(0).at("images")==Json(type!="deepseek"));
        photo::stage("frame",source,source);
        bool transmitted=false;
        m.transport=[&](const Request& req,const Sink&){
            transmitted=true;
            auto body=Json::parse(req.body);
            if (type=="openai-responses") {
                const auto& p=body.at("input").back().at("content").back();
                assert(p.at("type")=="input_image" && p.at("image_url")==std::string("data:image/jpeg;base64,")+encoded);
            } else if(type=="anthropic") {
                const auto& p=body.at("messages").back().at("content").back();
                assert(p.at("type")=="image" && p.at("source").at("data")==encoded &&
                       p.at("source").at("media_type")=="image/jpeg");
            } else if(type=="google") {
                const auto& p=body.at("contents").back().at("parts").back().at("inlineData");
                assert(p.at("mimeType")=="image/jpeg" && p.at("data")==encoded);
            } else assert(false);
            return Response{418,0,{},{}};
        };
        m.call(payload,type=="deepseek"?"unsupported_image":"http");
        assert(transmitted==(type!="deepseek"));
        photo::discard();
    }
}
void privateRegistries() {
    Mock m;
    Json profile={{"id","catalog"},{"name","Private catalog"},{"provider","registry"},
        {"baseURL","https://api.github.com/repos/testing/catalog/contents/index.json"},
        {"apiKey","syntheticSecretPrimary"},{"mirrorURL","https://mirror.example/sub/index.json"},
        {"mirrorKey","syntheticSecretMirror"}};
    auto save=[&](std::string reason=""){
        return m.call({{"op","service.save"},{"value",profile}},reason);
    };
    auto saved=save();
    assert(saved["services"][0]["hasKey"] && saved["services"][0]["hasMirrorKey"]);
    int firstCode=503;
    bool anonymous=false;
    m.transport=[&](const Request& req,const Sink& sink) {
        if(req.url=="https://api.github.com/repos/testing/catalog/contents/index.json") {
            assert(req.headers.at("Accept")=="application/vnd.github.raw+json");
            assert(req.headers.at("Authorization")=="Bearer syntheticSecretPrimary");
            return Response{firstCode,0,{},{}};
        }
        assert(req.url=="https://mirror.example/sub/index.json");
        assert(req.headers.at("Accept")=="application/json");
        assert(!req.headers.contains("X-GitHub-Api-Version"));
        if(anonymous)assert(!req.headers.contains("Authorization"));
        else assert(req.headers.at("Authorization")=="Bearer syntheticSecretMirror");
        sink(R"({"schema":1,"plugins":[{"kind":"model-provider","adapter":"sub2api","id":"sub2api","name":"Sub2API","version":"1.0.0","description":{"en":"Gateway","zh":"网关","ja":"ゲートウェイ"}}]})");
        return Response{200,0,{},{}};
    };
    Json query={{"op","registry.check"},{"serviceId","catalog"}};
    auto response=m.call(query);
    assert(response.at("mirror")==true && response.at("items").size()==1 && m.requests.size()==2);
    for(int blocked:{302,401,403,407,429}) {
        firstCode=blocked;
        auto before=m.requests.size();
        m.call(query,"http");
        assert(m.requests.size()==before+1);
    }
    profile["apiKey"]="";
    profile["mirrorKey"]="";
    profile["mirrorURL"]="https://different.example/index.json";
    save("replace_key");
    profile["mirrorURL"]="https://mirror.example/sub/index.json";
    profile["clearMirrorKey"]=true;
    anonymous=true;
    assert(save()["services"][0]["hasMirrorKey"]==false);
    firstCode=404;
    assert(m.call(query).at("mirror")==true);
    auto invalid=chat();
    invalid["serviceId"]="catalog";
    m.call(invalid,"provider");
}
void memoryContext() {
    Mock m;
    auto profile=demoService();
    profile["stream"]=false;
    m.call({{"op","service.save"},{"value",profile}});
    auto payload=chat();
    Json included{{"id","local-only-id"},{"text","NoteBodyMarker"},{"updated",123},{"pinned",true}};
    Json blocked{{"id","blocked_record"},{"text","DoNotSend"},{"pinned",true}};
    payload["memoryRevision"]=0;
    auto& memory=payload["memories"]=Json::array({included});
    for(const auto flag:{"private","privateMode","temporary","restricted","disabled","expired","deleted"}) {
        auto entry=blocked;
        entry["id"]=std::string("blocked-")+flag;
        entry[flag]=true;
        memory.push_back(entry);
    }
    for(const auto& kv:Json::array({Json{{"enabled",false}},Json{{"scope","another"}},
             Json{{"expiresAt",1}},Json{{"expiresAt","invalid"}}})) {
        auto entry=blocked;
        entry["id"]="filtered-"+std::to_string(memory.size());
        entry.update(kv);
        memory.push_back(entry);
    }
    memory.push_back(blocked);
    memory.push_back(blocked);
    memory.push_back({{"id","unrelated"},{"text","DoNotSend"}}); // passed to ranker, not selected
    memory.push_back({{"id","oversize"},{"text",std::string(8193,'x')+"DoNotSend"},{"pinned",true}});
    bool present=true;
    int turns=0;
    m.transport=[&](const Request& req,const Sink& sink) {
        assert(req.body.find("DoNotSend")==std::string::npos);
        assert(req.body.find("local-only-id")==std::string::npos);
        assert((req.body.find("NoteBodyMarker")!=std::string::npos)==present);
        if(turns++==0)return callTool(sink,"calculate",{{"a",6},{"b",7},{"operation","multiply"}});
        return plain(sink,"42");
    };
    auto response=m.call(payload);
    assert(turns==2 && response.at("text")=="42");
    const Json expected={{"version",1},{"notes",Json::array({{{"id","local-only-id"},{"updated",123}}})}};
    assert(response.at("initialContext")==expected);
    assert(response["info"].at("memoryCount")==1 && !response["info"].contains("memories"));
    assert(response["info"].dump().find("local-only-id")==std::string::npos);
    assert(response.dump().find("NoteBodyMarker")==std::string::npos);
    for(const auto& event:m.events) {
        assert(event.dump().find("local-only-id")==std::string::npos);
        assert(event.dump().find("NoteBodyMarker")==std::string::npos);
        if(event["event"]=="prepared")assert(event["value"]["memoryCount"]==1);
    }
    present=false;
    for(const auto mode:{"temporary","researchWorker"}) {
        auto isolated=payload;
        isolated[mode]=true;
        if(mode==std::string("researchWorker"))isolated["research"]=true;
        isolated["historyOffset"]=2;
        isolated["recoverHistory"]=true;
        isolated["historyEvidence"]=Json::array({{{"index",0},{"user","DoNotSend"}}});
        auto value=m.call(isolated);
        assert(!value.contains("initialContext") && !value["info"].contains("memoryCount"));
        assert(value["info"]["recovered"]==0);
    }
    memory.erase(memory.begin());
    response=m.call(payload);
    assert(!response.contains("initialContext") && response.at("info").at("memoryCount")==0);
    auto expired=payload;
    included["expiresAt"]=1;
    expired["memories"]=Json::array({included});
    assert(!m.call(expired).contains("initialContext"));
    auto legacy=payload;
    included.erase("updated");
    included.erase("expiresAt");
    legacy["memories"]=Json::array({included});
    present=true;
    auto legacyResult=m.call(legacy);
    auto ref=legacyResult.at("initialContext").at("notes").at(0);
    assert(ref.size()==1 && ref.at("id")=="local-only-id");
    m.transport=[](const Request&,const Sink&){return Response{0,0,"network",{}};};
    assert(m.call(legacy,"network").is_null());
}

// A keyless synthetic exchange must preserve Exa highlights for ordinary chat,
// temporary chat and both kinds of worker without copying provider metadata.
void webExcerptChecks() {
    Mock m;
    auto model=demoService();
    model["stream"]=false;
    m.call({{"op","service.save"},{"value",model}});
    m.call({{"op","service.save"},{"value",{{"id","lookup"},{"name","Lookup"},{"provider","exa"},
        {"baseURL","https://lookup.example"},{"apiKey","syntheticSecret"}}}});
    std::string large;
    for(int i=0;i<1400;++i)large+="海🌊";
    const auto samples=Json::array({
        {{"title","Official"},{"url","https://news.example/one"},
            {"highlights",Json::array({"Approved first.", "第二条具体摘录。", "追加の資料。"})},{"internal","OMIT-THIS-FIELD"}},
        {{"title","Backup"},{"url","https://news.example/two"},{"text","Complete article fragment."},
            {"highlights",Json::array({nullptr,3,""," "})}},
        {{"title","Long"},{"url","https://news.example/three"},{"highlights",Json::array({"Entry point. "+large+" End marker."})}},
        {{"title","Unexpected"},{"url","https://news.example/four"},{"highlights",Json::array({Json{{"opaque","HIDDEN-VALUE"}}, "Valid excerpt."})}}
    });
    for(bool worker:{false,true})for(bool temporary:{false,true}) {
        auto ask=chat();
        ask["messages"][0]["content"]="Search for harbor opening times.";
        ask["searchId"]="lookup";
        ask["temporary"]=temporary;
        if(worker) {
            ask["research"]=true;
            ask["researchWorker"]=true;
            ask["approvedResearchSearch"]="lookup";
        }
        m.requests.clear();
        m.events.clear();
        m.grant=true;
        int turns=0,search=0;
        m.transport=[&](const Request& req,const Sink& sink) {
            if(req.url=="https://lookup.example/search") {
                auto body=Json::parse(req.body);
                assert(++search==1 && body.at("contents").at("highlights")==true);
                sink(Json{{"results",samples}}.dump());
                return Response{200,0,{},{}};
            }
            assert(req.url=="https://gateway.example/v1/chat/completions");
            if(++turns==1)return callTool(sink,"web_search",{{"query","harbor"}});
            assert(turns==2);
            for(const auto* phrase:{"Approved first.","第二条具体摘录。","追加の資料。","Complete article fragment.",
                                    "Entry point.","End marker.","Valid excerpt."}) {
                if(req.body.find(phrase)==std::string::npos)std::cerr<<"Missing search excerpt: "<<phrase<<"\n";
                assert(req.body.find(phrase)!=std::string::npos);
            }
            for(const auto* value:{"OMIT-THIS-FIELD","HIDDEN-VALUE","syntheticSecret","�"})
                assert(req.body.find(value)==std::string::npos);
            assert(req.body.size()<11000U);
            return plain(sink,"Four results.");
        };
        auto result=m.call(ask);
        assert(turns==2 && search==1 && m.requests.size()==3);
        if(worker && !temporary) {
            auto evidence=result.at("researchMaterials");
            assert(evidence.size()==4);
            assert(evidence.at(1).at("text")=="Backup\nComplete article fragment.");
            assert(evidence.at(2).at("shortened")==true);
            assert(evidence.at(2).at("text").get<std::string>().size()<=1320);
        } else assert(!result.contains("researchMaterials"));
        for(const auto& event:m.events)assert(event.dump().find("Approved first.")==std::string::npos);
    }
    std::cout<<"Search highlight and text projection checks passed across four modes.\n";
}

void researchContext() {
    Mock m;
    auto model=demoService();
    model["stream"]=false;
    m.call({{"op","service.save"},{"value",model}});
    m.call({{"op","service.save"},{"value",{{"id","search"},{"name","Lookup"},{"provider","exa"},
        {"baseURL","https://lookup.example"},{"apiKey","syntheticSecret"}}}});
    auto ask=chat();
    ask["tools"]=false;
    ask["research"]=true;
    ask["searchId"]="search";
    ask["approvedResearchSearch"]="search";
    m.call(ask,"consent"); // synthesis never contacts search
    ask["researchWorker"]=true;
    ask["reviewPosition"]=2;
    ask["reviewCount"]=3;
    ask["research"]=false;
    m.call(ask,"consent");
    ask["research"]=true;
    ask["approvedResearchSearch"]="other";
    m.call(ask,"consent");
    ask.erase("approvedResearchSearch");
    m.call(ask,"consent");
    ask["approvedResearchSearch"]="search";
    ask["mcpId"]="extra";
    m.call(ask,"consent");
    ask["mcpId"]="";
    assert(m.requests.empty());
    auto disabled=ask;
    disabled["searchId"]="";
    disabled["approvedResearchSearch"]="";
    m.transport=[](const Request& req,const Sink& sink) {
        assert(req.body.find("web_search")==std::string::npos);
        return plain(sink,"OK");
    };
    m.call(disabled);
    assert(m.requests.size()==1);
    const std::string address="https://research.example/guide";
    for(int scenario=0;scenario<4;scenario++) {
        const bool allow=scenario!=0,temporary=scenario==2,broken=scenario==3;
        ask["temporary"]=temporary;
        m.events.clear();
        m.requests.clear();
        m.grant=allow;
        int rounds=0;
        m.transport=[&](const Request& req,const Sink& sink) {
            auto body=Json::parse(req.body);
            if(req.url=="https://lookup.example/search") {
                assert(allow && req.headers.at("x-api-key")=="syntheticSecret");
                assert(body.at("type")=="auto"&&body.at("query")=="harbor"&&body.at("numResults")==5);
                if(broken)return Response{503,0,{},{}};
                sink(R"({"results":[{"url":"https://research.example/guide","title":"Official","highlights":["Exact excerpt"]},
                    {"url":"https://members.example/entry?token=DoNotSend"},
                    {"url":"https://qa:DoNotSend@research.example"},
                    {"url":"https://127.0.0.1/DoNotSend"},
                    {"url":"https://research.example/session/DoNotSend"}]})");
                return Response{200,0,{},{}};
            }
            assert(req.url=="https://gateway.example/v1/chat/completions");
            assert(req.body.find("DoNotSend")==std::string::npos);
            if(rounds++==0) {
                assert(req.body.find("web_search")!=std::string::npos);
                sink(R"({"choices":[{"message":{"role":"assistant","content":"","tool_calls":[{"id":"abc","type":"function","function":{"name":"web_search","arguments":"{\"query\":\"harbor\"}"}}]},"finish_reason":"tool_calls"}],"usage":{"prompt_tokens":2,"completion_tokens":4,"total_tokens":6}})");
            } else {
                assert(req.body.find(allow?address:"user_declined")!=std::string::npos);
                if(allow&&!temporary)assert(req.body.find("[S2]")!=std::string::npos&&
                    req.body.find("Exact excerpt")!=std::string::npos);
                sink(R"({"choices":[{"message":{"role":"assistant","content":"done"},"finish_reason":"stop"}],"usage":{"prompt_tokens":9,"completion_tokens":7,"total_tokens":16}})");
            }
            return Response{200,0,{},{}};
        };
        auto reply=m.call(ask,broken?"http":"");
        if(!broken) {
            auto usage=reply.at("info").at("usage");
            assert(usage.at("inputTokens")==11&&usage.at("outputTokens")==11&&usage.at("totalTokens")==22);
            assert(reply.at("info").dump().find(address)==std::string::npos);
            if(temporary)assert(!reply.contains("researchMaterials"));
            else if(!allow)assert(reply.at("researchMaterials").empty());
            else {
                auto material=reply.at("researchMaterials").at(0);
                assert(material.at("id")=="S2"&&material.at("address")==address&&
                    material.at("text")=="Official\nExact excerpt"&&reply.at("materialsReduced"));
            }
        }
        int modelCalls=0,searchCalls=0,denied=0,results=0,reported=0,permissions=0;
        for(const auto& event:m.events) {
            const auto& name=event.at("event");
            const auto& value=event.at("value");
            assert(event.dump().find("DoNotSend")==std::string::npos);
            if(name=="requestAttempt") {
                if(value=="model")++modelCalls;
                if(value=="search")++searchCalls;
            }
            if(name=="permission")++permissions;
            if(name=="searchDeclined")++denied;
            if(name=="modelUsage")++reported;
            if(name=="searchResults") {
                ++results;
                assert(value.at("count")==5);
                if(temporary)assert(value.at("sources").empty());
                else assert(value.at("sources")==Json::array({address}));
            }
            if(name!="searchResults")assert(event.dump().find(address)==std::string::npos);
            assert(event.dump().find("Exact excerpt")==std::string::npos);
        }
        assert(permissions==1&&denied==(!allow?1:0)&&results==(allow&&!broken?1:0));
        assert(modelCalls==(broken?1:2)&&searchCalls==(allow?1:0)&&reported==modelCalls);
        assert(m.requests.size()==static_cast<size_t>(modelCalls+searchCalls));
    }
    // Five multi-byte passages for the second of three reviewers. Only four
    // fit the per-reviewer quota. The display must match the wire verbatim.
    ask["temporary"]=false;
    m.grant=true;
    Json wire;
    std::string extended;
    for(int n=0;n<1200;n++)extended+="舷🧭";
    m.transport=[&](const Request& req,const Sink& sink) {
        if(req.url=="https://lookup.example/search") {
            auto rows=Json::array();
            for(int i=0;i<5;i++)rows.push_back({{"url",address+std::to_string(i)},{"text",extended+"End"}});
            sink(Json{{"results",rows}}.dump());
            return Response{200,0,{},{}};
        }
        auto last=Json::parse(req.body).at("messages").back();
        if(last.at("role")=="user")return callTool(sink,"web_search",{{"query","harbor"}});
        wire=Json::parse(last.at("content").get<std::string>());
        return plain(sink,"done");
    };
    auto excerpts=m.call(ask);
    const auto& rows=excerpts.at("researchMaterials");
    assert(excerpts.at("materialsReduced")&&rows.size()==4&&wire.size()==4);
    for(size_t n=0;n<rows.size();n++) {
        auto label=std::string("S")+std::to_string(2+3*n);
        auto text=rows[n].at("text").get<std::string>();
        assert(rows[n].at("id")==label&&wire[n].at("source")=="["+label+"]");
        assert(rows[n].at("shortened")&&text.size()<=1320&&text.find("End")!=std::string::npos);
        assert(text.find("�")==std::string::npos&&wire[n].at("excerpt")==text&&wire[n].at("url")==rows[n].at("address"));
    }
    ask["reviewPosition"]=4;
    m.call(ask,"research_plan");
    // Two attempts for a single model round. The provider repeats cumulative
    // usage across SSE frames. Count fallback twice and tokens only once.
    m.call({{"op","proxy.save"},{"value",{{"id","relay"},{"name","Proxy"},
        {"url","https://userX:onlyForMock@proxy.example:443"}}}});
    model["proxyId"]="relay";
    model["fallback"]=true;
    model["stream"]=true;
    m.call({{"op","service.save"},{"value",model}});
    m.events.clear();
    m.requests.clear();
    m.transport=[](const Request& req,const Sink& sink) {
        if(!req.proxy.empty())return Response{0,407,{},{}};
        sink("data: {\"choices\":[{\"delta\":{\"content\":\"yes\"}}],\"usage\":{\"total_tokens\":5}}\n\n");
        sink("data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}],\"usage\":{\"total_tokens\":5}}\n\n");
        sink("data: [DONE]\n\n");
        return Response{200,0,{},{}};
    };
    auto result=m.call(disabled);
    assert(result["info"]["usage"]["totalTokens"]==5&&m.requests.size()==2);
    int attempts=0,readings=0;
    for(const auto& event:m.events) {
        if(event.at("event")=="requestAttempt"&&event.at("value")=="model")++attempts;
        if(event.at("event")=="modelUsage")++readings;
    }
    assert(attempts==2&&readings==1);
}

void effortContext() {
    Mock m;
    auto profile=demoService();
    profile["stream"]=false;
    auto ask=chat();
    ask["depth"]="max";
    ask["tools"]=false;
    auto choose=[&](std::string type,std::string base,std::string name,bool tools=false) {
        profile["provider"]=type;
        profile["baseURL"]=base;
        profile["model"]=name;
        auto state=m.call({{"op","service.save"},{"value",profile}});
        auto before=m.requests.size();
        auto preview=m.call({{"op","effort.preview"},{"serviceId","model"},{"tools",tools},
            {"revision",state.at("revision")}});
        assert(before==m.requests.size()&&preview.dump().find("https://")==std::string::npos);
        return preview;
    };
    const std::string direct="https://api.openai.com/v1";
    auto preview=choose("openai",direct,"gpt-5-pro");
    // The earlier SDK lacks finished-request metadata. In that case it must
    // not produce a preview from its preliminary appliedEffort field.
    if(preview.empty()) {
        m.transport=[](const Request&,const Sink& sink){return plain(sink,"legacy");};
        assert(!m.call(ask).at("info").contains("effort"));
        std::cout<<"Legacy provider SDK has no verified effort metadata.\n";
        return;
    }
    assert(preview.at("high").at("compatibilityIssue")=="responses_required");
    const auto original=m.data.at("services");
    m.call(ask,"responses_required");
    ask["mcpId"]="not-discovered";
    m.call(ask,"responses_required");
    ask.erase("mcpId");
    assert(m.requests.empty()&&m.data.at("services")==original);
    preview=choose("openai",direct,"gpt-6.3-astra",true);
    assert(preview.at("max").at("compatibilityIssue")=="responses_tools");
    ask["tools"]=true;
    m.call(ask,"responses_tools");
    ask["mcpId"]="not-discovered";
    m.call(ask,"responses_tools");
    ask.erase("mcpId");
    ask["tools"]=false;
    assert(m.requests.empty());
    m.transport=[](const Request& req,const Sink& sink) {
        assert(req.url=="https://api.openai.com/v1/chat/completions");
        assert(Json::parse(req.body).at("reasoning_effort")=="xhigh");
        return plain(sink,"yes");
    };
    auto result=m.call(ask);
    auto effort=result.at("info").at("effort");
    assert(effort.at("selected")=="max"&&effort.at("effortSource")=="mapped"&&
        effort.at("appliedEffort")=="xhigh"&&effort.at("effortField")=="reasoning_effort"&&
        effort.at("effortValue")=="xhigh");
    auto current=m.call({{"op","config"}}).at("services").at(0);
    assert(current.at("baseURL")==direct&&current.at("provider")=="openai");
    // A private gateway must keep its route even for a model ID that would
    // require a different API at the first-party origin.
    preview=choose("openai","https://gateway.example/v1","gpt-5-pro");
    assert(!preview.at("low").contains("compatibilityIssue"));
    m.transport=[](const Request& req,const Sink& sink) {
        assert(req.url=="https://gateway.example/v1/chat/completions");
        return plain(sink,"yes");
    };
    ask["depth"]="low";
    assert(m.call(ask)["info"]["effort"]["appliedEffort"]=="high");
    choose("openai","https://gateway.example/v1","unknown-model");
    ask["depth"]="auto";
    result=m.call(ask);
    effort=result.at("info").at("effort");
    assert(effort.at("selected")=="auto"&&result.at("info").at("depth")!="auto"&&
           effort.at("effortSource")=="unmapped"&&effort.at("appliedEffort")=="auto"&&
           !effort.contains("effortField"));
    choose("openai-responses",direct,"gpt-5-pro");
    ask["depth"]="max";
    m.transport=[](const Request& req,const Sink& sink) {
        assert(req.url=="https://api.openai.com/v1/responses");
        assert(Json::parse(req.body)["reasoning"]["effort"]=="high");
        sink(R"({"status":"completed","output_text":"yes"})");
        return Response{200,0,{},{}};
    };
    effort=m.call(ask)["info"]["effort"];
    assert(effort.at("effortField")=="reasoning.effort"&&effort.at("effortValue")=="high");
    choose("google","https://generativelanguage.googleapis.com/v1beta","gemini-2.5-flash-lite");
    m.transport=[](const Request& req,const Sink& sink) {
        assert(req.url.find("https://generativelanguage.googleapis.com/v1beta/")==0);
        assert(Json::parse(req.body)["generationConfig"]["thinkingConfig"]["thinkingBudget"]==3072);
        sink(R"({"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"yes"}]}}]})");
        return Response{200,0,{},{}};
    };
    effort=m.call(ask)["info"]["effort"];
    assert(effort.at("appliedEffort")=="budget"&&effort.at("effortValue")=="3072");
    choose("anthropic","https://api.anthropic.com/v1","claude-opus-4-6");
    m.transport=[](const Request& req,const Sink& sink) {
        auto body=Json::parse(req.body);
        assert(req.url=="https://api.anthropic.com/v1/messages");
        assert(body["output_config"]["effort"]=="max"&&body["thinking"]["type"]=="adaptive");
        sink(R"({"type":"message","content":[{"type":"text","text":"yes"}],"stop_reason":"end_turn"})");
        return Response{200,0,{},{}};
    };
    effort=m.call(ask)["info"]["effort"];
    assert(effort.at("effortSource")=="native"&&effort.at("thinkingType")=="adaptive"&&
        effort.at("effortField")=="output_config.effort"&&effort.at("outputLimit")==8192);
    choose("deepseek","https://api.deepseek.com","deepseek-v4-pro");
    ask["depth"]="medium";
    m.transport=[](const Request& req,const Sink& sink) {
        assert(req.url.find("https://api.deepseek.com/")==0);
        auto body=Json::parse(req.body);
        assert(body.at("reasoning_effort")=="high"&&body.at("thinking").at("type")=="enabled");
        return plain(sink,"yes");
    };
    effort=m.call(ask)["info"]["effort"];
    assert(effort.at("selected")=="medium"&&effort.at("appliedEffort")=="high"&&
        effort.at("effortSource")=="mapped"&&effort.at("thinkingType")=="enabled");
    m.call({{"op","effort.preview"},{"serviceId","model"},{"revision",0}},"consent");
    std::cout<<"Effort metadata and compatibility checks passed for five API formats.\n";
}

void workerModes() {
    Mock m;
    auto profile=demoService();
    auto preview=[&](const std::string& depth="auto") {
        const auto before=m.requests.size();
        auto options=m.call({{"op","effort.preview"},{"serviceId","model"},{"researchWorker",true},
            {"revision",Json::parse(m.data.at("services")).at("revision")},{"depth",depth}});
        assert(m.requests.size()==before&&options.dump().find("https://")==std::string::npos);
        return options;
    };
    auto choose=[&](const std::string& provider,const std::string& base,const std::string& model,bool stream=false) {
        profile.update({{"provider",provider},{"baseURL",base},{"model",model},{"stream",stream}});
        m.call({{"op","service.save"},{"value",profile}});
        return preview();
    };
    auto worker=[](const Json& options,const std::string& mode) {
        auto q=chat();
        q.update({{"research",true},{"researchWorker",true},{"workerMode",mode},{"reviewCount",2},
            {"depth","auto"},{"tools",false},{"approvedWorker",{{"count",2},{"mode",mode},{"settings",options.at(mode)}}}});
        return q;
    };
    const std::string deep="https://api.deepseek.com",open="https://api.openai.com/v1";
    const auto flash=choose("deepseek",deep,"deepseek-v4-flash");
    if(!flash.at("standard").contains("selected")) {
        assert(!flash.contains("extended")&&!flash.contains("fast"));
        return; // No finished-request metadata on older SDKs.
    }
    assert(flash.at("standard").at("effortValue")=="high"&&!flash.at("standard").contains("outputLimit"));
    assert(flash.at("extended").at("effortValue")=="high"&&flash.at("extended").at("outputLimit")==8192);
    assert(flash.at("fast").at("effortField")=="thinking.type"&&flash.at("fast").at("effortValue")=="disabled"&&
        flash.at("fast").at("outputField")=="max_tokens"&&flash.at("fast").at("outputLimit")==2048);
    const auto fast=worker(flash,"fast");
    for(const auto& key:{"workerMode","approvedWorker","researchWorker","research"}) {
        auto q=fast;q.erase(key);m.call(q,"consent");
    }
    auto rejected=fast;rejected["approvedWorker"]["count"]=1;m.call(rejected,"consent");
    rejected=fast;rejected["approvedWorker"]["settings"]["outputLimit"]=8192;m.call(rejected,"consent");
    rejected=fast;rejected["workerMode"]="extended";m.call(rejected,"consent");
    rejected=fast;rejected["workerMode"]=rejected["approvedWorker"]["mode"]="custom";m.call(rejected,"consent");
    rejected=fast;rejected["params"]={{"max_completion_tokens",1024}};m.call(rejected,"consent");
    rejected=worker(flash,"standard");rejected["depth"]="low";m.call(rejected,"consent");
    rejected=fast;rejected["approvedRevision"]=0;rejected["approvedService"]="model";m.call(rejected,"consent");
    assert(m.requests.empty());
    m.transport=[](const Request&,const Sink& sink){return plain(sink,"done");};
    auto body=[&](const Json& payload) {
        const auto before=m.requests.size();
        m.call(payload);
        assert(m.requests.size()==before+1);
        return Json::parse(m.requests.back().body);
    };
    auto normal=body(worker(flash,"standard"));
    assert(!normal.contains("max_tokens")&&normal.at("reasoning_effort")=="high");
    auto fixed=body(worker(flash,"extended"));
    assert(fixed.at("max_tokens")==8192&&fixed.at("thinking").at("type")=="enabled");
    auto quick=body(fast);
    assert(quick.at("max_tokens")==2048&&quick.at("thinking").at("type")=="disabled"&&!quick.contains("reasoning_effort"));
    for(bool synthesis:{false,true}) {
        auto single=chat();single["research"]=synthesis;single["depth"]="low";
        auto request=body(single);
        assert(!request.contains("max_tokens")&&request.at("reasoning_effort")=="low");
    }
    // A tool round must keep the approved ceiling and disabled thinking.
    int round=0;
    m.transport=[&](const Request& req,const Sink& sink) {
        const auto request=Json::parse(req.body);
        assert(request.at("max_tokens")==2048&&request.at("thinking").at("type")=="disabled");
        return ++round==1?callTool(sink,"calculate",{{"a",6},{"b",7},{"operation","multiply"}}):plain(sink,"42");
    };
    auto tools=fast;tools["tools"]=true;
    assert(m.call(tools).at("text")=="42"&&round==2);
    assert(choose("deepseek",deep,"deepseek-flash").contains("fast"));
    const auto before=m.requests.size();
    for(auto model:{"deepseek-v4-pro","deepseek-v4-flash-vision-exp","deepseek-flash-20260101","other"}) {
        auto options=choose("deepseek",deep,model);
        assert(!options.contains("fast"));
        m.call(fast,"consent");
        if(model==std::string("other")) {
            assert(!options.contains("extended")&&options.at("restriction")=="unmapped");
            m.call(worker(flash,"extended"),"consent");
        }
    }
    for(const auto& base:{deep+"/v1",deep+".example",deep+":443"}) {
        auto options=choose("deepseek",base,"deepseek-v4-flash");
        assert(options.at("restriction")=="endpoint"&&!options.contains("extended")&&!options.contains("fast"));
        m.call(fast,"consent");m.call(worker(flash,"extended"),"consent");
    }
    choose("deepseek",deep,"deepseek-flash");
    auto config=Json::parse(m.data.at("services"));
    config["services"][0]["params"]={{"max_tokens",1536}};
    m.data["services"]=config.dump();
    assert(preview().at("restriction")=="custom");
    m.call(fast,"consent");m.call(worker(flash,"extended"),"consent");
    assert(m.requests.size()==before);
    const auto openai=choose("openai",open,"gpt-5.4");
    assert(openai.at("extended").at("outputField")=="max_completion_tokens");
    m.transport=[](const Request&,const Sink& sink){return plain(sink,"ok");};
    auto request=body(worker(openai,"extended"));
    assert(request.at("max_completion_tokens")==8192&&request.at("reasoning_effort")=="medium");
    auto responses=choose("openai-responses",open,"gpt-5.4");
    m.transport=[](const Request&,const Sink& sink) {
        sink(R"({"status":"completed","output_text":"yes"})");return Response{200,0,{},{}};
    };
    request=body(worker(responses,"extended"));
    assert(request.at("max_output_tokens")==8192&&request.at("reasoning").at("effort")=="medium");
    auto anthropic=choose("anthropic","https://api.anthropic.com/v1","claude-opus-4-6");
    assert(anthropic.at("standard").at("outputLimit")==8192&&!preview("medium").contains("extended"));
    m.transport=[](const Request&,const Sink& sink) {
        sink(R"({"type":"message","content":[{"type":"text","text":"yes"}],"stop_reason":"end_turn"})");
        return Response{200,0,{},{}};
    };
    request=body(worker(anthropic,"extended"));
    assert(request.at("max_tokens")==8192&&request.at("output_config").at("effort")=="medium");
    auto gemini=choose("google","https://generativelanguage.googleapis.com/v1beta","gemini-2.5-flash-lite");
    assert(gemini.at("extended").at("outputField")=="generationConfig.maxOutputTokens");
    m.transport=[](const Request&,const Sink& sink) {
        sink(R"({"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"yes"}]}}]})");
        return Response{200,0,{},{}};
    };
    auto generation=body(worker(gemini,"extended")).at("generationConfig");
    assert(generation.at("maxOutputTokens")==8192&&generation.at("thinkingConfig").at("thinkingBudget")==1024);
    Mock local;
    auto device=demoService();
    device["baseURL"]="https://127.0.0.1:19648/v1";device["model"]="gpt-5.4";
    local.call({{"op","service.save"},{"value",device}});
    auto choices=local.call({{"op","effort.preview"},{"serviceId","model"},{"researchWorker",true}});
    assert(choices.at("restriction")=="local"&&!choices.contains("extended"));
    rejected=worker(openai,"extended");rejected["approvedLocal"]=true;
    local.call(rejected,"consent");
    assert(local.requests.empty());
    std::cout<<"Research settings verified across five API formats, tool continuations and restricted routes.\n";
}

void workerOutcomes() {
    Mock m;
    auto model=demoService(),q=chat();
    q.update({{"research",true},{"researchWorker",true},{"tools",false}});
    auto scenario=[&](const std::string& provider,bool streaming,const std::string& bytes,
                      const std::string& expected,bool usage=false) {
        model["provider"]=provider;model["stream"]=streaming;
        m.call({{"op","service.save"},{"value",model}});
        m.events.clear();m.requests.clear();
        m.transport=[&](const Request&,const Sink& sink) {
            for(char c:bytes)if(!sink(std::string_view(&c,1)))break;
            return Response{200,0,{},{}};
        };
        assert(m.call(q,expected).is_null()&&m.requests.size()==1);
        bool reported=false;
        for(const auto& event:m.events) {
            assert(event.at("event")!="delta"&&event.dump().find("OMIT")==std::string::npos);
            if(event.at("event")=="modelUsage"&&event.at("value").at("outputTokens")==17)reported=true;
        }
        assert(reported==usage);
    };
    scenario("openai",false,R"({"choices":[{"message":{"content":"OMIT"},"finish_reason":"length"}],"usage":{"completion_tokens":17}})","worker_length",true);
    scenario("openai",false,R"({"choices":[{"message":{"refusal":"OMIT"},"finish_reason":"length"}]})","worker_refused");
    scenario("openai",true,"data: {\"choices\":[{\"delta\":{\"content\":\"OMIT\"},\"finish_reason\":\"content_filter\"}]}\n\ndata: [DONE]\n\n","worker_refused");
    scenario("deepseek",true,"data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"length\"}],\"usage\":{\"completion_tokens\":17}}\n\ndata: [DONE]\n\n","worker_length",true);
    scenario("anthropic",false,R"({"type":"message","content":[{"type":"text","text":"OMIT"}],"stop_reason":"max_tokens"})","worker_length");
    scenario("anthropic",false,R"({"type":"message","content":[],"stop_reason":"model_context_window_exceeded"})","truncated");
    scenario("google",false,R"({"candidates":[{"finishReason":"MAX_TOKENS","content":{"parts":[{"text":"OMIT"}]}}]})","worker_length");
    scenario("openai-responses",false,R"({"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output_text":"OMIT"})","worker_length");
    scenario("openai-responses",false,R"({"status":"incomplete","output_text":"OMIT"})","truncated");
    scenario("openai-responses",true,"data: {\"type\":\"response.incomplete\",\"response\":{\"status\":\"incomplete\",\"output_text\":\"OMIT\"}}\n\n","truncated");
    m.transport=[](const Request& r,const Sink&){cancel(r.id);return Response{0,0,"network",{}};};
    m.requests.clear();m.call(q,"cancelled");assert(m.requests.size()==1);
    std::cout<<"Incomplete and declined research responses omitted without retries.\n";
}

void researchMergeChecks() {
    Mock m;
    const std::string gap="\n[excerpt shortened locally]\n";
    const auto verify=[&](const std::string& text,const std::string& expected) {
        Json reports=Json::array({{{"id","absent"},{"failed",true},{"text",std::string(6000,'z')}},
                                  {{"id","done"},{"text",text}}});
        auto result=m.call({{"op","merge"},{"query","Which port?"},{"reports",reports}});
        assert(result.at("failed")==Json::array({"absent"}));
        assert(result.value("shortened",Json::array())==(text==expected?Json::array():Json::array({1})));
        auto content=result.at("messages").front().at("content").get<std::string>();
        auto start=content.find('\n')+1;
        auto rows=Json::parse(content.substr(start,content.find('\n',start)-start));
        assert(rows.size()==1&&rows.front().at("text")==expected&&expected.size()<=4096);
    };
    for(size_t n:{4095,4096,4097,65536}) {
        std::string text(n,'x');
        verify(text,n<=4096?text:std::string(2033,'x')+gap+std::string(2034,'x'));
    }
    // Force each possible interior byte of two-, three- and four-byte
    // characters across both cuts. Neither fragment may survive the cut.
    for(const std::string glyph:{"é","港","🧭"})for(size_t offset=1;offset<glyph.size();++offset) {
        const std::string left(2033-offset,'a'),right(2034-offset,'b');
        verify(left+glyph+std::string(100,'y')+glyph+right,left+gap+right);
    }
    auto malformed=std::string(R"({"op":"merge","id":"bad","query":"q","reports":[{"id":"w","text":")")+
        std::string(5000,'x')+char(0x80)+std::string(5000,'y')+R"("}]})";
    assert(Json::parse(run(m,malformed)).at("error")=="invalid");
    Json duplicate=Json::array({{{"id","dup"},{"text",std::string(6000,'a')}},{{"id","dup"},{"text","ok"}}});
    m.call({{"op","merge"},{"query","q"},{"reports",duplicate}},"agent");
    assert(m.requests.empty());
}

void researchPlanChecks() {
    Mock m;
    Json q={{"op","research"},{"query","Compare ports"},{"parallelism",2},{"topics",{"Scope","Details"}}};
    auto jobs=m.call(q).at("jobs");
    assert(jobs.size()==2);
    assert(jobs[0]["messages"].dump().find("Details")==std::string::npos);
    assert(jobs[1]["messages"].dump().find("Scope")==std::string::npos);
    for(const auto& bad:std::vector<Json>{Json::array(),{"One","Two","Three","Four"},
        {"Scope","sCOPE"},{std::string(513,'a')},{"   "},{std::string("a\0b",3)}}) {
        q["topics"]=bad;
        m.call(q,"research_plan");
    }
    q["topics"]=Json::array({std::string(512,'a')});
    assert(m.call(q).at("jobs").size()==1);
    q["budget"]=1024;
    q["query"]=std::string(8192,'x');
    m.call(q,"context");
    assert(m.requests.empty());
}
void sourceIsolation() {
    Mock m;
    auto primary=Json{{"id","book"},{"provider","registry"},{"name","Test catalog"},
        {"baseURL","https://first.example/index.json"},{"apiKey","syntheticSecretPrimary"},
        {"mirrorURL","https://second.example/index.json"},{"mirrorKey","syntheticSecretMirror"}};
    auto save=[&](const Json& item,const std::string& error="") {
        return m.call({{"op","service.save"},{"value",item}},error);
    };
    auto config=save(primary);
    auto source=config["services"][0]["sourceId"];
    bool reflect=false,move=false;
    m.transport=[&](const Request& req,const Sink& sink) {
        assert(req.url=="https://first.example/index.json");
        assert(req.headers.at("Authorization")=="Bearer syntheticSecretPrimary");
        if(move) {
            auto edit=primary;
            edit["baseURL"]="https://move.example/index.json";
            edit["apiKey"]="syntheticSecretNew";
            edit["mirrorKey"]="syntheticSecretMirrorNew";
            save(edit);
        }
        if(reflect) {
            // JSON-escaped key reflection must not enter an encrypted catalog snapshot.
            sink(R"({"schema":1,"plugins":[{"id":"shared","kind":"model-provider","name":"synthetic\u0053ecretPrimary","adapter":"openai","version":"1.0.0","description":{"en":"Test","zh":"示例","ja":"例"}}]})");
        } else {
            sink(R"({"schema":1,"plugins":[{"id":"shared","kind":"model-provider","name":"Local test","adapter":"openai","version":"1.0.0","description":{"en":"Test","zh":"示例","ja":"例"}}]})");
        }
        return Response{200,0,{},{}};
    };
    auto catalog=Json{{"op","catalog.refresh"},{"sourceId",source},{"revision",config.at("revision")}};
    auto manifest=m.call(catalog).at("items").at(0);
    auto install=Json{{"op","plugin.install"},{"revision",config["revision"]},
        {"sourceId",source},{"pluginId","shared"},{"entry",manifest}};
    config=m.call(install);
    auto service=demoService();
    service["binding"]={{"sourceId",source},{"id","shared"},{"adapter","openai"}};
    config=save(service);
    auto protectedModel=Json::parse(m.data.at("services")).at("services").at(1);
    auto stale=service;
    stale["apiKey"]="";
    stale["baseURL"]="https://other.example/v1";
    save(stale,"replace_key");
    stale=service;
    stale["binding"]["sourceId"]="official";
    stale["apiKey"]="";
    save(stale,"catalog_changed");
    stale=service;
    stale.erase("binding");
    save(stale,"catalog_changed");
    auto second=primary;
    second["name"]="Renamed";
    second["apiKey"]="";second["mirrorKey"]="";
    config=save(second);
    assert(config.at("services").at(0).at("sourceId")==source);
    auto moved=second;
    moved["baseURL"]="https://different.example/index.json";
    moved["apiKey"]="syntheticSecretOther";
    save(moved,"replace_key");
    catalog["revision"]=config["revision"];
    reflect=true;m.call(catalog,"catalog");
    assert(m.data.at("catalog-"+source.get<std::string>()).find("syntheticSecret")==std::string::npos);
    reflect=false;move=true;
    m.call(catalog,"catalog_changed");
    config=m.call({{"op","config"}});
    auto newer=config.at("services").at(0).at("sourceId");
    assert(newer!=source&&config.at("installations").at(0).at("sourceId")==source);
    assert(!m.data.count("catalog-"+source.get<std::string>()));
    moved["baseURL"]="https://move.example/index.json";
    moved["apiKey"]="syntheticSecretOther";
    moved["mirrorKey"]="";
    config=save(moved);
    assert(config.at("services").at(0).at("sourceId")!=newer);
    assert(Json::parse(m.data.at("services")).at("services").at(1)==protectedModel);
    assert(m.requests.size()==3);
}

// Only an in-memory transport is used, even for official service URLs.
static void webFixtures(Mock& m) {
    auto model=demoService();
    model["stream"]=false;
    auto save=[&](Json service){return m.call({{"op","service.save"},{"value",service}});};
    save(model);
    save({{"id","exa"},{"provider","exa"},{"baseURL","https://api.exa.ai"},
        {"name","Official"},{"apiKey","syntheticSecretExa"}});
    save({{"id","tavily"},{"provider","tavily"},{"baseURL","https://api.tavily.com"},
        {"name","Paid"},{"apiKey","syntheticSecretTavily"}});
    save({{"id","brave"},{"provider","brave"},{"baseURL","https://api.search.brave.com"},
        {"name","Temporary"},{"apiKey","syntheticSecretBrave"}});
    auto cfg=save({{"id","trial"},{"provider","tavily"},{"baseURL","https://api.tavily.com"},
        {"name","No key"},{"keyless",true}});
    assert(cfg.at("services").back().at("keyless")&&!cfg.at("services").back().at("hasKey"));
}
void webRoutes() {
    const std::string url="https://example.com/a",query="harbor? & C++";
    for(bool read:{false,true})for(const std::string id:{"exa","tavily","trial","brave"}) {
        const bool brave=id=="brave",exa=id=="exa",trial=id=="trial";
        if(brave&&read)continue;
        Mock m;
        webFixtures(m);
        m.grant=true;
        auto q=chat();
        q["tools"]=false;q["temporary"]=brave;q["incremental"]=true;
        q[read?"readId":"searchId"]=id;
        const std::string name=read?"page_read":"web_search";
        const Json args{{read?"url":"query",read?url:query}};
        const std::string service=exa?"https://api.exa.ai":brave?"https://api.search.brave.com":"https://api.tavily.com";
        int turns=0,contacts=0;
        m.transport=[&](const Request& req,const Sink& sink) {
            if(req.url=="https://gateway.example/v1/chat/completions") {
                auto body=Json::parse(req.body);
                auto tools=body.at("tools");
                assert(tools.size()==1&&tools[0].at("function").at("name")==name);
                assert(req.body.find("syntheticSecret")==std::string::npos);
                if(++turns==1)return callTool(sink,name,args);
                assert(turns==2&&req.body.find("OMIT")==std::string::npos);
                auto result=Json::parse(body.at("messages").back().at("content").get<std::string>());
                auto rows=result.at("results");
                assert(rows.size()==1&&rows[0].at("url")==url&&rows[0].at("publishedDate")=="2026-01-01");
                auto text=rows[0].at("text").get<std::string>();
                assert(text.find("Excerpt")==0&&text.find("�")==std::string::npos);
                if(read)assert(result.at("truncated")&&text.size()<=12000&&text.size()>11995);
                else assert(result.at("failedCount")==1);
                return plain(sink,"Complete.");
            }
            assert(++contacts==1&&turns==1&&req.proxy.empty());
            assert(req.url.find(service)==0&&req.body.find("syntheticSecret")==std::string::npos);
            auto headers=req.headers;
            if(brave) {
                assert(req.method=="GET"&&req.body.empty()&&headers.at("X-Subscription-Token")=="syntheticSecretBrave");
                assert(req.url.find("/res/v1/web/search?q=harbor%3F%20%26%20C%2B%2B&count=5&")!=std::string::npos);
            } else {
                assert(req.method=="POST"&&req.url==service+(read?(exa?"/contents":"/extract"):"/search"));
                auto body=Json::parse(req.body);
                if(read)assert(body.at("urls")==Json::array({url})&&!body.contains("query"));
                else assert(body.at("query")==query&&body.at(exa?"numResults":"max_results")==5);
                if(exa)assert(headers.at("x-api-key")=="syntheticSecretExa");
                else if(trial) {
                    assert(headers.at("X-Tavily-Access-Mode")=="keyless"&&!headers.contains("Authorization"));
                    assert(headers.dump().find("syntheticSecret")==std::string::npos);
                } else assert(headers.at("Authorization")=="Bearer syntheticSecretTavily"&&
                              !headers.contains("X-Tavily-Access-Mode"));
            }
            std::string text="Excerpt";
            if(read)for(int i=0;i<5000;i++)text+="海";
            Json hit{{"url",url},{"title","Guide"},{"metadata","OMIT"},
                {brave?"page_age":exa?"publishedDate":"published_date","2026-01-01"}};
            if(exa&&!read)hit["highlights"]=Json::array({text});
            else hit[exa?"text":brave?"description":read?"raw_content":"content"]=text;
            Json data{{"results",Json::array({hit})}};
            if(!read) {
                data["results"].push_back(hit); // Duplicate and malformed results are not evidence.
                data["results"].push_back({{"url","http://127.0.0.1/OMIT"},{"text","OMIT"}});
            } else if(exa)data["statuses"]=Json::array({{{"id",url},{"status","success"}}});
            else data["failed_results"]=Json::array();
            sink((brave?Json{{"web",data}}:data).dump());
            return Response{200,0,{},{}};
        };
        auto result=m.call(q);
        assert(contacts==1&&turns==2&&result.at("text")=="Complete.");
        int approvals=0,partial=0;
        for(const auto& e:m.events) {
            assert(e.dump().find("Excerpt")==std::string::npos&&e.dump().find("?q=")==std::string::npos);
            if(e.at("event")=="permission") {
                ++approvals;
                const auto& event=e.at("value");
                assert(event.at("tool")==name&&event.at("arguments")==args);
                const auto& review=event.at("web");
                assert(review.at("service").at("baseURL")==service&&review.at("service").at("keyless")==trial);
                assert(review.at("model").at("baseURL")=="https://gateway.example/v1");
            } else {
                if(e.at("event")=="webPartial")++partial;
                assert(e.dump().find(query)==std::string::npos&&e.dump().find(url)==std::string::npos);
            }
        }
        assert(approvals==1&&partial==1);
        for(const auto& s:{result.dump(),m.data.at("services")})
            for(const auto& marker:{url,query,std::string("Excerpt")})assert(s.find(marker)==std::string::npos);
    }
    std::cout<<"Seven approved web routes passed request, response and disclosure checks.\n";
}

void webBoundaries() {
    Mock m;
    webFixtures(m);
    const auto save=[&](Json item,std::string error="") {
        return m.call({{"op","service.save"},{"value",item}},error);
    };
    Json draft{{"id","tavily"},{"provider","tavily"},{"name","Draft"},
               {"baseURL","https://api.tavily.com"},{"keyless",true}};
    save(draft,"web_key"); // Never inherit a paid credential when switching modes.
    draft["clearKey"]=true;
    draft["apiKey"]="syntheticSecretOther";
    save(draft,"web_key");
    draft["apiKey"]="";
    for(const auto host:{"https://api.tavily.com.example","https://api.tavily.com:443",
                         "https://api.tavily.com/other","http://api.tavily.com"}) {
        draft["baseURL"]=host;save(draft,"endpoint");
    }
    draft["baseURL"]="https://api.search.brave.com";draft["provider"]="brave";
    save(draft,"web_key");
    draft["baseURL"]="https://api.exa.ai";draft["provider"]="exa";
    save(draft,"web_key");
    draft["baseURL"]="https://api.tavily.com";draft["provider"]="tavily";
    assert(!save(draft).at("services").at(2).at("hasKey"));
    draft.erase("keyless");
    draft["apiKey"]="bad key";save(draft,"web_key");
    draft["apiKey"]="";
    save(draft);
    auto q=chat();
    q["searchId"]="tavily";m.call(q,"web_key"); // No implicit trial.
    q["searchId"]="brave";m.call(q,"tool");
    q["searchId"]="";q["readId"]="brave";q["temporary"]=true;m.call(q,"tool");
    q["readId"]="missing";m.call(q,"missing");
    q["readId"]="model";m.call(q,"tool");
    q["readId"]="trial";q["research"]=true;m.call(q,"consent");
    q["researchWorker"]=true;m.call(q,"consent");
    q["readId"]="";q["searchId"]=q["approvedResearchSearch"]="brave";m.call(q,"consent");
    q["searchId"]="trial";m.call(q,"consent");
    q["searchId"]="";m.call(q,"consent");
    for(const auto id:{"exa","tavily","brave"}) {
        auto bad=chat();bad["serviceId"]=id;m.call(bad,"provider");
        for(const auto op:{"probe","effort.preview"})m.call({{"op",op},{"serviceId",id}},"provider");
    }
    auto device=demoService();
    device["id"]="nearby";device["baseURL"]="https://127.0.0.1:19648/v1";device["apiKey"]="syntheticSecretLocal";
    save(device);
    q=chat();q["serviceId"]="nearby";q["approvedLocal"]=true;q["readId"]="trial";
    m.call(q,"local_route");
    assert(m.requests.empty());

    q=chat();q["tools"]=false;
    m.transport=[](const Request& req,const Sink& sink) {
        assert(!Json::parse(req.body).contains("tools"));
        return callTool(sink,"page_read",{{"url","https://example.com/a"}});
    };
    m.call(q,"tool");
    q["readId"]="trial";
    for(const auto link:{"http://example.com/a","https://127.0.0.1/a","https://u:p@example.com",
                        "https://private.home/a","https://example.com/hidden?token=masked","https://example.com/a#x",
                        "https://example.com/secret","https://example.com/0123456789abcdef0123456789abcdef",
                        "https://private.invalid/a","https://localhost/a","https://[::1]/","https://example.com/%2e%2e"}) {
        m.transport=[&](const Request& r,const Sink& sink) {
            assert(r.url=="https://gateway.example/v1/chat/completions");
            return callTool(sink,"page_read",{{"url",link}});
        };
        m.call(q,"web_url");
    }
    m.transport=[](const Request&,const Sink& sink) {
        return callTool(sink,"page_read",{{"url","https://example.com/a"},{"provider","other"}});
    };
    m.call(q,"tool");
    for(const auto& e:m.events)assert(e.at("event")!="permission");
    save({{"id","bridge"},{"provider","mcp"},{"name","Tools"},{"baseURL","https://tools.example/bridge"}});
    q["searchId"]="exa";q["mcpId"]="bridge";
    m.transport=[&](const Request& r,const Sink& sink) {
        auto body=Json::parse(r.body);
        if(r.url=="https://tools.example/bridge") {
            Json result=Json::object();
            if(body.at("method")=="tools/list") {
                result["tools"]=Json::array();
                for(auto name:{"web_search","page_read","other"})
                    result["tools"].push_back({{"name",name},{"inputSchema",{{"type","object"}}}});
            }
            sink(Json{{"jsonrpc","2.0"},{"id",body.at("id")},{"result",result}}.dump());
            return Response{200,0,{},{}};
        }
        const auto count=1u+!q.value("searchId","").empty()+!q.value("readId","").empty();
        assert(body.at("tools").size()==count&&r.body.find("remote__other")!=std::string::npos);
        for(const auto blocked:{"remote__web_search","remote__page_read"})
            assert(r.body.find(blocked)==std::string::npos);
        return plain(sink,"OK");
    };
    m.call(q);
    q["readId"]="";m.call(q);
    q["searchId"]="";m.call(q);
    q["readId"]="trial";m.call(q);
    std::cout<<"Web availability, URL privacy, local chat, research and duplicate bindings verified.\n";
}

void researchWebChoices() {
    std::string full;
    for(int i=0;i<512;++i)full+="🧭";
    assert(full.size()==2048);
    for(const std::string mode:{"paid","trial","deny","rotate","large"}) {
        Mock m;
        webFixtures(m);
        const bool trial=mode=="trial",deny=mode=="deny",rotate=mode=="rotate",large=mode=="large";
        m.grant=!deny;
        auto q=chat();
        q.update({{"research",true},{"researchWorker",true},{"tools",false},{"temporary",trial},
                  {"searchId",trial?"trial":"tavily"},{"approvedResearchSearch",trial?"trial":"tavily"}});
        int approvals=0,queries=0,rounds=0;
        m.pendingApproval=[&](const Json& e) {
            ++approvals;
            const auto& value=e.at("value");
            assert(value.at("arguments").at("query")==full);
            const auto& recipient=value.at("web").at("service");
            assert(recipient.at("keyless")==trial&&recipient.at("hasKey")==!trial);
            if(rotate)m.call({{"op","service.save"},{"value",{{"id","tavily"},{"provider","tavily"},
                {"name","Changed"},{"baseURL","https://api.tavily.com"},{"apiKey","syntheticSecretReplacement"}}}});
        };
        m.transport=[&](const Request& r,const Sink& sink) {
            if(r.url=="https://api.tavily.com/search") {
                assert(++queries==1&&approvals==1&&Json::parse(r.body).at("query")==full);
                assert(r.headers.contains("X-Tavily-Access-Mode")==trial&&r.headers.contains("Authorization")==!trial);
                sink(R"({"results":[{"url":"https://example.com/a","content":"Approved source"}]})");
                return Response{200,0,{},{}};
            }
            assert(r.url=="https://gateway.example/v1/chat/completions");
            if(++rounds==1) {
                const auto tools=Json::parse(r.body).at("tools");
                assert(tools.size()==1&&tools.at(0).at("function").at("name")=="web_search");
                return callTool(sink,"web_search",{{"query",large?std::string(513,'x'):full}});
            }
            assert(r.body.find(deny?"user_declined":"Approved source")!=std::string::npos);
            return plain(sink,"Done");
        };
        auto result=m.call(q,rotate?"consent":large?"tool":"");
        assert(approvals==!large&&queries==(!large&&!deny&&!rotate)&&rounds==1+(!large&&!rotate));
        if(trial)assert(!result.contains("researchMaterials"));
        if(mode=="paid")assert(result.at("researchMaterials").at(0).at("address")=="https://example.com/a");
        for(const auto& e:m.events)if(e.at("event")!="permission")
            assert(e.dump().find(full)==std::string::npos&&e.dump().find("Approved source")==std::string::npos);
    }
    Mock brave;
    webFixtures(brave);
    auto q=chat();
    q["searchId"]="brave";q["temporary"]=true;
    brave.transport=[&](const Request& r,const Sink& sink) {
        assert(r.url=="https://gateway.example/v1/chat/completions");
        return callTool(sink,"web_search",{{"query",full}});
    };
    brave.call(q,"web_query");
    brave.transport=[](const Request&,const Sink& sink) {
        sink(std::string(R"({"choices":[{"message":{"content":")")+char(0x80)+R"("}}]})");
        return Response{200,0,{},{}};
    };
    brave.call(q,"provider");
    for(const auto& e:brave.events)assert(e.at("event")!="permission");
    std::cout<<"Tavily reviewer opt-in, complete UTF-8 queries and key rotation checked.\n";
}

void separateLookups() {
    Mock m;
    webFixtures(m);
    auto q=chat();
    q["searchId"]="exa";q["readId"]="trial";q["incremental"]=true;q["tools"]=false;
    m.grant=true;
    int prompts=0,turns=0;
    m.pendingApproval=[&](const Json& e) {
        const auto& value=e.at("value");
        assert(value.at("challenge")==std::to_string(++prompts));
        assert(value.at("tool")==(prompts==1?"web_search":"page_read"));
        assert(value.at("web").at("service").at("provider")==(prompts==1?"exa":"tavily"));
        m.grant=false; // Only the first approval has been granted.
    };
    m.transport=[&](const Request& r,const Sink& sink) {
        if(r.url=="https://api.exa.ai/search") {
            assert(prompts==1);
            sink(R"({"results":[{"url":"https://example.com/a","text":"First excerpt"}]})");
            return Response{200,0,{},{}};
        }
        assert(r.url=="https://gateway.example/v1/chat/completions");
        if(++turns==1) {
            sink(R"({"choices":[{"message":{"role":"assistant","content":"","tool_calls":[
                {"id":"first","type":"function","function":{"name":"web_search","arguments":"{\"query\":\"harbor\"}"}},
                {"id":"second","type":"function","function":{"name":"page_read","arguments":"{\"url\":\"https://example.com/a\"}"}}
            ]},"finish_reason":"tool_calls"}]})");
            assert(!prompts);
            return Response{200,0,{},{}};
        }
        assert(turns==2&&prompts==2&&r.body.find("First excerpt")!=std::string::npos&&
            r.body.find("user_declined")!=std::string::npos);
        return plain(sink,"OK");
    };
    assert(m.call(q).at("info").at("calls")==2&&m.requests.size()==3);
}

void webInterruptions() {
    for(const std::string mode:{"deny","cancel","revision","notes","429","redirect","failed","different","duplicate","nul",
                              "reflection","large","407","opted-in","tls","transport-cancel"}) {
        Mock m;
        webFixtures(m);
        const bool retry=mode=="opted-in";
        m.call({{"op","proxy.save"},{"value",{{"id","relay"},{"name","Relay"},
            {"url","https://userX:onlyForMock@proxy.example:443"}}}});
        m.call({{"op","routes"},{"value",{{"id","batch"},{"ids",{"trial"}},{"proxyId","relay"},
            {"fallback",mode!="407"}}}});
        auto q=chat();
        q["readId"]="trial";q["searchId"]="exa";
        if(mode=="notes") {
            const auto notes=Json::array({{{"id","note"},{"text","Only the model receives this note."},{"pinned",true}}});
            auto saved=m.call({{"op","write"},{"record","memory"},{"value",notes},{"withRevision",true}});
            q["memories"]=notes;q["memoryRevision"]=saved.at("revision");
        }
        int prompts=0,contacts=0,turns=0;
        m.grant=mode!="deny";
        m.pendingApproval=[&](const Json& e) {
            ++prompts;
            const auto& route=e.at("value").at("web").at("service");
            assert(route.at("proxyHost")=="proxy.example:443"&&route.at("proxyName")=="Relay");
            assert(route.at("fallback")==(mode!="407"));
            if(mode=="cancel")cancel(e.at("id"));
            if(mode=="revision")m.call({{"op","service.delete"},{"value",{{"id","trial"}}}});
            if(mode=="notes")m.call({{"op","erase"},{"record","memory"}});
        };
        m.transport=[&](const Request& req,const Sink& sink) {
            if(req.url=="https://gateway.example/v1/chat/completions") {
                if(++turns==1)return callTool(sink,"page_read",{{"url","https://example.com/a"}});
                assert(turns==2&&(retry||mode=="deny"));
                assert(req.body.find(retry?"Exact excerpt":"user_declined")!=std::string::npos);
                return plain(sink,"Done");
            }
            assert(req.url=="https://api.tavily.com/extract"&&prompts==1);
            assert(!req.headers.contains("Authorization")&&req.headers.at("X-Tavily-Access-Mode")=="keyless");
            assert(req.body.find("note")==std::string::npos);
            assert((++contacts==1&&!req.proxy.empty())||(retry&&contacts==2&&req.proxy.empty()));
            if(mode=="429")return Response{429,0,{},{}};
            if(mode=="redirect")return Response{302,0,{},{}};
            if(mode=="tls")return Response{0,0,"tls",{}};
            if((mode=="407"||retry)&&contacts==1)return Response{0,407,{},{}};
            if(mode=="transport-cancel")cancel(req.id);
            if(mode=="large")sink(std::string(2*1024*1024+1,'x'));
            else if(mode=="duplicate")sink(R"({"results":[],"results":[{"url":"https://example.com/a","raw_content":"OMIT"}]})");
            else if(mode=="nul")sink(std::string(R"({"results":[{"url":"https://example.com/a","raw_content":"OMIT"}]})")+'\0'+"extra");
            else if(mode=="failed")sink(R"({"results":[{"url":"https://example.com/a","raw_content":"OMIT"}],"failed_results":[{"url":"https://example.com/a"}]})");
            else if(mode=="different")sink(R"({"results":[{"url":"https://example.com/b","raw_content":"OMIT"}]})");
            else sink(R"({"results":[{"url":"https://example.com/a","raw_content":"Exact excerpt"}]})");
            return Response{200,0,{},{}};
        };
        if(mode=="reflection") {
            q["readId"]="exa";
            m.pendingApproval={};
            m.transport=[](const Request& req,const Sink& sink) {
                if(req.url=="https://gateway.example/v1/chat/completions")
                    return callTool(sink,"page_read",{{"url","https://example.com/a"}});
                sink(R"({"results":[{"url":"https://example.com/a","text":"Reflected syntheticSecretExa"}]})");
                return Response{200,0,{},{}};
            };
            m.call(q,"provider");assert(m.requests.size()==2);
            continue;
        }
        const std::map<std::string,std::string> errors{
            {"cancel","cancelled"},{"revision","consent"},{"notes","memory_revoked"},{"429","http"},
            {"redirect","http"},{"duplicate","web_failed"},{"nul","web_failed"},{"failed","web_failed"},{"different","web_failed"},{"large","large"},
            {"407","proxy_auth"},{"tls","tls"},{"transport-cancel","cancelled"}};
        m.call(q,errors.count(mode)?errors.at(mode):"");
        const bool stop=mode=="deny"||mode=="cancel"||mode=="revision"||mode=="notes";
        assert(prompts==1&&contacts==(stop?0:retry?2:1)&&turns==(retry||mode=="deny"?2:1));
        for(const auto& e:m.events)assert(e.dump().find("OMIT")==std::string::npos);
    }
    std::cout<<"Web denial, revocation, cancellation, response limits and scoped 407 handling passed.\n";
}

// Exercise the real SDK planner, final provider request and the protected
// research / tool paths without changing the current conversation model.
void longWindows() {
    Mock m;
    auto service=demoService();
    service["stream"]=false;
    auto save=[&](Json value,const std::string& error="") {
        return m.call({{"op","service.save"},{"value",std::move(value)}},error);
    };
    for(auto invalid:std::vector<Json>{true,1.5,"1000000",nullptr,-1,1023,4000001,4294967296LL}) {
        auto bad=service;bad["contextWindow"]=invalid;save(bad,"invalid");
    }
    for(int value:{0,1024,1000000,1048576,1050000,4000000}) {
        service["contextWindow"]=value;
        assert(save(service).at("services").front().at("contextWindow")==value);
    }
    auto config=Json::parse(m.data.at("services"));
    config["services"][0].erase("contextWindow");
    config["services"][0].erase("routeEligible");
    m.data["services"]=config.dump();
    auto history=chat();
    history["budget"]=1048576;
    history["routeLonger"]=true;
    history["messages"]=Json::array({{{"role","user"},{"content","Opening marker"}},
        {{"role","assistant"},{"content",std::string(25000,'x')}},{{"role","user"},{"content","Explain."}}});
    auto preview=[&](Json q,std::string error="") {
        q["op"]="context.preview";
        q["revision"]=Json::parse(m.data.at("services")).value("revision",0);
        return m.call(std::move(q),error);
    };
    auto approve=[&](Json q,const Json& selected) {
        q["sourceService"]=q.at("serviceId");
        q["serviceId"]=q["approvedService"]=selected.at("id");
        q["approvedRevision"]=Json::parse(m.data.at("services")).value("revision",0);
        q["approvedContext"]=selected;
        return q;
    };
    auto legacy=preview(history);
    assert(!legacy.at("switched")&&legacy.at("window")==0&&legacy.at("input_budget")==1048576);
    m.transport=[](const Request& req,const Sink& sink) {
        assert(!Json::parse(req.body).contains("max_completion_tokens"));
        return plain(sink,"Original provider defaults");
    };
    m.call(approve(history,legacy));
    m.requests.clear();
    service["contextWindow"]=4096;
    save(service);
    auto alternate=service;
    auto add=[&](std::string name,int window) {
        auto s=alternate;s["id"]=name;s["model"]=name;s["contextWindow"]=window;
        s["baseURL"]="https://"+name+".example/v1";s["apiKey"]="";
        return s;
    };
    save(add("unknown",0));
    save(add("short",8192));
    auto remoteDisabled=add("disabled",16384);remoteDisabled["routeEligible"]=false;save(remoteDisabled);
    auto invalid=add("incompatible",32768);invalid["model"]="gpt-5-pro";
    invalid["baseURL"]="https://api.openai.com/v1";invalid["apiKey"]="fixture-incompatible";save(invalid);
    auto noKey=add("missingkey",32768);noKey["baseURL"]="https://api.openai.com/v1";save(noKey);
    auto nearby=add("nearby",32768);nearby["baseURL"]="https://127.0.0.1:50505/v1";
    nearby["apiKey"]="fixture-local-only";save(nearby);
    m.call({{"op","service.save"},{"value",{{"id","lookup"},{"name","Reader"},
        {"provider","exa"},{"baseURL","https://api.exa.ai"},{"contextWindow",3000000}}}});
    m.call({{"op","proxy.save"},{"value",{{"id","relay"},{"name","Relay"},
        {"url","https://userX:onlyForMock@proxy.example:443"}}}});
    auto fit=add("fit",16384);
    fit["proxyId"]="relay";fit["fallback"]=true;
    save(fit);
    auto later=add("later",1000000);later["images"]=true;save(later);
    auto missing=history;missing["serviceId"]="absent";preview(missing,"missing");
    auto tooMuch=history;tooMuch["budget"]=1048577;preview(tooMuch,"invalid");
    auto primary=history;primary["messages"]=chat().at("messages");
    auto small=preview(primary);
    assert(!small.at("switched")&&small.at("input_budget")==3072&&small.at("reserve")==1024);
    auto cap=history;cap["budget"]=2048;
    auto global=preview(cap);
    assert(!global.at("switched")&&global.at("reason")=="budget_limit"&&global.at("needs_compaction"));
    auto off=history;off["routeLonger"]=false;
    auto retained=preview(off);
    assert(retained.at("reason")=="routing_disabled"&&retained.at("needs_compaction"));
    auto none=history;
    none["messages"][1]["content"]=std::string(3010000,'x');
    auto noFit=preview(none);
    assert(!noFit.at("switched")&&noFit.at("reason")=="no_longer_fit");
    auto oversized=off;oversized["messages"].back()["content"]=std::string(20000,'z');
    preview(oversized,"context");
    auto plan=history;plan["research"]=true;
    assert(!preview(plan).at("switched"));
    auto closed=history;closed["serviceId"]="nearby";
    closed["messages"][1]["content"]=std::string(100000,'x');
    assert(!preview(closed).at("switched"));
    auto selected=preview(history);
    assert(selected.at("switched")&&selected.at("id")=="fit"&&selected.at("input_budget")==12288&&
        selected.at("current_input_budget")==3072&&selected.at("proxyHost")=="proxy.example:443"&&
        selected.at("reserve")==4096&&selected.at("estimated")>8000&&!selected.at("needs_compaction"));
    auto approved=approve(history,selected);
    auto wrong=approved;wrong.erase("approvedContext");m.call(wrong,"consent");
    wrong=approved;wrong["approvedContext"]["input_budget"]=1;m.call(wrong,"consent");
    wrong=approved;wrong["serviceId"]="later";wrong["approvedService"]="later";m.call(wrong,"consent");
    wrong=approved;wrong["approvedRevision"]=1;m.call(wrong,"consent");
    wrong=approved;wrong["routeLonger"]=false;m.call(wrong,"consent");
    wrong=approved;wrong["research"]=true;m.call(wrong,"consent");
    wrong=approved;wrong["messages"][1]["content"]="small";m.call(wrong,"consent");
    assert(m.requests.empty());
    int contacts=0;
    m.transport=[&](const Request& req,const Sink& sink) {
        assert(req.modelRequest&&req.url=="https://fit.example/v1/chat/completions"&&!req.localChat);
        const auto body=Json::parse(req.body);
        assert(body.at("max_completion_tokens")==4096&&body.at("model")=="fit"&&
            req.body.find("Opening marker")!=std::string::npos);
        if(++contacts==1) {assert(!req.proxy.empty());return Response{0,407,{},{}};}
        assert(req.proxy.empty());return plain(sink,"OK");
    };
    const auto done=m.call(approved);
    assert(contacts==2&&done.at("info").at("switched")&&done.at("info").at("omitted")==0);
    m.transport=[](const Request& req,const Sink& sink) {
        const auto body=Json::parse(req.body);
        assert(body.at("max_completion_tokens")==1024&&body.at("messages").size()==2&&
            body.at("messages").back().at("role")=="user");
        return plain(sink,"Shortened");
    };
    const auto shortened=m.call(approve(off,retained));
    assert(shortened.at("info").at("omitted")==2&&shortened.at("info").at("estimated")<=3072);
    // Image capabilities are checked before consuming the single-use token.
    service["images"]=true;save(service);
    auto image=history;image["imageToken"]="local-image";
    assert(preview(image).at("id")=="later");
    auto temp=off;temp["temporary"]=true;temp["historyOffset"]=10;
    auto temporary=m.call(approve(temp,preview(temp)));
    assert(temporary.at("info").at("omitted")==12&&!temporary.at("info").contains("memoryCount"));
    auto cfg=Json::parse(m.data.at("services"));
    cfg["proxies"].clear();m.data["services"]=cfg.dump();
    assert(preview(history).at("id")=="later");
    auto preferred=history;preferred["serviceId"]="later";
    preferred["depth"]="max";
    assert(preview(preferred).at("reserve")==16384);
    preferred["depth"]="medium";
    assert(preview(preferred).at("reserve")==8192);
    cfg["services"].back()["enabled"]=false;m.data["services"]=cfg.dump();
    assert(!preview(history).at("switched"));
    auto research=Json{{"op","research"},{"serviceId","model"},{"revision",cfg.at("revision")},
        {"workerMode","standard"},{"budget",1048576},{"query",std::string(18000,'z')}};
    m.call(research,"context");
    std::cout<<"Known and legacy windows, candidate order, opt-in, approval, local boundary, images, proxy, research and compaction passed.\n";
}

void contextFailures() {
    Mock m;
    auto model=demoService();model["stream"]=false;
    m.call({{"op","service.save"},{"value",model}});
    const std::string problem=R"({"error":{"code":"context_length_exceeded","message":"syntheticSecret"}})";
    auto failure=[&](int status,std::string raw,std::string expected) {
        auto before=m.requests.size();
        m.transport=[&](const Request& req,const Sink&) {
            assert(req.modelRequest);
            return Response{status,0,{},{},raw};
        };
        m.call(chat(),expected);
        assert(m.requests.size()==before+1);
    };
    for(int status:{400,422}) {
        failure(status,problem,"provider_context");
        failure(status,R"({"error":{"type":"invalid_request_error","message":"prompt is too long: 31000 tokens > 12345 maximum"}})","provider_context");
        failure(status,R"({"error":{"code":400,"status":"INVALID_ARGUMENT","message":"The input token count (20000) exceeds the maximum number of tokens allowed (4096)."}})","provider_context");
        failure(status,R"({"error":{"type":"refusal","code":"context_length_exceeded"}})","http");
        failure(status,R"({"error":{"message":"context_length_exceeded"}})","http");
        failure(status,R"({"error":{"code":"max_output_tokens"}})","http");
        failure(status,R"({"error":{"code":"rate_limit_exceeded"}})","http");
        failure(status,problem+std::string(8192,' '),"http");
        failure(status,"malformed","http");
    }
    for(int status:{401,403,407,413,429,500})failure(status,problem,"http");
    int rounds=0;
    m.transport=[&](const Request&,const Sink& sink) {
        if(++rounds==1)return callTool(sink,"calculate",{{"a",3},{"b",5},{"operation","multiply"}});
        return Response{400,0,{},{},problem};
    };
    m.call(chat(),"provider_context");
    assert(rounds==2);
    model["stream"]=true;
    m.call({{"op","service.save"},{"value",model}});
    rounds=0;
    m.transport=[&](const Request&,const Sink& sink) {
        ++rounds;
        sink("data: {\"choices\":[{\"delta\":{\"content\":\"partial\"}}]}\n\n");
        sink("data: "+problem+"\n\n");
        return Response{200,0,{},{}};
    };
    m.call(chat(),"truncated");
    assert(rounds==1);
    m.transport=[&](const Request&,const Sink& sink) {
        ++rounds;
        for(char c:"event: error\ndata: "+problem+"\n\n")
            if(!sink(std::string_view(&c,1)))break;
        return Response{200,0,{},{}};
    };
    m.call(chat(),"provider_context");
    assert(rounds==2);
    std::cout<<"Context errors are separated from refusals, generic HTTP and 429, with no replay after tools or output.\n";
}

void outputCaps() {
    for(const std::string type:{"openai","openai-responses","anthropic","google","deepseek"}) {
        Mock m;
        auto service=demoService();
        service["provider"]=type;
        service["contextWindow"]=1000000;
        service["stream"]=false;
        auto revision=m.call({{"op","service.save"},{"value",service}}).at("revision");
        auto q=chat();
        q["tools"]=false;q["budget"]=1048576;
        const int cap=type=="anthropic"?8192:16384;
        auto preview=q;
        preview["op"]="context.preview";preview["revision"]=revision;
        const auto decision=m.call(preview);
        assert(decision.at("reserve")==cap&&decision.at("input_budget")==1000000-cap);
        q["approvedContext"]=decision;
        m.transport=[&](const Request& req,const Sink& sink) {
            auto body=Json::parse(req.body);
            if(type=="google")assert(body.at("generationConfig").at("maxOutputTokens")==cap);
            else assert(body.at(type=="openai"?"max_completion_tokens":type=="openai-responses"?
                "max_output_tokens":"max_tokens")==cap);
            sink(type=="google"?R"({"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"OK"}]}}]})":
                type=="openai-responses"?R"({"status":"completed","output_text":"OK"})":
                type=="anthropic"?R"({"type":"message","content":[{"type":"text","text":"OK"}],"stop_reason":"end_turn"})":
                R"({"choices":[{"message":{"role":"assistant","content":"OK"},"finish_reason":"stop"}]})");
            return Response{200,0,{},{}};
        };
        const auto result=m.call(q);
        assert(result.at("text")=="OK"&&result.at("info").at("reserve")==cap);
        const auto worker=m.call({{"op","effort.preview"},{"serviceId","model"},
            {"revision",revision},{"researchWorker",true},{"depth","high"}}).at("standard");
        assert(worker.at("outputLimit")==cap);
        q.erase("approvedContext");q["research"]=true;q["researchWorker"]=true;
        q["workerMode"]="standard";
        q["approvedWorker"]={{"mode","standard"},{"count",1},{"settings",worker}};
        assert(m.call(q).at("text")=="OK");
        assert(m.requests.size()==2);
    }
    std::cout<<"Ordinary and reviewed worker output caps matched all five wire formats.\n";
}

// Explicit provider terminal signals must end an ordinary chat or a final
// synthesis too. No worker text escapes and no partial pair becomes reusable.
void visibleOutcomes() {
    for(bool research:{false,true}) {
        Mock m;
        auto model=demoService(),q=chat();
        model["contextWindow"]=4096;
        q.update({{"research",research},{"incremental",true},{"budget",1048576}});
        auto scenario=[&](const std::string& provider,bool streaming,const std::string& bytes,
                          const std::string& expected) {
            model["provider"]=provider;model["stream"]=streaming;
            m.call({{"op","service.save"},{"value",model}});
            m.events.clear();m.requests.clear();
            m.transport=[&](const Request&,const Sink& sink) {
                for(char c:bytes)if(!sink(std::string_view(&c,1)))break;
                return Response{200,0,{},{}};
            };
            m.call(q,expected);
            assert(m.requests.size()==1);
            std::string visible;
            for(const auto& event:m.events) {
                assert(event.at("event")!="tool"&&event.at("event")!="permission"&&event.at("event")!="reset");
                if(event.at("event")=="delta")visible+=event.at("value").get<std::string>();
            }
            assert(visible=="visible part");
        };
        scenario("openai",false,R"({"choices":[{"message":{"content":"visible part"},"finish_reason":"length"}]})","output_limit");
        scenario("openai",true,"data: {\"choices\":[{\"delta\":{\"content\":\"visible part\"},\"finish_reason\":\"length\"}]}\n\ndata: [DONE]\n\n","output_limit");
        scenario("openai",false,R"({"choices":[{"message":{"refusal":"visible part"},"finish_reason":"content_filter"}]})","model_refused");
        scenario("anthropic",false,R"({"type":"message","content":[{"type":"text","text":"visible part"}],"stop_reason":"max_tokens"})","output_limit");
        scenario("google",false,R"({"candidates":[{"finishReason":"MAX_TOKENS","content":{"parts":[{"text":"visible part"}]}}]})","output_limit");
        scenario("openai-responses",false,R"({"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output_text":"visible part"})","output_limit");
        scenario("openai-responses",false,R"({"status":"incomplete","output_text":"visible part"})","truncated");
        // A completed local tool block can precede an incomplete terminal
        // response. Do not dispatch it, even with early execution enabled.
        scenario("openai-responses",true,
            R"(data: {"type":"response.output_text.delta","delta":"visible part"}

data: {"type":"response.output_item.done","output_index":1,"item":{"type":"function_call","call_id":"c","name":"calculate","arguments":"{\"a\":2,\"b\":3,\"operation\":\"multiply\"}"}}

data: {"type":"response.incomplete","response":{"status":"incomplete"}}

)","truncated");
    }
    std::cout<<"Visible chat and synthesis JSON/SSE truncation, refusal and incomplete tool blocks passed.\n";
}

void continuationLimits() {
    for(bool known:{false,true})for(const std::string test:{"tiny","large","calls"}) {
        Mock m;
        webFixtures(m);
        if(known) {
            auto model=demoService();model["stream"]=false;model["contextWindow"]=4096;
            m.call({{"op","service.save"},{"value",model}});
        }
        auto q=chat();
        q.update({{"tools",false},{"readId","trial"},{"budget",1024},{"incremental",true}});
        auto preview=q;
        preview["op"]="context.preview";
        preview["revision"]=Json::parse(m.data.at("services")).at("revision");
        auto decision=m.call(preview);
        assert(decision.at("input_budget")==1024&&decision.at("estimated")<1024);
        q["approvedContext"]=decision;
        m.grant=true;
        int prompts=0,turns=0,reads=0;
        m.pendingApproval=[&](const Json&){++prompts;};
        m.transport=[&](const Request& req,const Sink& sink) {
            if(req.url=="https://api.tavily.com/extract") {
                ++reads;
                const size_t n=test=="large"?12000:18;
                auto hit=Json{{"url","https://example.com/a"},{"raw_content",std::string(n,'e')}};
                sink(Json{{"results",Json::array({hit})},{"failed_results",Json::array()}}.dump());
                return Response{200,0,{},{}};
            }
            assert(req.modelRequest);
            if(++turns>1)return plain(sink,"Short continuation");
            Json calls=Json::array();
            for(int i=0;i<(test=="tiny"?1:2);++i)calls.push_back({{"id","call"+std::to_string(i)},
                {"type","function"},{"function",{{"name","page_read"},{"arguments",R"({"url":"https://example.com/a"})"}}}});
            Json assistant{{"role","assistant"},{"content",test=="calls"?std::string(3600,'p'):""},{"tool_calls",calls}};
            sink(Json{{"choices",Json::array({{{"message",assistant},{"finish_reason","tool_calls"}}})}}.dump());
            return Response{200,0,{},{}};
        };
        auto result=m.call(q,test=="tiny"?"":"context");
        assert(turns==(test=="tiny"?2:1)&&reads==(test=="calls"?0:1)&&prompts==reads);
        if(test=="tiny")assert(result.at("text")=="Short continuation"&&result.at("info").at("estimated")==decision.at("estimated"));
        else if(test=="calls")for(const auto& e:m.events)assert(e.at("event")!="tool");
    }
    std::cout<<"Known and unknown 1,024-token caps blocked oversized calls before approval and 12,000-byte page continuations before a second send.\n";
}

void researchWindows() {
    Mock m;
    webFixtures(m);
    auto model=demoService();model["stream"]=false;model["contextWindow"]=4096;
    auto save=[&](Json s){return m.call({{"op","service.save"},{"value",s}}).at("revision");};
    save(model);
    auto incompatible=model;
    incompatible.update({{"id","incompatible"},{"model","gpt-6-astra"},{"baseURL","https://api.openai.com/v1"},
        {"contextWindow",1000000}});
    save(incompatible);
    auto compatible=model;
    compatible.update({{"id","compatible"},{"model","other"},{"contextWindow",1050000}});
    auto revision=save(compatible);
    auto preview=chat();
    preview.update({{"op","context.preview"},{"revision",revision},{"routeLonger",true},{"tools",false},{"budget",1048576}});
    preview["messages"]=Json::array({{{"role","user"},{"content","Opening"}},
        {{"role","assistant"},{"content",std::string(24000,'a')}},{{"role","user"},{"content","List results"}}});
    assert(m.call(preview).at("id")=="incompatible"); // Accepts text.
    preview["searchId"]="exa";
    assert(m.call(preview).at("id")=="compatible");   // Needs a tool schema.
    preview["searchId"]="";preview["research"]=true;
    const auto fixed=m.call(preview);
    assert(!fixed.at("switched")&&fixed.at("needs_compaction")&&fixed.at("input_budget")==3072);
    auto worker=m.call({{"op","effort.preview"},{"revision",revision},{"serviceId","model"},
        {"depth","high"},{"researchWorker",true}}).at("standard");
    assert(worker.at("outputLimit")==1024);
    auto planned=m.call({{"op","research"},{"revision",revision},{"serviceId","model"},{"query","List results"},
        {"depth","high"},{"topics",Json::array({"Check"})},{"budget",1048576}});
    auto job=planned.at("jobs").front();
    auto review=chat();
    review.update({{"research",true},{"researchWorker",true},{"workerMode","standard"},{"tools",false},{"budget",1048576},
        {"approvedWorker",{{"mode","standard"},{"settings",worker},{"count",1}}},
        {"messages",job.at("messages")},{"instructions",job.at("system")}});
    m.transport=[](const Request& req,const Sink& sink) {
        auto body=Json::parse(req.body);
        assert(body.at("model")=="chat-demo"&&body.at("max_completion_tokens")==1024&&!body.contains("tools"));
        return plain(sink,"Review result");
    };
    assert(m.call(review).at("info").at("inputBudget")==3072);
    auto synthesis=[&](size_t size) {
        Json reports=Json::array();
        for(int i=0;i<3;++i)reports.push_back({{"id","w"+std::to_string(i)},{"text",std::string(size,'e')}});
        auto merged=m.call({{"op","merge"},{"query","List results"},{"reports",reports}});
        auto send=chat();
        send.update({{"research",true},{"tools",false},{"budget",1048576},{"messages",preview.at("messages")},
            {"instructions",merged.at("system")},{"retrievalQuery","List results"}});
        send["messages"].back()=merged.at("messages").front();
        return send;
    };
    auto shortResult=m.call(synthesis(20));
    assert(shortResult.at("info").at("omitted")==2&&shortResult.at("info").at("estimated")<=3072);
    m.call(synthesis(4096),"context");
    assert(m.requests.size()==2);
    std::cout<<"Tool-sensitive candidate eligibility, reviewed worker and synthesis window limits passed.\n";
}

void recordBoundaries() {
    Mock host;
    constexpr size_t record=10*1024*1024,command=12*1024*1024;
    Json read{{"op","read"},{"id","frame"},{"record","thread-large"}};
    auto raw=read.dump();
    raw.resize(command,' ');
    assert(Json::parse(run(host,raw)).at("ok")==true);
    raw.push_back(' ');
    assert(Json::parse(run(host,raw)).at("error")=="large");
    raw.clear();
    auto write=read;
    write["op"]="write";
    write["value"]=std::string(record-5,'x')+"界"; // Three bytes plus the JSON quotes.
    host.call(write);
    assert(host.data.at("data-thread-large").size()==record);
    write["value"].get_ref<std::string&>()+="!";
    host.call(write,"large");
    assert(host.data.at("data-thread-large").size()==record&&host.requests.empty());
    std::cout<<"10 MiB record and 12 MiB bridge boundaries passed.\n";
}

// The host supplies a harmless test marker in place of actual content.
void contentChecks() {
    Mock m;
    auto service=demoService(),q=chat();
    auto revision=m.call({{"op","service.save"},{"value",service}}).at("revision");
    m.restricted=[](std::string_view s) {
        assert(s.size()<=65536&&s.find("syntheticSecret")==s.npos);
        (void)Json(std::string(s)).dump(); // Every scan starts and ends in valid UTF-8.
        return s.find("TEST-MARKER")!=s.npos;
    };
    q["messages"][0]["content"]=std::string(65531,'x')+"TEST-MARKER";
    m.call(q,"restricted_request");
    q["op"]="context.preview";q["revision"]=revision;
    m.call(q,"restricted_request");
    q=chat();q["instructions"]="TEST-MARKER";
    m.call(q,"restricted_request");
    q=chat();q["messages"][0]["content"]=std::string(65535,'x')+"界TEST-MARKER";
    m.call(q,"restricted_request");
    m.call({{"op","research"},{"query","Review"},{"topics",Json::array({"TEST-MARKER"})}},"restricted_request");
    assert(m.requests.empty());
    m.transport=[](const Request&,const Sink& sink) {
        // The first chunk is a valid preview. Never emit the second part.
        sink("data: {\"choices\":[{\"delta\":{\"content\":\"TEST-\"}}]}\n\n");
        sink("data: {\"choices\":[{\"delta\":{\"content\":\"MARKER"+std::string(8193,'x')+"\"}}]}\n\n");
        return Response{200,0,{},{}};
    };
    m.call(chat(),"restricted_reply");
    std::string visible;
    for(const auto& event:m.events)if(event.at("event")=="delta")visible+=event.at("value").get<std::string>();
    assert(visible=="TEST-"&&m.requests.size()==1);
    service["stream"]=false;
    m.call({{"op","service.save"},{"value",service}});
    m.events.clear();
    m.transport=[](const Request&,const Sink& sink) {return plain(sink,"TEST-MARKER");};
    m.call(chat(),"restricted_reply");
    q=chat();q.update({{"research",true},{"researchWorker",true},{"tools",false}});
    m.call(q,"restricted_reply");
    m.transport=[](const Request&,const Sink& sink){
        return callTool(sink,"calculate",{{"operation","TEST-MARKER"},{"a",1},{"b",2}});
    };
    m.call(chat(),"restricted_reply");
    m.transport=[](const Request&,const Sink& sink) {
        sink(R"({"choices":[{"message":{"content":"synthetic"},"finish_reason":"content_filter"}]})");
        return Response{200,0,{},{}};
    };
    m.call(chat(),"model_refused");
    assert(m.requests.size()==5);
    for(const auto& event:m.events)assert(event.at("event")!="delta"&&event.at("event")!="permission"&&
        event.at("event")!="tool"&&event.dump().find("TEST-MARKER")==std::string::npos);
    m.transport=[](const Request&,const Sink& sink) {return plain(sink,"42");};
    assert(m.call(chat()).at("text")=="42");
    const auto body=m.requests.back().body;
    m.restricted=nullptr;
    assert(m.call(chat()).at("text")=="42"&&body==m.requests.back().body);
    std::cout<<"On-device preflight, streaming, research and tool checks passed with identical permitted requests.\n";
}

int main() {
    contentChecks();
    visibleOutcomes();
    continuationLimits();
    researchWindows();
    recordBoundaries();
    outputCaps();
    longWindows();
    contextFailures();
    sourceIsolation();
    webRoutes();
    workerModes();
    workerOutcomes();
    researchMergeChecks();
    researchPlanChecks();
    effortContext();
    webExcerptChecks();
    researchContext();
    memoryContext();
    privateRegistries();
    webBoundaries();
    separateLookups();
    researchWebChoices();
    webInterruptions();
    media();
    policies();
    localLoop();
    externalLoop(false);
    externalLoop(true);
    std::cout << "Cross-platform engine checks passed.\n";
}
