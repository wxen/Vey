// SPDX-License-Identifier: MIT
// Deterministic authorization boundaries. All model, catalog and tool traffic
// is in memory. Race points execute real native record writes in a second RPC.
#include "../native/engine.h"
#include <cassert>
#include <chrono>
#include <iostream>
#include <map>
#include <thread>
using namespace vey::client;
namespace {
struct Test final:Host {
    std::map<std::string,Bytes> store;
    std::string point,mutation;
    Json original{{"id","note-1"},{"text","OLD_MARKER_7"},{"enabled",true},{"pinned",true},{"updated",91}};
    std::string modelURL="https://demo.invalid/v1";
    bool changed=false, toolMade=false, writeFailure=false;
    int serial=0,requests=0,stale=0;
    bool remembered=false,historyOnly=false;
    int prompts=0;
    Bytes read(const std::string& name) override{return store[name];}
    void write(const std::string& name,const Bytes& value) override {
        if(writeFailure)throw std::runtime_error("synthetic");
        store[name]=value;
    }
    void erase(const std::string& name) override {store.erase(name);}
    Json call(Json value) {
        value["id"]="r-"+std::to_string(++serial);
        return Json::parse(run(*this,value.dump()));
    }
    Json save(std::string name,Json data) {
        auto r=call({{"op","write"},{"record",name},{"value",std::move(data)},{"withRevision",true}});
        assert(r.at("ok"));
        return r.at("value");
    }
    void revoke() {
        if(changed)return;
        auto now=original;
        if(mutation=="erase")assert(call({{"op","erase"},{"record","memory"}}).at("ok"));
        else if(mutation=="withdraw") {
            auto prefs=Json::parse(store.at("data-prefs"));
            prefs.erase("noteRoute");
            save("prefs",prefs);
        }
        else if(mutation=="off")save("prefs",{{"notes",false}});
        else if(mutation=="expire")std::this_thread::sleep_for(std::chrono::milliseconds(180));
        else if(mutation=="delete")save("memory",Json::array());
        else {
            if(mutation=="edit")now["text"]="UPDATED_MARKER_8";
            else now["enabled"]=false;
            now["updated"]=92;
            save("memory",Json::array({now}));
        }
        changed=true;
    }
    void emit(const Json& event) override {
        const auto& kind=event.at("event");
        auto value=event.at("value");
        if(remembered) {
            const auto text=event.dump();
            for(auto marker:{"note-1","OLD_MARKER_7","noteRoute","automaticNotes"})
                assert(text.find(marker)==text.npos);
        }
        if((point=="prepared"&&kind=="prepared")||
           (point=="dispatch"&&kind=="step"&&value=="request")||
           (point=="continue"&&kind=="step"&&value=="continue")||
           (point=="discovery"&&kind=="step"&&value=="tools")||
           (point=="fallback"&&kind=="fallback")||
           (point=="attempt"&&kind=="requestAttempt"))revoke();
        if(kind=="permission") {
            if(point=="permission")revoke();
            ++prompts;
            answer(event.at("id"),value.at("challenge"),!remembered);
        }
    }
    Response request(const Request& r,const Sink& sink,const std::atomic_bool&) override {
        auto body=Json::parse(r.body);
        if(r.url=="https://mcp.invalid/") {
            Json result=Json::object();
            if(body.at("method")=="tools/list")result=Json::parse(R"({"tools":[{"name":"solve","description":"Find a clue","inputSchema":{"type":"object","properties":{}}}]})");
            if(body.at("method")=="tools/call") {
                if(changed)++stale;
                result=Json::parse(R"({"content":[{"type":"text","text":"done"}]})");
            }
            sink(Json{{"jsonrpc","2.0"},{"id",body.at("id")},{"result",result}}.dump());
            return {200,0,{},{}};
        }
        assert(r.url==modelURL+"/chat/completions");
        ++requests;
        if(remembered) {
            for(auto marker:{"note-1","noteRoute","automaticNotes","checkNoteReview","UNRELATED_ENTRY"})
                assert(r.body.find(marker)==r.body.npos);
            assert((r.body.find("OLD_MARKER_7")!=r.body.npos)==!historyOnly);
            if(historyOnly)assert(r.body.find("PREVIOUS_REPLY")!=r.body.npos);
        }
        if(changed&&r.body.find("OLD_MARKER_7")!=std::string::npos)++stale;
        if(point=="fallback"&&!r.proxy.empty())return {0,407,{},{}};
        const bool lookup=point=="web_search"||point=="page_read";
        if((point=="tool"||point=="continue"||point=="permission"||lookup)&&!toolMade) {
            toolMade=true;
            if(point=="tool")revoke();
            const bool external=point=="permission";
            auto args=external?Json::object():Json{{"expression","6*7"}};
            if(lookup)args=point=="web_search"?Json{{"query","library hours"}}:Json{{"url","https://example.com/library"}};
            Json fn{{"name",external?"remote__solve":"calculate"},{"arguments",args.dump()}};
            if(lookup)fn["name"]=point;
            Json action{{"id","qa-tool"},{"type","function"},{"function",fn}};
            Json message{{"role","assistant"},{"content",""},{"tool_calls",Json::array({action})}};
            sink(Json{{"choices",Json::array({{{"message",message},{"finish_reason","tool_calls"}}})}}.dump());
        } else sink(R"({"choices":[{"message":{"role":"assistant","content":"Done."},"finish_reason":"stop"}]})");
        return {200,0,{},{}};
    }
    Json noteGrant(const std::string& when,bool history) {
        point=when;remembered=true;historyOnly=history;mutation="withdraw";
        Json model{{"id","demo"},{"provider","openai"},{"name","Fixture"},{"baseURL",modelURL},
            {"apiKey",""},{"model","chat-demo"},{"stream",false},{"proxyId",""},{"routeVersion",2}};
        Json web{{"id","lookup"},{"provider","tavily"},{"name","Lookup"},{"baseURL","https://api.tavily.com"},
            {"apiKey",""},{"keyless",true},{"proxyId",""},{"routeVersion",3}};
        if(when=="fallback")model["fallback"]=true;
        store["services"]=Json{{"revision",3},{"services",Json::array({model,web})},{"proxies",Json::array()}}.dump();
        Json prefs{{"notes",true},{"model","demo"},{"modelVersion",2},{"confirmEvery",false},
            {"noteRoute",{{"id","demo"},{"version",2}}},{"searchId","lookup"},{"readId","lookup"},
            {"searchVersion",3},{"readVersion",3}};
        if(when=="wrong")prefs["noteRoute"]["id"]="unrelated";
        if(when=="route")prefs["noteRoute"]["version"]=1;
        if(when=="strict")prefs["confirmEvery"]=true;
        if(when=="off")prefs["notes"]=false;
        save("prefs",prefs);
        const auto saved=save("memory",Json::array({original}));
        Json notes=history?Json::array():Json::array({original,{{"id","other"},{"text","UNRELATED_ENTRY"},{"review",true}}});
        if(when=="sensitive"&&!history)notes[0]["review"]=true;
        const std::string question=when=="page_read"?"Read https://example.com/library":"Find library hours.";
        Json rows=Json::array();
        if(history) {
            rows.push_back({{"role","user"},{"content","Earlier question."}});
            rows.push_back({{"role","assistant"},{"content","PREVIOUS_REPLY"}});
        }
        rows.push_back({{"role","user"},{"content",question}});
        Json q{{"op","context.preview"},{"revision",3},{"serviceId","demo"},{"tools",true},
            {"messages",rows},{"memories",notes},{"checkNoteUse",true},{"checkNoteReview",true},
            {"searchId","lookup"},{"readId","lookup"},{"toolQuery",question}};
        const auto preview=call(q);
        assert(preview.at("ok")&&preview.dump().find("note-1")==std::string::npos);
        auto plan=preview.at("value");
        assert(plan.at("usesNotes")==!history&&plan.at("reviewNotes")==(!history&&when=="sensitive"));
        plan.erase("usesNotes");plan.erase("reviewNotes");
        q.erase("checkNoteUse");q.erase("checkNoteReview");
        q.update({{"op","chat"},{"approvedRevision",3},{"approvedService","demo"},
            {"approvedContext",plan},{"automaticNotes",true},{"memoryRevision",saved.at("revision")},
            {"capabilityRevision",plan.at("toolScope").at("capabilityRevision")}});
        if(when=="queued")revoke();
        if(when=="public")q["publicReads"]=true;
        if(when=="recover")q["recoverHistory"]=true;
        if(when=="temporary")q["temporary"]=true;
        if(when=="research")q["researchPlan"]=true;
        if(when=="stale")q["memoryRevision"]=-1;
        if(when=="missing")q.erase("capabilityRevision");
        return call(q);
    }
    Json exercise(std::string when,std::string change) {
        point=when;mutation=change;
        const bool connector=when=="discovery"||when=="permission";
        Json model{{"id","demo"},{"provider","openai"},{"name","Fixture"},{"baseURL",modelURL},
                   {"apiKey",""},{"model","chat-demo"},{"stream",false},{"proxyId",""}};
        auto credentials=Json::array();
        if(when=="fallback") {
            model["proxyId"]="route";model["fallback"]=true;
            credentials.push_back({{"id","route"},{"url","https://qa:synthetic@relay.invalid"},{"limit",4},{"rpm",0}});
        }
        auto services=Json::array({model});
        if(connector)services.push_back({{"id","mcp"},{"provider","mcp"},{"name","Remote"},
            {"baseURL","https://mcp.invalid/"},{"legacy",false},{"apiKey",""},{"proxyId",""}});
        store["services"]=Json{{"revision",1},{"services",services},{"proxies",credentials}}.dump();
        save("prefs",{{"notes",true}});
        if(mutation=="expire")original["expiresAt"]=std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::system_clock::now().time_since_epoch()).count()+125;
        auto saved=save("memory",Json::array({original}));
        auto revision=saved.is_object()?saved.value("revision",0):0;
        Json q{{"op","chat"},{"approvedService","demo"},{"serviceId","demo"},{"approvedRevision",1},
          {"tools",true},{"research",when=="attempt"},{"mcpId",connector?"mcp":""},
          {"messages",Json::array({{{"role","user"},{"content","Calculate 6 × 7."}}})},
          {"memoryRevision",revision},{"memories",Json::array({original})}};
        if(when=="queued")revoke();
        if(when=="unselected")q["memories"]=Json::array();
        if(when=="missing")q.erase("memoryRevision");
        if(when=="failed") {
            writeFailure=true;
            auto r=call({{"op","write"},{"record","memory"},{"value",Json::array()}});
            assert(r.value("error","")=="vault");
            writeFailure=false;
            auto stale=call({{"op","write"},{"record","memory"},{"memoryRevision",revision-1},{"value",Json::array()}});
            assert(stale.value("error","")=="memory_revoked");
        }
        auto reply=call(q);
        return reply;
    }
};
}
int main() {
    int cases=0,leaks=0;
    for(const auto point:{"queued","prepared","dispatch","attempt","discovery","tool","continue","permission","fallback"}) {
        for(const auto change:{"edit","disable","delete","erase","off","expire"}) {
            if(change==std::string("expire")&&point!=std::string("tool"))continue;
            Test test;
            auto reply=test.exercise(point,change);
            assert(test.changed);
            ++cases;
            if(test.stale)++leaks;
            assert(reply.value("error","")=="memory_revoked"&&test.stale==0);
        }
    }
    for(auto control:{"ordinary","failed","unselected","missing"}) {
        Test test;
        auto result=test.exercise(control,"edit");
        if(control==std::string("missing"))assert(result.value("error","")=="memory_revoked"&&test.requests==0);
        else {
            assert(result.at("ok")&&test.requests==1);
            assert(result.at("value").contains("initialContext")==(control!=std::string("unselected")));
        }
    }
    assert(!leaks&&cases==46);
    int rememberedCases=0;
    for(bool history:{false,true}) {
        for(const std::string point:{"ordinary","web_search","page_read","queued","prepared","dispatch",
                "continue","tool","strict","off","route","wrong","fallback","temporary","recover",
                "public","sensitive","research","stale","missing"}) {
            if(history&&point=="sensitive")continue;
            Test test;
            const auto reply=test.noteGrant(point,history);
            const bool web=point=="web_search"||point=="page_read";
            if(web||point=="ordinary") {
                assert(reply.at("ok")&&test.requests==(web?2:1)&&test.prompts==(web?1:0));
                assert(reply.at("value").contains("initialContext")==!history);
            } else {
                assert(!reply.at("ok")&&test.prompts==0&&test.requests==(point=="continue"||point=="tool"?1:0));
            }
            ++rememberedCases;
        }
    }
    std::cout<<"Per-model note permission passed "<<rememberedCases<<" positive, history and revocation cases.\n";
    std::cout<<"Note revocation passed at "<<cases<<" dispatch boundaries and four controls.\n";
}
