// SPDX-License-Identifier: MIT
// One synthetic in-memory stream. The test controls every transport read,
// wake-up and race point. No platform or service is required.
#include "../native/engine.h"
#include <cassert>
#include <chrono>
#include <future>
#include <iostream>
#include <map>
#include <thread>
using namespace vey::client;
using namespace std::chrono_literals;
namespace {
struct Fixture final:Host {
    std::map<std::string,Bytes> records;
    Json chat,events=Json::array();
    std::string sent,shown;
    uint64_t ticket=0;
    unsigned offers=0,rounds=0;
    std::function<Response(const Sink&)> stream;
    std::function<void()> onConfigRead;
    Bytes read(const std::string& key)override{
        if(key=="services"&&onConfigRead)onConfigRead();
        return records[key];
    }
    void write(const std::string& key,const Bytes& bytes)override{records[key]=bytes;}
    void erase(const std::string& key)override{records.erase(key);}
    void emit(const Json& event)override{
        assert(event.at("event")!="permission");
        if(event.at("event")=="delta"){
            shown+=event.at("value").get<std::string>();
            assert(sent.compare(0,shown.size(),shown)==0);
        }
        events.push_back(event);
    }
    Response request(const Request& req,const Sink& sink,const std::atomic_bool& stop)override{
        assert(!stop&&req.modelRequest&&req.method=="POST"&&req.proxy.empty());
        assert(req.body.find("deferDelta")==std::string::npos&&req.body.find("ticket")==std::string::npos);
        ++rounds;
        return stream(sink);
    }
    Fixture() {
        auto cfg=Json{{"op","service.save"},{"id","save"},{"value",{{"id","model"},{"name","Fixture"},
            {"provider","openai"},{"baseURL","https://demo.invalid/v1"},{"model","chat-demo"},{"apiKey",""},{"stream",true}}}};
        assert(Json::parse(run(*this,cfg.dump())).at("ok")==true);
        chat={{"op","chat"},{"id","reply"},{"serviceId","model"},{"approvedService","model"},
            {"approvedRevision",Json::parse(records.at("services")).at("revision")},{"tools",false},
            {"messages",Json::array({{{"role","user"},{"content","Calculate 6 times 7."}}})}};
        deferDelta=[&](const std::string& id,uint64_t key){
            assert(id=="reply"&&key!=0&&key!=ticket);
            ticket=key;++offers;
            return true;
        };
    }
    Json complete() {
        auto result=Json::parse(run(*this,chat.dump()));
        assert(rounds>0);
        assert(take(ticket)==DeltaStatus::stale);
        if(result.at("ok")==true){
            assert(shown==sent);
            if(rounds==1)assert(result.at("value").at("text")==sent);
        }
        return result;
    }
    void text(const Sink& sink,const std::string& part,bool split=false) {
        sent+=part;
        auto event="data: {\"choices\":[{\"delta\":{\"content\":"+Json(part).dump()+"}}]}\n\n";
        if(split){for(char c:event)assert(sink(std::string_view(&c,1)));}
        else assert(sink(event));
    }
    void burst(const Sink& sink) {
        for(int i=0;i<18;i++)text(sink,"x");
    }
    void paused(const Sink& sink){
        burst(sink);
        assert(ticket&&shown.size()<sent.size());
        std::this_thread::sleep_for(20ms);
    }
    DeltaStatus take(uint64_t key) {
        std::string encoded;
        auto status=takeDelta("reply",key,restricted,[&](const std::string& data){encoded=data;return true;});
        if(status==DeltaStatus::ready) {
            auto value=Json::parse(encoded);
            assert(value.size()==3&&value.at("id")=="reply"&&value.at("event")=="delta");
            emit(value);
        }
        return status;
    }
    static Response finish(const Sink& sink){
        sink("data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n");
        return {200,0,{},{}};
    }
};
void releaseAndReuse(){
    uint64_t older=0;
    for(int pass=0;pass<2;pass++) {
        Fixture h;
        h.stream=[&](const Sink& sink) {
            h.text(sink,"日🙂",true);
            assert(h.shown==h.sent);
            h.paused(sink);
            assert(h.ticket!=older&&h.take(older)==DeltaStatus::stale);
            assert(takeDelta("absent",h.ticket,{},[](const std::string&){return true;})==DeltaStatus::stale);
            assert(h.take(h.ticket)==DeltaStatus::ready&&h.shown==h.sent);
            assert(h.take(h.ticket)==DeltaStatus::stale);
            older=h.ticket;
            h.text(sink," tail 🎵",true);
            return Fixture::finish(sink);
        };
        assert(h.complete().at("ok")==true&&h.rounds==1);
    }
}
void terminalAndFallback(){
    for(auto mode:{"normal","timeout","late-error","reject","throw","overflow","encode","gone"}) {
        Fixture h;
        const std::string test=mode;
        if(test=="reject"||test=="throw"){
            auto save=h.deferDelta;
            h.deferDelta=[&,save](const std::string& id,uint64_t ticket){
                save(id,ticket);
                if(test=="throw")throw std::runtime_error("schedule");
                return false;
            };
        }
        h.stream=[&](const Sink& sink) {
            h.burst(sink);
            assert(h.ticket);
            auto key=h.ticket;
            if(test=="timeout")return Response{0,0,"timeout",{}};
            if(test=="normal")return Fixture::finish(sink);
            if(test=="overflow")h.text(sink,std::string(8192,'b'));
            std::this_thread::sleep_for(20ms);
            if(test=="late-error"){
                assert(h.take(key)==DeltaStatus::ready);
                return Response{0,0,"timeout",{}};
            }
            if(test=="encode") {
                auto reject=[](const std::string&){return false;};
                assert(takeDelta("reply",key,{},reject)==DeltaStatus::stale);
            }else if(test!="gone")assert(h.take(key)==DeltaStatus::stale);
            return Fixture::finish(sink);
        };
        auto result=h.complete();
        bool failed=test=="timeout"||test=="late-error";
        assert(result.at("ok")==!failed);
        if(failed)assert(result.at("error")=="timeout");
    }
}
void windowEdges(){
    for(unsigned bytes:{2048u,2049u,8191u,8192u})for(bool split:{false,true}){
        Fixture h;
        h.stream=[&](const Sink& sink) {
            for(auto part:{"a","b","c","d"})h.text(sink,part);
            if(split)h.text(sink,"e");
            h.text(sink,std::string(bytes-(split?1:0),'z'));
            // A slow host can already have taken the regular 16 ms path.
            // Every other sub-threshold tail must have a usable timer.
            if(h.shown!=h.sent){
                assert(bytes<8192&&h.ticket);
                std::this_thread::sleep_for(20ms);
                assert(h.take(h.ticket)==DeltaStatus::ready);
                assert(h.take(h.ticket)==DeltaStatus::stale);
            }
            assert(h.shown==h.sent);
            return Fixture::finish(sink);
        };
        assert(h.complete().at("ok")==true);
    }
    Fixture h;
    bool fromUI=false;
    h.restricted=[&](std::string_view input) {
        if(fromUI) {
            // The 1024-byte overlap begins at the last byte of a four-byte
            // character. The complete character must remain in the window.
            assert(input.size()==8191+1027&&input.substr(0,4)=="🙂");
            assert(input.substr(input.size()-6)=="[stop]");
            return true;
        }
        return false;
    };
    h.stream=[&](const Sink& sink){
        h.text(sink,std::string(100,'a')+"🙂"+std::string(1020,'b'));
        for(auto part:{"x","y","z"})h.text(sink,part);
        h.text(sink,std::string(8191-6,'w')+"[stop]");
        if(h.shown!=h.sent){
            const auto before=h.shown;
            std::this_thread::sleep_for(20ms);
            fromUI=true;
            assert(h.take(h.ticket)==DeltaStatus::stale&&h.shown==before);
            fromUI=false;
        }
        // Screening a paused prefix must leave the worker in charge of the
        // complete response and the next fragment.
        h.text(sink," allowed");
        return Fixture::finish(sink);
    };
    assert(h.complete().at("ok")==true);
}
void stagedAndroid(){
    for(auto mode:{"claim","new-input","refused","encode","cancel","revoke","aborted","terminal"}) {
        Fixture h;
        const std::string test=mode;
        bool reject=false;
        h.restricted=[&](std::string_view){return reject;};
        auto commit=[](uint64_t key){
            return takeDelta("reply",key,{},{},DeltaPass::commit);
        };
        h.stream=[&](const Sink& sink){
            for(auto part:{"a","b","c","d"})h.text(sink,part);
            assert(h.shown=="abcd"&&!h.ticket);
            // A slow worker can take the normal 16 ms flush while encoding
            // this large fixture. Require a real pending span before staging.
            const std::string tail(4096,'z');
            for(int i=0;i<8&&!h.ticket;i++)h.text(sink,tail);
            const auto prior=h.shown;
            assert(h.ticket&&h.sent==prior+tail);
            std::this_thread::sleep_for(20ms);
            const auto key=h.ticket;
            auto forbidden=[](std::string_view){std::abort();return true;};
            auto skipped=[](const std::string&){std::abort();return true;};
            assert(takeDelta("reply",key,forbidden,skipped,DeltaPass::main)==DeltaStatus::background);
            assert(commit(key)==DeltaStatus::stale);
            std::string encoded;
            reject=test=="refused";
            const auto result=takeDelta("reply",key,h.restricted,[&](const std::string& data){
                encoded=data;
                return test!="encode";
            },DeltaPass::stage);
            reject=false;
            assert(commit(key+1)==DeltaStatus::stale);
            if(test=="refused"||test=="encode"){
                assert(result==DeltaStatus::stale&&commit(key)==DeltaStatus::stale);
                if(test=="refused")assert(encoded.empty());
            }else{
                assert(result==DeltaStatus::staged&&h.shown==prior);
                if(test=="new-input")h.text(sink,"new");
                if(test=="cancel")cancel("reply");
                if(test=="revoke"){
                    Json request={{"op","write"},{"record","prefs"},{"value",{{"tools",false}}},{"id","change"}};
                    assert(Json::parse(run(h,request.dump())).at("ok")==true);
                }
                if(test=="aborted")assert(!sink("data: {\n\n"));
                if(test=="terminal"){
                    auto response=Fixture::finish(sink);
                    assert(commit(key)==DeltaStatus::stale);
                    return response;
                }
                if(test=="claim"){
                    assert(commit(key)==DeltaStatus::ready);
                    h.emit(Json::parse(encoded));
                    assert(h.shown==h.sent);
                }
                assert(commit(key)==DeltaStatus::stale);
            }
            return Fixture::finish(sink);
        };
        auto result=h.complete();
        assert(commit(h.ticket)==DeltaStatus::stale);
        if(test=="aborted")assert(result.at("error")=="truncated");
        else if(test=="cancel")assert(result.at("error")=="cancelled");
        else if(test=="revoke")assert(result.at("error")=="consent");
        else assert(result.at("ok")==true);
    }
}
void rejectedRead(){
    Fixture h;
    h.stream=[&](const Sink& sink){
        h.burst(sink);
        assert(h.ticket&&!sink("data: {\n\n"));
        // Cleanup is deliberately slower than the UI wake.
        std::this_thread::sleep_for(20ms);
        assert(h.take(h.ticket)==DeltaStatus::stale);
        return Response{200,0,{},{}};
    };
    auto result=h.complete();
    assert(result.at("ok")==false&&result.at("error")=="truncated");
}
void excluded(){
    for(auto field:{"private","privateMode","temporary","research","researchPlan","currentOnly","noRecord","unknown"}) {
        Fixture h;
        const std::string name=field;
        if(name=="currentOnly")h.chat["messages"][0]["content"]="Use only what I wrote in this message.";
        else if(name=="noRecord")h.chat["messages"][0]["content"]="Do not remember this.";
        else if(name=="unknown")h.chat["privateMode"]=nullptr;
        else h.chat[name]=true;
        h.stream=[&](const Sink& sink){
            h.burst(sink);
            assert(h.offers==0);
            return Fixture::finish(sink);
        };
        assert(h.complete().at("ok")==true);
    }
}
void approvedMenu(Fixture& h) {
    const Json reader{{"id","reader"},{"name","Fixture reader"},{"provider","tavily"},
        {"baseURL","https://api.tavily.com"},{"keyless",true},{"apiKey",""}};
    const Json save{{"op","service.save"},{"id","setup"},{"value",reader}};
    const auto config=Json::parse(run(h,save.dump()));
    assert(config.at("ok")==true);
    const auto revision=config.at("value").at("revision");
    h.chat.update({{"approvedRevision",revision},{"tools",true},{"depth","high"},
                   {"searchId","reader"},{"readId","reader"}});
    auto preview=h.chat;
    preview.update({{"op","context.preview"},{"id","preview"},{"revision",revision}});
    const auto result=Json::parse(run(h,preview.dump()));
    assert(result.at("ok")==true);
    h.chat["approvedContext"]=result.at("value");
    h.chat["capabilityRevision"]=result.at("value").at("toolScope").at("capabilityRevision");
}
void stopDuringAuthorization() {
    Fixture h;
    approvedMenu(h);
    bool stopped=false;
    h.onConfigRead=[&] {
        // Stop can run independently while the worker reads protected settings
        // after publishing "request". No request should reach the transport.
        if(h.events.empty()||h.events.back().at("event")!="step"||
           h.events.back().at("value")!="request")return;
        cancel("reply");
        stopped=true;
    };
    const auto result=Json::parse(run(h,h.chat.dump()));
    assert(stopped&&h.rounds==0&&result.at("error")=="cancelled");
    assert(h.shown.empty()&&h.offers==0);
}

// A permission to look up notes has not, by itself, disclosed any personal
// text to the model. A short burst can still paint during a network pause.
void pendingLookup() {
    for(const std::string mode:{"idle","write","staged","off","cancel","appearance"}) {
        Fixture h;
        const auto version=Json::parse(h.records.at("services")).at("services").at(0).at("routeVersion");
        Json prefs={{"model","model"},{"modelVersion",version},{"notes",true},
                    {"noteRoute",{{"id","model"},{"version",version}}}};
        h.records["data-prefs"]=prefs.dump();
        const auto note=Json{{"id","example"},{"updated",100},{"text","Library reading room on Tuesdays"}};
        const Json save{{"op","write"},{"record","memory"},{"value",Json::array({note})},
                        {"withRevision",true},{"id","new-note"}};
        const auto revision=Json::parse(run(h,save.dump())).at("value").at("revision");
        h.chat.update({{"noteLookup",{{"owner","room"},{"version",version}}},
                       {"memories",Json::array({note})},{"memoryRevision",revision}});
        auto preview=h.chat;
        preview.update({{"op","context.preview"},{"id","preview"},{"revision",h.chat.at("approvedRevision")},
                        {"checkNoteUse",true}});
        auto decision=Json::parse(run(h,preview.dump())).at("value");
        assert(decision.at("usesNotes")==false&&decision.at("toolScope").at("noteLookup")==true);
        decision.erase("usesNotes");
        h.chat.update({{"approvedContext",decision},{"lookupConsent","saved"},
                       {"capabilityRevision",decision.at("toolScope").at("capabilityRevision")}});
        const bool accept=mode=="idle"||mode=="appearance";
        if(mode=="staged")h.restricted=[](std::string_view){return false;};
        h.stream=[&](const Sink& sink) {
            h.paused(sink);
            if(mode=="staged") {
                const auto status=takeDelta("reply",h.ticket,h.restricted,[](const auto&){return true;},DeltaPass::stage);
                assert(status==DeltaStatus::staged);
            }
            if(mode=="write"||mode=="staged")assert(Json::parse(run(h,save.dump())).at("ok")==true);
            if(mode=="off"||mode=="appearance") {
                if(mode=="off")prefs["notes"]=false;
                else prefs["theme"]="dark";
                const Json edit{{"op","write"},{"record","prefs"},{"value",prefs},{"id","prefs-edit"}};
                assert(Json::parse(run(h,edit.dump())).at("ok")==true);
            }
            if(mode=="cancel")cancel("reply");
            if(mode=="staged")assert(takeDelta("reply",h.ticket,{},{},DeltaPass::commit)==DeltaStatus::stale);
            else assert(h.take(h.ticket)==(accept?DeltaStatus::ready:DeltaStatus::stale));
            assert((h.shown==h.sent)==accept);
            if(accept)return Fixture::finish(sink);
            assert(!sink(": end\n\n"));
            return Response{200,0,{},{}};
        };
        const auto result=h.complete();
        assert(result.at("ok")==accept&&h.rounds==1);
        if(accept)assert(!result.at("value").at("info").contains("lookupNotes"));
    }
}

void quietStreamRevocation() {
    for(const std::string mode:{"heartbeat","partial","appearance"}) {
        Fixture h;
        approvedMenu(h);
        h.stream=[&](const Sink& sink) {
            assert(sink(": waiting\r\n\r\n"));
            assert(h.events.back().at("event")=="responseData");
            if(mode=="partial")assert(sink("data: {"));
            const Json prefs=mode=="appearance"?Json{{"theme","dark"}}:Json{{"tools",false}};
            const Json change{{"id","change"},{"op","write"},{"record","prefs"},{"value",prefs}};
            assert(Json::parse(run(h,change.dump())).at("ok")==true);
            if(mode!="appearance") {
                // Either read can otherwise leave the SDK waiting indefinitely
                // for visible text or the next complete frame.
                assert(!sink(mode=="partial"?"\"choices\":[":": waiting\n\n"));
                assert(!sink("data: [DONE]\n\n"));
            } else {
                for(int i=0;i<100;++i)assert(sink(": waiting\n\n"));
                h.text(sink,"  晚上 👩🏽‍💻 e\u0301",true);
                assert(h.shown==h.sent);
                assert(sink("data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n"));
                assert(sink("data: {\"choices\":[],\"usage\":{\"total_tokens\":382}}\n\n"));
                assert(sink("data: [DONE]\n\n"));
            }
            return Response{200,0,{},{}};
        };
        const auto result=h.complete();
        int observed=0;
        for(const auto& event:h.events) {
            if(event.at("event")=="prepared")assert(event.at("value").at("toolCount")==4);
            if(event.at("event")=="responseData")++observed;
            assert(event.at("event")!="responseDataMore");
        }
        assert(observed==1&&h.rounds==1);
        if(mode=="appearance")assert(result.at("value").at("info").at("usage").at("totalTokens")==382);
        else {
            assert(h.shown.empty()&&!h.ticket&&result.at("error")=="consent");
            const auto replay=Json::parse(run(h,h.chat.dump()));
            assert(replay.at("error")=="consent"&&h.rounds==1);
        }
    }
}
void cancellation(){
    for(auto kind:{"before","during","settings"}) {
        Fixture h;
        const std::string mode=kind;
        h.stream=[&](const Sink& sink){
            h.paused(sink);
            if(mode=="before")cancel("reply");
            if(mode=="settings") {
                Json prefs={{"id","change"},{"op","write"},{"record","prefs"},{"value",{{"tools",false}}}};
                assert(Json::parse(run(h,prefs.dump())).at("ok")==true);
            }
            bool prepared=false;
            auto result=takeDelta("reply",h.ticket,{},[&](const std::string&){
                prepared=true;cancel("reply");return true;
            });
            assert(result==DeltaStatus::stale&&prepared==(mode=="during"));
            return Fixture::finish(sink);
        };
        auto result=h.complete();
        assert(result.at("ok")==false&&result.at("error")== (mode=="settings"?"consent":"cancelled"));
    }
}
void screened(){
    for(bool reject:{false,true}) {
        Fixture h;
        bool ui=false,checked=false;
        h.restricted=[&](std::string_view input) {
            if(ui) {
                assert(input.size()<=9218&&input.size()>=1024);
                assert((static_cast<unsigned char>(input[0])&0xc0)!=0x80);
                checked=true;
            }
            return reject&&input.find("[blocked]")!=input.npos;
        };
        h.stream=[&](const Sink& sink){
            h.text(sink,std::string(100,'a')+"🙂"+std::string(1010,'b'));
            for(auto part:{"x","y","[blo","cked]"})h.text(sink,part);
            assert(h.ticket);
            std::this_thread::sleep_for(20ms);
            assert(takeDelta("reply",h.ticket,{},[](const std::string&){return true;})==DeltaStatus::stale);
            ui=true;
            assert(h.take(h.ticket)==(reject?DeltaStatus::stale:DeltaStatus::ready));
            ui=false;
            assert(checked);
            return Fixture::finish(sink);
        };
        auto result=h.complete();
        assert(result.at("ok")==!reject);
        if(reject)assert(result.at("error")=="restricted_reply"&&h.shown.find("[blocked]")==std::string::npos);
    }
}
void slowConsumer(){
    Fixture h;
    std::promise<void> waiting,release;
    auto unblock=release.get_future();
    std::future<DeltaStatus> pending;
    h.stream=[&](const Sink& sink){
        h.paused(sink);
        const auto key=h.ticket;
        pending=std::async(std::launch::async,[&,key]{
            return takeDelta("reply",key,{},[&](const std::string&){
                waiting.set_value();
                assert(unblock.wait_for(3s)==std::future_status::ready);
                return true;
            });
        });
        assert(waiting.get_future().wait_for(3s)==std::future_status::ready);
        h.text(sink,"last");
        return Fixture::finish(sink);
    };
    assert(h.complete().at("ok")==true);
    release.set_value();
    assert(pending.get()==DeltaStatus::stale);
}
void tool(){
    Fixture h;
    h.chat["tools"]=true;h.chat["depth"]="high";
    uint64_t previous=0;
    h.stream=[&](const Sink& sink) {
        h.burst(sink);
        if(h.rounds==1){
            previous=h.ticket;
            assert(previous);
            assert(sink(R"(data: {"choices":[{"delta":{"tool_calls":[{"id":"c1","index":0,"type":"function","function":{"name":"calculate","arguments":"{\"expression\":\"6*7\"}"}}]}}]})" "\n\n"));
            assert(sink("data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"tool_calls\"}]}\n\ndata: [DONE]\n\n"));
            assert(h.shown==h.sent);
            return Response{200,0,{},{}};
        }
        assert(h.rounds==2&&h.ticket!=previous);
        std::this_thread::sleep_for(20ms);
        assert(h.take(previous)==DeltaStatus::stale);
        assert(h.take(h.ticket)==DeltaStatus::ready);
        return Fixture::finish(sink);
    };
    auto result=h.complete();
    assert(h.rounds==2&&result.at("ok")==true&&result.at("value").at("info").at("calls")==1);
}
} // namespace
int main(){
    releaseAndReuse();
    terminalAndFallback();
    windowEdges();
    stagedAndroid();
    rejectedRead();
    excluded();
    cancellation();
    stopDuringAuthorization();
    quietStreamRevocation();
    pendingLookup();
    screened();
    slowConsumer();
    tool();
    std::cout<<"Deferred stream checks passed for UI ordering, cancellation, privacy and tool handoffs.\n";
}
