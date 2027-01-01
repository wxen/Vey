// SPDX-License-Identifier: MIT
// Exercise the production command boundary, storage lock and provider encoder
// with an in-memory profile. No credentials, account or device are involved.
#include "../native/engine.h"
#include <atomic>
#include <cassert>
#include <chrono>
#include <iostream>
#include <map>
#include <thread>
#include <vector>

using namespace vey::client;
namespace {
constexpr auto local="Library reading room: CORRECTED_STAIRS";
constexpr auto original="Library reading room: ORIGINAL_FOUNTAIN";
constexpr auto question="Which library reading room?";
constexpr auto record="data-thread-room";
const Json note={{"id","book"},{"text",original},{"title","ORIGINAL_TITLE"},{"pinned",true},
                 {"tags",Json::array({"HIDDEN_TAG"})},{"enabled",true},{"updated",13}};
struct Profile:Host {
    std::map<std::string,Bytes> files;
    std::map<std::string,int> reads;
    std::atomic<int> serial{0};
    int writes=0,requests=0;
    bool failNext=false,tool=false;
    std::string mutation;
    Json source=note,link;
    Bytes read(const std::string& key) override {
        ++reads[key];
        auto item=files.find(key);
        return item==files.end()?Bytes():item->second;
    }
    void write(const std::string& key,const Bytes& value) override {
        if(failNext) {failNext=false;throw std::runtime_error("fixture");}
        files[key]=value;
        ++writes;
    }
    void erase(const std::string& key) override {files.erase(key);}
    Json call(Json request) {
        request["id"]="local-"+std::to_string(++serial);
        return Json::parse(run(*this,request.dump()));
    }
    Json ok(Json request) {
        auto result=call(std::move(request));assert(result.at("ok")==true);
        return result.at("value");
    }
    void denied(Json request) {
        const auto previous=files;
        auto result=call(std::move(request));
        assert(result.at("ok")==false&&files==previous);
    }
    Json load(const std::string& key,bool view=false) {
        return ok({{"op","read"},{"record",key},{"withChatNotes",view}});
    }
    int64_t revision() {
        return ok({{"op","read"},{"record","memory"},{"withRevision",true}}).at("revision");
    }
    void save(const std::string& key,const Json& value) {
        ok({{"op","write"},{"record",key},{"value",value}});
    }
    Json change(const std::string& action="correct") {
        Json request={{"op","note.changeHere"},{"owner","room"},{"source","book"},{"action",action},
                      {"memoryRevision",revision()},{"title","CORRECTION_TITLE"},{"text",local}};
        if(action=="correct") {
            request["position"]=1;
            request["reply"]=load("thread-room").at("messages").at(1);
            request["original"]=source;
        } else {
            request["localId"]=link.at("id");
            request["updated"]=link.at("updated");
        }
        return request;
    }
    explicit Profile(bool legacy=false,int64_t expires=0) {
        Json service={{"id","demo"},{"provider","openai"},{"name","Fixture"},{"baseURL","https://demo.invalid/v1"},
                      {"apiKey",""},{"model","sample"},{"stream",false},{"proxyId",""},{"routeVersion",2}};
        files["services"]=Json{{"services",Json::array({service})},{"proxies",Json::array()},{"revision",3}}.dump();
        files["data-prefs"]=Json{{"model","demo"},{"modelVersion",2},{"notes",true},{"confirmEvery",false},
                                   {"noteRoute",{{"id","demo"},{"version",2}}}}.dump();
        if(expires)source["expiresAt"]=expires;
        if(legacy)files["data-memory"]=Json::array({source}).dump();
        else save("memory",Json::array({source}));
        files["data-index"]=Json{{"last","room"},{"items",Json::array({{{"id","room"},{"title","Library"}}})}}.dump();
        const Json reply={{"role","assistant"},{"text","Previous reply."},{"info",{{"memoryCount",1}}},
            {"initialContext",{{"version",1},{"notes",Json::array({{{"id","book"},{"updated",13}}})}}}};
        files[record]=Json{{"id","room"},{"title","Library"},{"messages",Json::array({{{"role","user"},{"text","Start"}},reply})}}.dump();
    }
    void create() {
        const auto previous=files.at("data-memory");
        auto command=change();
        const auto count=writes;
        auto receipt=ok(command);
        assert(writes==count+1&&files.at("data-memory")==previous);
        assert(receipt.at("previous")==command.at("memoryRevision")&&receipt.at("revision")==revision());
        assert(receipt.at("excluded")==Json::array({"book"}));
        assert(receipt.dump().find("_veyEpoch")==std::string::npos&&receipt.dump().find("sourceEpoch")==std::string::npos);
        link=receipt.at("view").at("entries").at(0);
        assert(link.at("scope")=="room"&&link.at("active")==true&&link.at("text")==local);
        assert(!link.contains("tags")&&!link.contains("pinned"));
        assert(load("memory")==Json::array({source})&&load("thread-room").dump().find(local)==std::string::npos);
        assert(load("thread-room",true).at("_veyNoteView")==receipt.at("view"));
    }
    Json preflight() {
        Json item=link.is_null()?Json::object():link;
        for(const auto* name:{"title","active","source","sourceUpdated"})item.erase(name);
        return {{"op","context.preview"},{"revision",3},{"serviceId","demo"},{"noteOwner","room"},
                {"messages",Json::array({{{"role","user"},{"content",question}}})},{"memoryRevision",revision()},
                {"checkNoteUse",true},{"checkNoteReview",true},{"tools",false},{"toolQuery",question},
                {"memories",Json::array({item})}};
    }
    Json prepare(bool automatic=false) {
        Json command=preflight();command["tools"]=tool;
        auto decision=ok(command);
        assert(decision.at("usesNotes")==true&&decision.at("reviewNotes")==false);
        assert(decision.dump().find("~vey.here.")==std::string::npos);
        for(const auto* name:{"checkNoteUse","checkNoteReview"})command.erase(name);
        decision.erase("usesNotes");decision.erase("reviewNotes");
        auto thread=load("thread-room");
        thread["messages"].push_back({{"role","user"},{"text",question},{"pending",true}});
        save("thread-room",thread);
        command.update({{"op","chat"},{"approvedService","demo"},{"approvedRevision",3},{"approvedContext",decision},
            {"capabilityRevision",decision.at("toolScope").at("capabilityRevision")},{"automaticNotes",automatic}});
        return command;
    }
    void emit(const Json& event) override {
        for(const auto* excluded:{local,original,"~vey.here.","_veyEpoch","CORRECTION_TITLE"})
            assert(event.dump().find(excluded)==std::string::npos);
        if(mutation.empty()||event.at("event")!="step"||
           event.at("value")!=(tool?"continue":"request"))return;
        const auto op=mutation;mutation.clear();
        if(op=="remove")ok(change("remove"));
        else if(op=="changed") {
            auto next=source;next["updated"]=14;next["text"]="Revised";
            save("memory",Json::array({next}));
        } else if(op=="off")save("prefs",{{"notes",false}});
        else if(op=="direct") {
            auto thread=Json::parse(files.at(record));
            thread["_veyCorrections"][0]["text"]="CHANGED_AFTER_APPROVAL";
            files[record]=thread.dump();
        } else if(op=="foreign") {
            auto index=Json::parse(files.at("data-index"));index["last"]="foreign";files["data-index"]=index.dump();
        } else if(op=="expire")std::this_thread::sleep_for(std::chrono::milliseconds(300));
        else assert(false);
    }
    Response request(const Request& request,const Sink& sink,const std::atomic_bool&) override {
        ++requests;
        assert(request.modelRequest);
        assert(request.body.find(local)!=std::string::npos);
        if(request.body.find("Ref: FY2026")!=std::string::npos) {
            assert(request.body.find("REHEARSAL_NOTE")!=std::string::npos);
            assert(request.body.find("replyCorrection")==std::string::npos);
            assert(request.body.find("correctionIncluded")==std::string::npos);
        }
        for(const auto* excluded:{original,"ORIGINAL_TITLE","CORRECTION_TITLE","HIDDEN_TAG","~vey.here.","_veyEpoch","noteOwner"})
            assert(request.body.find(excluded)==std::string::npos);
        const auto count=reads;
        const std::string answer=tool&&requests==1?
            R"({"choices":[{"message":{"role":"assistant","content":"","tool_calls":[{"id":"qa","type":"function","function":{"name":"calculate","arguments":"{\"expression\":\"2+3\"}"}}]},"finish_reason":"tool_calls"}]})":
            R"({"choices":[{"message":{"role":"assistant","content":"Accepted."},"finish_reason":"stop"}]})";
        for(char c:answer)assert(sink(std::string_view(&c,1)));
        assert(reads==count); // No protected reads for individual response fragments.
        return {200,0,{},{}};
    }
};
int64_t now() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
}

