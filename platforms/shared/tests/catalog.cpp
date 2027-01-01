// SPDX-License-Identifier: MIT
// Local-only transport for catalog.cjs. All records and fixtures are in memory.
// No model or registry credential is needed to exercise any provider shape.
#include "../native/engine.h"
#include "../native/catalog.h"
#include "../native/public-page.h"
#include <cassert>
#include <iostream>
#include <map>
#include <stdexcept>

using namespace vey::client;

namespace {
Json sample() {
    return {{"id","a.b-0"},{"name","Offline example"},{"version","0.0.0"},
        {"kind","model-provider"},{"adapter","openai"},
        {"description",{{"en","Example"},{"zh","示例"},{"ja","例"}}}};
}
void contract() {
    auto profile=[](const Json& row){return Json{{"schema",1},{"plugins",Json::array({row})}}.dump();};
    auto accept=[](const std::string& raw){return vey::catalog::parse(raw).is_array();};
    auto item=sample();
    const auto valid=profile(item);
    assert(accept(valid));
    assert(accept(vey::catalog::offline));
    const auto index=vey::catalog::parse(vey::catalog::offline);
    assert(index.size()>=2&&index.at(0).at("id")=="local-text"&&index.at(1).at("id")=="sub2api");
    assert(accept(valid+std::string(512*1024-valid.size(),' ')));
    assert(!accept(valid+std::string(512*1024-valid.size()+1,' ')));
    assert(!accept("\xef\xbb\xbf"+valid)&&!accept(valid+std::string("\0",1)));
    auto invalid=valid;invalid[invalid.find("Offline")]=static_cast<char>(0xff);
    assert(!accept(invalid));
    for(auto prefix:{"\"schema\":1,","\"\\u0073chema\":1,","\"url\":\"ignored\","})
        assert(!accept("{"+std::string(prefix)+valid.substr(1)));
    assert(!accept("{\"schema\":1,\"plugins\":[]}"));
    for(const auto& n:std::vector<Json>{true,1.0,2,-1,"1",nullptr}) {
        auto typed=Json::parse(valid);
        typed["schema"]=n;
        assert(!accept(typed.dump()));
    }
    for(const auto* key:{"id","name","version","description","kind","adapter"}) {
        auto row=item;
        row.erase(key);
        assert(!accept(profile(row)));
        row[key]=42;
        assert(!accept(profile(row)));
        auto text=valid,needle="\""+std::string(key)+"\":";
        text.insert(text.find(needle),needle+"null,");
        assert(!accept(text));
    }
    for(const auto* key:{"url","origin","headers","token","apiKey","prompt","tools","command","sourceId"}) {
        auto row=item;
        row[key]="forbidden";
        assert(!accept(profile(row)));
    }
    for(const auto* code:{"en","zh","ja"}) {
        auto row=item;
        row["description"].erase(code);assert(!accept(profile(row)));
        auto text=valid,needle="\""+std::string(code)+"\":";
        text.insert(text.find(needle),needle+"\"duplicate\",");assert(!accept(text));
    }
    item["description"]["fr"]="other";assert(!accept(profile(item)));
    item=sample();
    for(const auto k:{"","A","-id",".id","a..b","a--b","bad/id","plugin.exe ","a-","a.","ab_c","中文"}) {
        item["id"]=k;assert(!accept(profile(item)));
    }
    item["id"]=std::string(64,'a');assert(accept(profile(item)));
    item["id"]=std::string(65,'a');assert(!accept(profile(item)));
    item=sample();
    for(auto v:{"1","1.0","01.2.3","1.2.03","1.02.3","1.2.3-beta","1.2.3+build","1.2.3.4",
                "+1.0.0","1.2.3 ","1000000000.0.0","1e2.3.4","-1.0.0","1..1"}) {
        item["version"]=v;assert(!accept(profile(item)));
    }
    item["version"]="999999999.999999999.999999999";assert(accept(profile(item)));
    item=sample();
    for(const auto& unsafe:std::vector<std::string>{""," space","space ","\u3000name","name\u00a0",
          "a\nb","a\tb","a\u200db","a\u202eb","a\ufeffb","a\ue000b","a\u0378b",std::string("a\0b",3)}) {
        item["name"]=unsafe;assert(!accept(profile(item)));
    }
    auto repeat=[](int n){std::string s;while(n--)s+="🫐";return s;};
    item["name"]=repeat(81);assert(!accept(profile(item)));
    item["name"]=repeat(80);assert(accept(profile(item)));
    item["description"]["zh"]=repeat(240);assert(accept(profile(item)));
    item["description"]["zh"]=repeat(241);assert(!accept(profile(item)));
    item=sample();
    item["kind"]="executable";assert(!accept(profile(item)));
    item=sample();
    item["adapter"]="unlisted";assert(!accept(profile(item)));
    auto all=Json::array();
    for(auto type:{"openai","openai-responses","anthropic","google","deepseek","sub2api"}) {
        item["adapter"]=type;item["id"]=type;all.push_back(item);
    }
    auto rows=[&](){return Json{{"schema",1},{"plugins",all}}.dump();};
    assert(accept(rows()));
    all.push_back(item);assert(!accept(rows()));all.erase(all.end()-1);
    item["command"]="none";item["id"]="invalid";all.push_back(item);assert(!accept(rows()));
    all=Json::array();
    for(int i=0;i<128;i++) {item=sample();item["id"]="id-"+std::to_string(i);all.push_back(item);}
    assert(accept(rows()));
    item["id"]="item";all.push_back(item);assert(!accept(rows()));
}
struct Fixture final:Host {
    std::map<std::string,Bytes> storage;
    Json feeds=Json::object(),trace=Json::array();
    bool failNext=false,windows=false,declineWeb=false;
    unsigned declinedWeb=0;
    bool localHTTP() const override {return windows;}
    bool offlineCalculator() const override {return !windows;}
    Bytes read(const std::string& name) override {
        auto ref=storage.find(name);
        return ref==storage.end()?"":ref->second;
    }
    void write(const std::string& name,const Bytes& value) override {
        if(failNext){failNext=false;throw std::runtime_error("intentional");}
        storage[name]=value;
    }
    void erase(const std::string& name) override {storage.erase(name);}
    void emit(const Json& event) override {
        if(event.at("event")!="permission")return;
        const auto& request=event.at("value");
        assert(declineWeb&&request.contains("web")&&
               (request.at("tool")=="web_search"||request.at("tool")=="page_read"));
        ++declinedWeb;
        assert(answer(event.at("id"),request.at("challenge"),false));
    }
    Response request(const Request& request,const Sink& sink,const std::atomic_bool& cancelled) override {
        assert(!cancelled);
        const auto& url=request.url;
        if(request.publicPage) {
            assert(page::permitted(request)&&url=="https://example.com/public/report"&&feeds.contains(url));
        } else if(request.localChat) {
            assert(request.headers.contains("Authorization")&&request.proxy.empty()&&request.method=="POST");
            assert(url==(windows?"http://127.0.0.1:19648/v1/chat/completions":
                    "https://127.0.0.1:19648/v1/chat/completions"));
            assert(request.body.find("web_search")==std::string::npos);
        } else if(url=="https://api.deepseek.com/v1/chat/completions"||
                  url=="https://api.deepseek.com/v1/tools/search"||url=="https://api.deepseek.com/v1/tools/fetch") {
            assert(request.headers.at("Authorization")=="Bearer deepseek-fixture-only");
            assert(request.method=="POST"&&request.proxy.empty());
            assert(request.body.find("deepseek-fixture-only")==std::string::npos);
        } else assert(!request.headers.contains("Authorization")&&!request.headers.contains("x-api-key")&&
               !request.headers.contains("x-goog-api-key"));
        trace.push_back({{"method",request.method},{"url",url},{"local",request.localChat}});
        if(request.modelRequest&&request.timeoutMillis>0) {
            auto& row=trace.back();
            row["timeoutMillis"]=request.timeoutMillis;
            row["toolNames"]=Json::array();
            const auto body=Json::parse(request.body);
            for(const auto& item:body.value("tools",Json::array()))
                row["toolNames"].push_back(item.at("function").at("name"));
        }
        if(request.modelRequest&&url=="https://api.deepseek.com/v1/chat/completions") {
            const auto body=Json::parse(request.body);
            for(const auto& item:body.value("tools",Json::array()))
                if(item.at("function").at("name")=="page_read")
                    trace.back()["readerSchema"]=item.at("function").at("parameters");
        }
        if(feeds.contains(url)) {
            auto& feed=feeds.at(url);
            // An ordered synthetic exchange can require several tool rounds.
            assert(!feed.is_array()||!feed.empty());
            auto item=feed.is_array()?feed.front():feed;
            if(feed.is_array())feed.erase(0);
            if(item.contains("error")) {
                const auto error=item.at("error").get<std::string>();
                assert(url=="https://api.deepseek.com/v1/tools/fetch"&&(error=="timeout"||error=="dns"));
                return {0,0,error,{}};
            }
            auto status=item.value("status",200);
            if(status==200)sink(item.at("raw").get<std::string>());
            Response response{status,0,{},{}};
            if(request.publicPage)response.pageMime="text/html";
            return response;
        }
        if(request.method=="GET") {
            if(url=="https://raw.githubusercontent.com/wxen/vey-plugins/main/index.json"||
               url=="https://gitee.com/wxever/vey-plugins/raw/main/index.json") {
                assert(request.headers.empty());sink(vey::catalog::offline);
            } else if(url.find("/models")!=std::string::npos)sink(R"({"data":[{"id":"synthetic-demo"}]})");
            else if(url.find("/usage")!=std::string::npos)sink(R"({"remaining":7})");
            else return {404,0,{},{}};
        } else if(url.find("/responses")!=std::string::npos)sink(R"({"status":"completed","output_text":"OK"})");
        else if(url.find("/messages")!=std::string::npos)
            sink(R"({"type":"message","content":[{"type":"text","text":"OK"}],"stop_reason":"end_turn"})");
        else if(url.find(":generateContent")!=std::string::npos)
            sink(R"({"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"OK"}]}}]})");
        else if(url.find("/chat/completions")!=std::string::npos)
            sink(R"({"choices":[{"message":{"role":"assistant","content":"OK"},"finish_reason":"stop"}]})");
        else return {404,0,{},{}};
        return {200,0,{},{}};
    }
    Json operation(const Json& input) {
        const auto op=input.at("op").get<std::string>();
        if(op=="fixture.seed") {
            storage.clear();trace=Json::array();feeds=Json::object();declineWeb=false;declinedWeb=0;
            for(const auto& record:input.at("records").items())storage[record.key()]=record.value().dump();
        } else if(op=="fixture.platform")windows=input.at("platform")=="windows";
        else if(op=="fixture.feed")feeds=input.at("feeds");
        else if(op=="fixture.fail")failNext=true;
        else if(op=="fixture.declineWeb")declineWeb=true;
        else if(op=="fixture.declinedWeb")return {{"ok",true},{"value",declinedWeb}};
        else if(op=="fixture.trace")return {{"ok",true},{"value",trace}};
        else if(op=="fixture.parse")return {{"ok",true},{"value",vey::catalog::parse(input.at("raw").get<std::string>())}};
        else return Json::parse(run(*this,input.dump()));
        return {{"ok",true},{"value",true}};
    }
};
}
int main() {
    contract();
    Fixture host;
    std::string line;
    while(std::getline(std::cin,line))
        std::cout<<host.operation(Json::parse(line)).dump()<<std::endl;
}
