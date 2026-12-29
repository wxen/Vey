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
    Bytes read(const std::string& key)override{return records[key];}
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
            h.text(sink,std::string(4096,'z'));
            assert(h.ticket);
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
                assert(result==DeltaStatus::staged&&h.shown=="abcd");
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
    screened();
    slowConsumer();
    tool();
    std::cout<<"Deferred stream checks passed for UI ordering, cancellation, privacy and tool handoffs.\n";
}