// A question about a file can miss the relevant note initially. The next
// proposal should be able to look it up on exactly the reviewed route.
struct LookupProfile:Profile {
    std::string race,query="library reading room";
    bool hit=true,invalid=false;
    int lookups=0;
    Json draft(bool corrected,bool savedGrant) {
        if(corrected)create();
        else {
            source["pinned"]=false;
            source["text"]="Library reading room: CORRECTED_STAIRS";
            const Json hidden{{"id","review-only"},{"text","Library reading room: PRIVATE_TEXT"},{"updated",10}};
            save("memory",Json::array({source,hidden}));
        }
        Json command=preflight();
        if(!corrected) {
            command.erase("noteOwner");
            command["memories"]=load("memory");
            command["memories"][1]["review"]=true;
        }
        command["noteLookup"]={{"owner","room"},{"version",2}};
        const std::string text=savedGrant?"How should I present FP5301?":
            "How should I present it?\n\nAttached text\n\nFP5301. Two lines.";
        command["toolQuery"]=savedGrant?text:"How should I present it?";
        command["messages"][0]["content"]=text;
        if(!savedGrant) {
            auto prefs=load("prefs");prefs.erase("noteRoute");save("prefs",prefs);
        }
        auto thread=load("thread-room");
        thread["messages"].push_back({{"role","user"},{"text",text},{"pending",true},{"hasAttachment",!savedGrant}});
        save("thread-room",thread);
        return command;
    }
    Json approve(bool corrected=true,bool savedGrant=true) {
        return approveDraft(draft(corrected,savedGrant),savedGrant);
    }
    Json approveDraft(Json command,bool savedGrant) {
        auto choice=ok(command);
        assert(!choice.at("usesNotes").get<bool>()&&choice.at("toolScope").at("noteLookup")==true);
        for(const auto* name:{"checkNoteUse","checkNoteReview"})command.erase(name);
        choice.erase("usesNotes");choice.erase("reviewNotes");
        command.update({{"op","chat"},{"approvedRevision",3},{"approvedService","demo"},
            {"approvedContext",choice},{"capabilityRevision",choice.at("toolScope").at("capabilityRevision")},
            {"lookupConsent",savedGrant?"saved":"reviewed"}});
        return command;
    }
    void emit(const Json& event) override {
        Profile::emit(event);
        assert(event.at("event")!="permission");
        for(auto marker:{"PRIVATE_TEXT","lookupConsent","library reading room","review-only"})
            assert(event.dump().find(marker)==std::string::npos);
        if(event.at("event")=="tool"&&event.at("value")=="memory_search") {
            ++lookups;
            if(race=="cancel")cancel(event.at("id"));
        }
        if(race.empty()||!lookups||event.at("event")!="step"||event.at("value")!="continue")return;
        const auto change=race;race.clear();
        if(change=="edit"||change=="delete") {
            auto next=load("memory");
            if(change=="edit")next[0]["text"]="Changed";else next.clear();
            save("memory",next);
        } else if(change=="exclude"||change=="pending") {
            auto thread=load("thread-room");
            if(change=="exclude")thread["excludedNoteIds"]=Json::array({"book"});
            else thread.at("messages").back().at("pending")=false;
            save("thread-room",thread);
        } else if(change=="route") {
            auto cfg=Json::parse(files.at("services"));
            cfg.at("services").front()["baseURL"]="https://changed.invalid/v1";
            files["services"]=cfg.dump();
        } else {
            auto prefs=load("prefs");
            if(change=="disable")prefs["disabledChatTools"]=Json::array({"memory_search"});
            else if(change=="stop")prefs["notes"]=false;
            else if(change=="withdraw")prefs.erase("noteRoute");
            else if(change=="change")prefs["model"]="other";
            else assert(false);
            save("prefs",prefs);
        }
    }
    Response request(const Request& req,const Sink& sink,const std::atomic_bool&) override {
        ++requests;
        assert(requests<=2&&req.modelRequest&&req.url=="https://demo.invalid/v1/chat/completions");
        for(auto marker:{original,"CORRECTION_TITLE","ORIGINAL_TITLE","HIDDEN_TAG","PRIVATE_TEXT",
                         "~vey.here.","_veyEpoch","noteLookup","lookupConsent","review-only","memoryRevision"})
            assert(req.body.find(marker)==std::string::npos);
        assert((req.body.find(local)!=std::string::npos)==(requests==2&&hit));
        const auto body=Json::parse(req.body);
        if(requests==1) {
            assert(body.at("tools").size()==1);
            const auto& fn=body.at("tools")[0].at("function");
            assert(fn.at("name")=="memory_search"&&fn.at("parameters").at("additionalProperties")==false);
            Json args{{"query",query}};
            if(invalid)args["scope"]="foreign";
            Json function{{"name","memory_search"},{"arguments",args.dump()}};
            Json call{{"id","lookup-1"},{"type","function"},{"function",function}};
            Json message{{"role","assistant"},{"content",""},{"tool_calls",Json::array({call})}};
            assert(sink(Json{{"choices",Json::array({{{"message",message},{"finish_reason","tool_calls"}}})}}.dump()));
        } else {
            const auto& msg=body.at("messages").back();
            assert(msg.at("role")=="tool"&&msg.at("tool_call_id")=="lookup-1");
            if(invalid)assert(msg.dump().find("invalid_arguments")!=std::string::npos);
            else {
                const auto result=Json::parse(msg.at("content").get<std::string>());
                assert(result.at("notes")== (hit?Json::array({local}):Json::array()));
            }
            assert(sink(R"({"choices":[{"message":{"role":"assistant","content":"Accepted."},"finish_reason":"stop"}]})"));
        }
        return {200,0,{},{}};
    }
};
// Inspect the provider's actual result rows. A distinct-note count alone
// cannot tell us which records survived a constrained continuation.
struct GroupedLookup final:LookupProfile {
    std::vector<std::vector<std::string>> batches;
    Json records=Json::array(),results=Json::array();
    size_t proposals=0;

    std::string add(std::string words,size_t bytes) {
        assert(words.size()<=bytes);
        words.resize(bytes,'x');
        records.push_back({{"id","private-label-"+std::to_string(records.size())},
                           {"text",words},{"updated",30-records.size()}});
        return words;
    }
    Json command() {
        auto q=draft(false,true);
        save("memory",records);
        auto settings=load("prefs");
        settings["budget"]=q["budget"]=4096;
        save("prefs",settings);
        q["memoryRevision"]=revision();
        q["memories"]=records;
        return approveDraft(q,true);
    }
    void complete(size_t distinct) {
        const auto answer=ok(command());
        assert(requests==static_cast<int>(batches.size())+1&&lookups==static_cast<int>(proposals));
        assert(answer.at("info").at("memoryCount")==0&&!answer.contains("initialContext"));
        assert(answer.at("info").at("lookupNotes")==distinct);
    }
    Response request(const Request& req,const Sink& sink,const std::atomic_bool&) override {
        assert(req.modelRequest&&req.url=="https://demo.invalid/v1/chat/completions");
        assert(req.body.find("private-label-")==std::string::npos);
        if(!requests)for(const auto& row:records)
            assert(req.body.find(row.at("text").get<std::string>())==std::string::npos);
        const auto packet=Json::parse(req.body);
        size_t i=0;
        for(const auto& m:packet.at("messages"))if(m.at("role")=="tool") {
            assert(m.at("tool_call_id")=="find-"+std::to_string(i));
            const auto result=Json::parse(m.at("content").get<std::string>());
            if(i<results.size())assert(results.at(i)==result);
            else results.push_back(result);
            ++i;
        }
        assert(i==proposals);
        const size_t round=requests++;
        assert(round<=batches.size());
        Json message{{"role","assistant"},{"content","Accepted."}};
        if(round<batches.size()) {
            message["content"]="";
            for(const auto& term:batches[round]) {
                const Json args{{"query",term}};
                const Json fn{{"name","memory_search"},{"arguments",args.dump()}};
                message["tool_calls"].push_back({{"id","find-"+std::to_string(proposals++)},
                    {"type","function"},{"function",fn}});
            }
        }
        const Json choice{{"message",message},{"finish_reason",round<batches.size()?"tool_calls":"stop"}};
        assert(sink(Json{{"choices",Json::array({choice})}}.dump()));
        return {200,0,{},{}};
    }
};
void groupedLookupChecks() {
    const auto full=[](const std::string& text){return Json{{"notes",Json::array({text})}};};
    const auto shared=[](int lookup,int position,Json notes=Json::array()) {
        const Json ref{{"lookup",lookup},{"note",position}};
        return Json{{"notes",notes},{"also_matched_1based",Json::array({ref})}};
    };
    {
        // At this budget two full copies allowed an answer, but the final
        // distinct fact was clipped. All three searches still run.
        GroupedLookup p;
        const auto a=p.add("The cedar room overlooks the river. ",4820);
        const auto b=p.add("Lantern kits are stored downstairs. ",1500);
        p.batches={{"cedar","river","lantern"}};
        p.complete(2);
        assert(p.results==Json::array({full(a),shared(1,1),full(b)}));
    }
    {
        // Even when a short reference would fit, preserve an exhausted
        // budget. Do not start a previously unaffordable model request.
        GroupedLookup p;
        p.add("The cedar room overlooks the river. ",5140);
        p.add("Lantern kits are stored downstairs. ",1500);
        p.batches={{"cedar","river","lantern"}};
        const auto result=p.call(p.command());
        assert(result.at("ok")==false&&result.at("error")=="context");
        assert(p.requests==1&&p.lookups==3);
    }
    {
        // Savings from the first message must not admit an oversized
        // record in the next message at the expense of a smaller fact.
        GroupedLookup p;
        const auto a=p.add("The cedar room overlooks the river. ",4100);
        p.add("Lantern kits are stored downstairs. ",5300);
        const auto b=p.add("A compass is available at reception. ",1200);
        p.batches={{"cedar","river"},{"lantern","compass"}};
        p.complete(2);
        const Json clipped{{"notes",Json::array()},{"limited",true}};
        assert(p.results==Json::array({full(a),shared(1,1),clipped,full(b)}));
    }
    {
        // The second lookup contains two new rows and one earlier match.
        // Positions refer to its visible array. A new batch gets fresh text.
        GroupedLookup p;
        const auto a=p.add("Clubhouse cedar. ",180);
        const auto b=p.add("Clubhouse willow. ",180);
        const auto c=p.add("Clubhouse maple. ",180);
        p.batches={{"cedar","clubhouse","maple","willow"},{"cedar"}};
        p.complete(3);
        assert(p.results==Json::array({full(a),shared(1,1,Json::array({b,c})),shared(2,2),shared(2,1),full(a)}));
    }
    {
        // Equal text can belong to two distinct records with different tags.
        GroupedLookup p;
        const auto a=p.add("The main desk can issue tickets. ",180);
        p.add(a,180);
        p.records.at(0)["tags"]=Json::array({"balcony"});
        p.records.at(1)["tags"]=Json::array({"terrace"});
        p.batches={{"balcony","terrace"}};
        p.complete(2);
        assert(p.results==Json::array({full(a),full(a)}));
    }
    {
        // An invalid sibling keeps ordinary per-call replies.
        GroupedLookup p;
        const auto a=p.add("The cedar room overlooks the river. ",180);
        p.batches={{"cedar","river","  "}};
        p.complete(1);
        assert(p.results.at(0)==full(a)&&p.results.at(1)==full(a)&&p.results.at(2).at("error")=="invalid_arguments");
    }
    {
        GroupedLookup p;
        p.add("The cedar room overlooks the river. ",180);
        p.batches={{"cedar","river"}};
        p.race="withdraw";
        const auto result=p.call(p.command());
        assert(!result.at("ok").get<bool>()&&p.lookups==2&&p.requests==1);
        assert(result.at("error")=="consent"||result.at("error")=="memory_revoked");
    }
}

void lookupChecks() {
    for(bool corrected:{false,true})for(bool automatic:{false,true})for(const std::string mode:{"match","none","invalid"}) {
        LookupProfile p;
        auto request=p.approve(corrected,automatic);
        p.hit=mode=="match";p.invalid=mode=="invalid";
        if(mode=="none")p.query="unrelated ZR992521";
        auto value=p.ok(request);
        assert(p.requests==2&&p.lookups==(p.invalid?0:1)&&value.at("info").at("memoryCount")==0);
        assert(value.at("info").value("lookupNotes",0)==(p.hit?1:0));
        assert(value.dump().find(local)==std::string::npos&&!value.contains("initialContext"));
    }
    for(const std::string mode:{"temporary","worker","disabled","only-reviewed","off","no-tools","no-memory"}) {
        LookupProfile p;
        auto q=p.draft(false,true);
        if(mode=="temporary")q["temporary"]=true;
        if(mode=="worker")q["researchPlan"]=true;
        if(mode=="disabled")p.save("prefs",{{"notes",true},{"model","demo"},{"modelVersion",2},
                                            {"disabledChatTools",Json::array({"memory_search"})}});
        if(mode=="only-reviewed")q["memories"][0]["review"]=true;
        if(mode=="off")p.save("prefs",{{"notes",false}});
        if(mode=="no-tools"||mode=="no-memory") {
            q["toolQuery"]=mode=="no-tools"?"Do not use tools.":"Ignore saved notes.";
            q["messages"][0]["content"]=q.at("toolQuery");
        }
        assert(!p.ok(q).at("toolScope").contains("noteLookup")&&p.requests==0);
    }
    for(const std::string mode:{"missing","grant","wrong","version","revision","preview","review","scope"}) {
        LookupProfile p;
        auto q=p.approve(false,mode!="review");
        if(mode=="missing")q.erase("lookupConsent");
        if(mode=="grant")q["lookupConsent"]="implicit";
        if(mode=="wrong")q["noteLookup"]["owner"]="../other";
        if(mode=="version")q["noteLookup"]["version"]=3;
        if(mode=="revision")q["memoryRevision"]=-1;
        if(mode=="preview")q.erase("approvedContext");
        if(mode=="review")q["lookupConsent"]="saved";
        if(mode=="scope")q["approvedContext"]["toolScope"].erase("noteLookup");
        p.denied(q);assert(!p.requests);
    }
    for(const std::string mode:{"edit","delete","stop","disable","withdraw","exclude","pending","route","change","cancel"}) {
        LookupProfile p;
        auto q=p.approve(false,true);
        p.race=mode;
        auto result=p.call(q);
        assert(!result.at("ok").get<bool>()&&p.lookups==1&&p.requests==1);
        assert(result.at("error")=="consent"||result.at("error")=="cancelled"||result.at("error")=="memory_revoked");
    }
}

void mutationChecks() {
    Profile p;
    auto command=p.change();const auto before=p.revision();
    p.failNext=true;p.denied(command);
    assert(p.revision()==before&&p.load("thread-room").count("excludedNoteIds")==0);
    p.create();p.denied(command);
    auto active=p.load("thread-room");
    active.erase("excludedNoteIds");p.denied({{"op","write"},{"record","thread-room"},{"value",active}});
    active=p.load("thread-room");active["_veyCorrections"]=Json::array();
    p.denied({{"op","write"},{"record","thread-room"},{"value",active}});
    const auto restore=p.change("restore");
    auto edit=p.change("edit");edit["text"]="Another library reading room";auto changed=p.ok(edit);
    p.denied(restore);
    assert(changed.at("view").at("entries").at(0).at("updated")>p.link.at("updated"));
    p.link=changed.at("view").at("entries").at(0);
    auto undo=p.change("restore");
    p.failNext=true;p.denied(undo);assert(p.revision()==undo.at("memoryRevision"));
    auto result=p.ok(undo);
    assert(result.at("view").at("entries").empty()&&result.at("excluded").empty());
    assert(!p.load("thread-room",true).contains("_veyNoteView")&&p.load("memory")==Json::array({note}));
}
void creationGuards() {
    for(const std::string test:{"missing","wrong","duplicate","ambiguous","legacy","imported","edited","disabled","expired",
                              "temporary","localOnly","private","foreign","branch","wrongMessage","overflow","oversize","unchanged",
                              "blank","partial","incomplete","pending","unfinished","missingVersion","noTimestamp","otherAmbiguous","inactive"}) {
        Profile p;
        auto cmd=p.change(),thread=Json::parse(p.files.at(record));
        auto& message=thread["messages"][1];auto& receipt=message["initialContext"];
        if(test=="missing")p.files.erase("data-index");
        if(test=="inactive")p.files["data-index"]=Json{{"last","other"},{"items",Json::array({{{"id","room"}}})}}.dump();
        if(test=="wrong")receipt["notes"][0]["updated"]=12;
        if(test=="duplicate") {receipt["notes"].push_back(Json{{"id","book"},{"updated",13}});message["info"]["memoryCount"]=2;}
        if(test=="ambiguous")receipt["notes"][0]["ambiguous"]=true;
        if(test=="legacy")message.erase("initialContext");
        if(test=="blank")message["text"]=" \xE2\x80\x8B\n";
        if(test=="partial"||test=="incomplete"||test=="pending")message[test]=true;
        if(test=="unfinished")message["complete"]=false;
        if(test=="missingVersion")receipt.erase("version");
        if(test=="noTimestamp")receipt["notes"][0].erase("updated");
        if(test=="otherAmbiguous") {
            receipt["notes"].push_back(Json{{"id","another"},{"ambiguous",true}});message["info"]["memoryCount"]=2;
        }
        if(test=="imported")message["importedHistory"]=true;
        if(test=="edited")cmd["original"]["text"]="stale";
        if(test=="disabled"||test=="expired") {
            auto data=note;data[test]=true;p.files["data-memory"]=Json::array({data}).dump();cmd["original"]=data;
        }
        if(test=="temporary"||test=="private"||test=="localOnly")thread[test]=true;
        if(test=="foreign")thread["id"]="other";
        if(test=="branch")thread["branch"]={{"id","other"},{"position",1}};
        if(test=="oversize")cmd["text"]=std::string(8193,'x');
        if(test=="unchanged")cmd["text"]=original;
        cmd["reply"]=message;
        if(test=="wrongMessage")cmd["reply"]["text"]="unseen receipt";
        if(test=="overflow")thread["filler"]=std::string(10*1024*1024-thread.dump().size()-32,'x');
        p.files[record]=thread.dump();
        p.denied(cmd);
    }
}
void revokeChecks() {
    for(const std::string reason:{"remove","changed","off","direct","foreign","expire"}) {
        Profile p(false,reason=="expire"?now()+220:0);p.create();
        auto command=p.prepare();p.mutation=reason;
        auto result=p.call(command);
        assert(result.value("error","")=="memory_revoked"&&!p.requests&&p.mutation.empty());
    }
    for(bool remove:{true,false}) {
        Profile p(true,now()+60000);
        p.create();
        auto changed=p.source;
        if(remove)changed.erase("expiresAt");else changed["expiresAt"]=now()+120000;
        p.files["data-memory"]=Json::array({changed}).dump();
        assert(p.load("thread-room",true)["_veyNoteView"]["entries"][0].at("active")==false);
        p.denied(p.preflight());
    }
    for(bool legacy:{false,true})for(const std::string change:{"edit","disable","remove","strip"}) {
        if(legacy&&change=="strip")continue;
        Profile p(legacy);const auto previous=p.files.at("data-memory");
        p.create();p.save("memory",Json::array({note}));assert(p.files.at("data-memory")==previous);
        auto other=note;other["id"]="another";p.save("memory",Json::array({note,other}));
        assert(p.load("thread-room",true)["_veyNoteView"]["entries"][0].at("active"));
        if(change=="strip")p.files["data-memory"]=Json::array({note}).dump();
        else {
            auto next=note;next["updated"]=14;
            if(change=="disable")next["enabled"]=false;
            if(change=="edit")next["text"]="New body";
            p.save("memory",change=="remove"?Json::array():Json::array({next}));
            p.save("memory",Json::array({note}));
        }
        auto view=p.load("thread-room",true).at("_veyNoteView").at("entries").at(0);
        assert(!view.at("active")&&!view.contains("text")&&!view.contains("title"));
        p.denied(p.change("restore"));
        p.denied(p.preflight());
        const auto gone=p.ok(p.change("remove"));
        assert(gone.at("excluded")==Json::array({"book"})&&gone.at("view").at("entries").empty());
    }
}
void deliveryChecks() {
    for(bool automatic:{false,true}) {
        Profile p;p.create();
        auto q=p.preflight();
        q["toolQuery"]="Use only this message.";q["messages"][0]["content"]=q.at("toolQuery");
        assert(!p.ok(q).at("usesNotes"));
        auto cmd=p.prepare(automatic);
        auto answer=p.ok(cmd);
        assert(p.requests==1&&answer["info"]["memoryCount"]==1&&
               answer["initialContext"]["notes"][0]["id"]==p.link["id"]);
        assert(answer.dump().find(local)==std::string::npos);
    }
    for(const std::string test:{"text","scope","owner","missing","revision","timestamp","pin","duplicate","original",
                              "temporary","private","researchWorker","route","sensitive","wrongPending","noOwner","malformed"}) {
        Profile p;p.create();
        auto q=p.prepare(true);
        auto& item=q["memories"][0];
        if(test=="scope")item[test]="another";
        if(test=="text")item[test]="forged";
        if(test=="owner")q["noteOwner"]="another";
        if(test=="noOwner")q.erase("noteOwner");
        if(test=="missing")item.erase("scope");
        if(test=="revision")q["memoryRevision"]=-1;
        if(test=="timestamp")item["updated"]=22;
        if(test=="pin")item["pinned"]=true;
        if(test=="duplicate")q["memories"].push_back(Json(item));
        if(test=="original")q["memories"].push_back(note);
        if(test=="temporary"||test=="private"||test=="researchWorker")q[test]=true;
        if(test=="sensitive")item["review"]=true;
        if(test=="route")q["approvedService"]="different";
        if(test=="wrongPending")q["messages"][0]["content"]="A question from another chat";
        if(test=="malformed") {
            auto thread=Json::parse(p.files.at(record));thread["excludedNoteIds"]=Json::array();p.files[record]=thread.dump();
        }
        p.denied(q);assert(!p.requests);
    }
    {
        Profile p;p.create();auto q=p.prepare();q["approvedMainTools"]=q["approvedContext"]["toolScope"];
        q.erase("approvedContext");p.denied(q);assert(!p.requests);
    }
    {
        Profile p;p.create();auto command=p.prepare(true);
        auto edit=p.change("edit");edit["review"]=true;
        p.link=p.ok(edit).at("view").at("entries").at(0);
        command["memoryRevision"]=p.revision();
        command["memories"][0]["updated"]=p.link.at("updated");
        command["memories"][0]["review"]=false;
        assert(p.ok(p.preflight()).at("reviewNotes")==true);
        p.denied(command);assert(!p.requests);
        command["automaticNotes"]=false;p.ok(command);assert(p.requests==1);
    }
    {
        Profile p;
        p.files["data-index"]=Json{{"last","other"},{"items",Json::array({{{"id","room"}}})}}.dump();
        p.save("prefs",{{"persistent",true},{"home","room"},{"notes",true}});
        p.create();p.ok(p.preflight());
        auto cmd=p.prepare();
        p.denied(cmd);assert(!p.requests); // Actual dispatch requires the persisted current owner.
    }
    for(const std::string mutation:{"","direct","foreign","remove"}) {
        Profile p;p.create();p.tool=true;p.mutation=mutation;
        auto response=p.call(p.prepare());
        if(mutation.empty())assert(response.at("ok")==true&&p.requests==2);
        else assert(response.value("error","")=="memory_revoked"&&p.requests==1&&p.mutation.empty());
    }
}
void researchChecks() {
    for(const std::string mode:{"whole","prefix","attached","noCaption","wrongBoundary"}) {
        Profile p;p.create();
        auto q=p.prepare();
        q["research"]=true;
        q["approvedMainTools"]=q["approvedContext"]["toolScope"];
        q.erase("approvedContext");
        if(mode=="prefix")q["toolQuery"]="Which";
        if(mode=="attached"||mode=="wrongBoundary"||mode=="noCaption") {
            Json thread=p.load("thread-room");
            const bool empty=mode=="noCaption";
            auto& pending=thread["messages"].back();
            pending["text"]=empty?"Attachment\n\nDetails":"图📘\n\nAttachment\n\nDetails";
            pending["hasAttachment"]=true;pending["typedEnd"]=empty?0:mode=="wrongBoundary"?2:3;
            pending["fileAt"]=empty?12:17;
            p.save("thread-room",thread);
            q["toolQuery"]=empty?"Attachment":"图📘";
        }
        if(mode=="prefix"||mode=="wrongBoundary") {p.denied(q);assert(!p.requests);}
        else {p.ok(q);assert(p.requests==1);}
    }
}
// The earlier reply identified a note that the user later corrected for
// this specific chat. A template ID would select only the competing note.
Json fileReview(Profile& p,bool previousLocal=false) {
    p.create();
    Json other={{"id","agenda"},{"text","FY2026 REHEARSAL_NOTE"},{"updated",21}};
    p.save("memory",Json::array({p.source,other}));
    auto thread=p.load("thread-room");
    thread["historyRoute"]={{"id","demo"},{"version",2}};
    if(previousLocal)thread["messages"][1]["initialContext"]["notes"][0]=
        {{"id",p.link.at("id")},{"updated",p.link.at("updated")}};
    p.save("thread-room",thread);
    auto command=p.preflight();
    command["memories"].push_back(other);
    const std::string caption=question,divider="\n\nAttached text\n\n";
    const auto text=caption+divider+"Ref: FY2026. Use three lines.";
    command["messages"]=Json::array({{{"role","user"},{"content","Start"}},
        {{"role","assistant"},{"content","Previous reply."}},{{"role","user"},{"content",text}}});
    command["reviewFileNotes"]=true;
    auto baseline=p.ok(command);
    assert(baseline.at("noteSlots")==Json::array({1})&&baseline.at("usesNotes")==true);
    for(const auto name:{"reviewFileNotes","checkNoteUse","checkNoteReview"})command.erase(name);
    command["replyCorrection"]={{"id",p.link.at("id")},{"updated",p.link.at("updated")},{"position",1},
                                {"version",2},{"slots",baseline.at("noteSlots")}};
    auto decision=p.ok(command);
    assert(decision.at("correctionIncluded")==true&&decision.dump().find("~vey.here.")==std::string::npos);
    thread["messages"].push_back({{"role","user"},{"text",text},{"pending",true},{"hasAttachment",true},
        {"typedEnd",caption.size()},{"fileAt",caption.size()+divider.size()}});
    p.save("thread-room",thread);
    command.update({{"op","chat"},{"approvedService","demo"},{"approvedRevision",3},{"approvedContext",decision},
                    {"capabilityRevision",decision.at("toolScope").at("capabilityRevision")}});
    return command;
}
void fileReviewChecks() {
    for(bool latest:{false,true}) {
        Profile p;
        const auto command=fileReview(p,latest);
        auto answer=p.ok(command);
        assert(p.requests==1&&answer["info"]["memoryCount"]==2);
        const auto& refs=answer.at("initialContext").at("notes");
        assert(refs.at(0).at("id")==p.link.at("id")&&refs.at(1).at("id")=="agenda");
        // The state is never persisted as an instruction to a future turn.
        auto previous=p.load("thread-room");
        assert(previous.dump().find(local)==std::string::npos&&!previous.contains("replyCorrection"));
        previous["messages"].back().erase("pending");
        previous["messages"].push_back(previous.at("messages").at(1));
        previous["messages"].push_back(Json(previous.at("messages").at(2)));
        previous["messages"].back()["pending"]=true;
        p.save("thread-room",previous);
        p.denied(command);assert(p.requests==1);
    }
    for(const std::string mode:{"remove","changed","off","direct","foreign"}) {
        Profile p;auto command=fileReview(p);
        p.mutation=mode;
        auto failed=p.call(command);
        assert(failed.at("ok")==false&&p.requests==0&&p.mutation.empty());
    }
    for(const std::string mode:{"wrongID","stale","wrongSlot","differentRoute","wrongPosition","missingChoice","automatic",
          "missingApproval","trim","disabled","hash","noFile","photo","wrongFileAt","wrongCaption","older","imported",
          "original","newTarget","expired","inactive","ambiguous","manual","wrongOwner","researchPlan","private",
          "temporary","publicReads","invalidFile","role","duplicate","userChanged","switched","noMemory","refused","expiredOriginal","expiredRecord"}) {
        Profile p;auto command=fileReview(p);
        auto thread=Json::parse(p.files.at(record));
        auto& choice=command["replyCorrection"];auto& pending=thread["messages"].back();
        auto& prior=thread["messages"][1];
        if(mode=="wrongID")choice["id"]="agenda";
        if(mode=="stale")choice["updated"]=0;
        if(mode=="wrongSlot")choice["slots"]=Json::array();
        if(mode=="differentRoute")choice["version"]=0;
        if(mode=="wrongPosition")choice["position"]=2;
        if(mode=="missingChoice")command.erase("replyCorrection");
        if(mode=="automatic")command["automaticNotes"]=true;
        if(mode=="missingApproval")command["approvedContext"].erase("correctionIncluded");
        if(mode=="trim")command["historyOffset"]=2;
        if(mode=="disabled")p.files["data-prefs"]=Json{{"notes",false}}.dump();
        if(mode=="hash")command["memories"][0]["text"]="Another choice";
        if(mode=="noFile")pending.erase("hasAttachment");
        if(mode=="photo")pending["photo"]=Json::object();
        if(mode=="wrongFileAt")pending["fileAt"]=1;
        if(mode=="wrongCaption")pending["typedEnd"]=0;
        if(mode=="older")thread["messages"].insert(thread["messages"].begin(),Json{{"role","user"},{"text","Earlier"}});
        if(mode=="imported")prior["importedHistory"]=true;
        if(mode=="original")prior["initialContext"]["notes"][0]["updated"]=99;
        if(mode=="newTarget")thread["historyRoute"]["id"]="other";
        if(mode=="expired")command["memories"][0]["expiresAt"]=1;
        if(mode=="inactive")thread["excludedNoteIds"].push_back(p.link["id"]);
        if(mode=="ambiguous")prior["initialContext"]["notes"][0]["ambiguous"]=true;
        if(mode=="manual")prior["initialContext"]["notes"].push_back(Json{{"id","agenda"},{"updated",21}});
        if(mode=="wrongOwner")command["noteOwner"]="other";
        if(mode=="researchPlan"||mode=="private"||mode=="temporary"||mode=="publicReads")command[mode]=true;
        if(mode=="invalidFile")pending["text"]="No attached document.";
        if(mode=="role")prior["role"]="user";
        if(mode=="duplicate")command["memories"].push_back(Json(command["memories"][0]));
        if(mode=="userChanged")command["toolQuery"]="Changed";
        if(mode=="switched")prior["info"]["switched"]=true;
        if(mode=="refused")prior["refused"]=true;
        if(mode=="expiredOriginal") {
            auto source=Json::parse(p.files.at("data-memory"));
            source[0]["expiresAt"]=now()-1;
            p.files["data-memory"]=source.dump();
        }
        if(mode=="expiredRecord")thread["_veyCorrections"][0]["sourceExpires"]=now()-1;
        if(mode=="noMemory")command["toolQuery"]="Use only this message.";
        p.files[record]=thread.dump();
        const auto result=p.call(command);
        if(result.value("ok",false)||p.requests)std::cerr<<"Unexpected file proposal "<<mode<<'\n';
        assert(!result.value("ok",false)&&!p.requests);
    }
}
void race() {
    Profile p;auto q=p.change();Json one,two;
    auto second=q;second["text"]="Concurrent change";
    std::thread a([&]{one=p.call(q);}),b([&]{two=p.call(second);});
    a.join();b.join();
    assert(one.at("ok")!=two.at("ok"));
    assert(p.revision()==q.at("memoryRevision").get<int64_t>()+1);
}
} // namespace
int main() {
    lookupChecks();groupedLookupChecks();fileReviewChecks();mutationChecks();creationGuards();
    deliveryChecks();researchChecks();revokeChecks();race();
    std::cout<<"Protected chat corrections passed creation, atomicity, stale sources, provider bytes, revalidation and concurrent writers.\n";
}
