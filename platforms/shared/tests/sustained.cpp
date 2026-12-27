// SPDX-License-Identifier: MIT
// Exercise the real coordinator and codecs against in-memory, synthetic hosts.
// No socket, model credential, file picker or application process is involved.
#include "../native/engine.h"
#include <algorithm>
#include <cassert>
#include <iostream>
#include <map>
#include <stdexcept>

using namespace vey::client;
namespace {
const std::string root="https://api.anthropic.com/v1",flash="https://api.deepseek.com";
struct Script final : Host {
    std::map<std::string,Bytes> records;
    std::vector<Json> events;
    std::vector<Request> requests;
    std::function<Response(const Request&,const Sink&)> next;
    std::function<void(const Json&)> onEvent;
    int serial=0,version=0;
    bool approve=false;
    Json prefs;
    Bytes read(const std::string& name) override{return records[name];}
    void write(const std::string& name,const Bytes& data) override{records[name]=data;}
    void erase(const std::string& name) override{records.erase(name);}
    void emit(const Json& event) override {
        assert(event.dump().find("opaque-fixture")==std::string::npos);
        events.push_back(event);
        if(onEvent)onEvent(event);
        if(event.at("event")=="permission")assert(answer(event.at("id"),event.at("value").at("challenge"),approve));
    }
    Response request(const Request& req,const Sink& sink,const std::atomic_bool& cancelled) override {
        assert(!cancelled&&next);
        requests.push_back(req);
        return next(req,sink);
    }
    Json call(Json q,std::string expected="") {
        q["id"]="script-"+std::to_string(++serial);
        const auto result=Json::parse(run(*this,q.dump()));
        assert(result.dump().find("opaque-fixture")==std::string::npos);
        if(result.value("error","")!=expected) {
            std::cerr<<"Expected "<<expected<<" for "<<q.at("op")<<", got "<<result.value("error","success")<<std::endl;
            std::abort();
        }
        return result.value("value",Json());
    }
    void update() {call({{"op","write"},{"record","prefs"},{"value",prefs}});}
    void service(const std::string& type="deepseek",const std::string& address=flash,
                 const std::string& model="deepseek-v4-flash",bool stream=false,int window=0,bool proxy=false) {
        if(proxy)call({{"op","proxy.save"},{"value",{{"id","relay"},{"name","Relay"},
            {"url","https://fixture:changed@127.0.0.1:8081"}}}});
        const auto cfg=call({{"op","service.save"},{"value",{{"id","main"},{"provider",type},{"name","Synthetic"},
            {"baseURL",address},{"apiKey","fixture-placeholder"},{"model",model},{"stream",stream},
            {"contextWindow",window},{"proxyId",proxy?"relay":""},{"fallback",proxy}}}});
        version=cfg.at("revision");
        prefs={{"model","main"},{"modelVersion",cfg.at("services")[0].at("routeVersion")},
               {"sustainedTokens",32768},{"sustainedMinutes",60},{"sustainedRounds",32}};
        update();
    }
    Json preview() const {
        Json q={{"op","context.preview"},{"serviceId","main"},{"revision",version},{"tools",true},
                {"depth","auto"},{"budget",16384},{"incremental",true},
                {"messages",Json::array({{{"role","user"},{"content","Calculate the sum."}}})}};
        for(auto key:{"sustainedTokens","sustainedMinutes","sustainedRounds","disabledChatTools","mcpId"})
            if(prefs.contains(key))q[key]=prefs.at(key);
        return q;
    }
    Json ready(Json q=Json()) {
        if(q.is_null())q=preview();
        auto context=call(q);
        q.update({{"op","chat"},{"approvedRevision",version},{"approvedService","main"},
            {"sourceService","main"},{"approvedContext",context},
            {"capabilityRevision",context.at("toolScope").at("capabilityRevision")}});
        return q;
    }
    int count(const char* name) const {
        return static_cast<int>(std::count_if(events.begin(),events.end(),[&](const Json& e){return e.at("event")==name;}));
    }
    std::string delta() const {
        std::string result;
        for(const auto& event:events)if(event.at("event")=="delta")result+=event.at("value").get<std::string>();
        return result;
    }
};
Response deliver(const Sink& sink,const Json& body) {
    sink(body.dump());
    return {200,0,{},{}};
}
Json arithmetic(int turn,int output=7) {
    Json fn{{"name","calculate"},{"arguments",Json{{"expression",std::to_string(turn)+"+1"}}.dump()}};
    Json call{{"type","function"},{"id","calc"+std::to_string(turn)},{"function",fn}};
    Json msg{{"role","assistant"},{"content",""},{"tool_calls",Json::array({call})}};
    Json result{{"choices",Json::array({{{"message",msg},{"finish_reason","tool_calls"}}})}};
    if(output>=0)result["usage"]={{"completion_tokens",output},{"prompt_tokens",17}};
    return result;
}
Json done(int output=3) {
    Json result{{"choices",Json::array({{{"message",{{"role","assistant"},{"content","Complete."}}},{"finish_reason","stop"}}})}};
    if(output>=0)result["usage"]={{"completion_tokens",output},{"prompt_tokens",11}};
    return result;
}
Json content(const std::string& text) {return {{"type","text"},{"text",text}};}
Json message(const std::string& reason,Json blocks,int output,const std::string& token="") {
    Json result{{"type","message"},{"role","assistant"},{"content",std::move(blocks)},{"stop_reason",reason}};
    if(output>=0)result["usage"]={{"input_tokens",21},{"output_tokens",output}};
    if(!token.empty())result["stop_details"]={{"type",reason},{"resumption",{{"type","available"},{"token",token}}}};
    return result;
}
Response streamMessage(const Sink& sink,const Json& reply) {
    auto send=[&](Json row) {
        const auto s="data: "+row.dump()+"\n\n";
        for(size_t i=0;i<s.size();i+=17)if(!sink(std::string_view(s).substr(i,17)))break;
    };
    send({{"type","message_start"},{"message",{{"type","message"},{"role","assistant"},
        {"content",Json::array()},{"usage",{{"input_tokens",21},{"output_tokens",1}}}}}});
    int index=0;
    for(const auto& block:reply.at("content")) {
        send({{"type","content_block_start"},{"index",index},{"content_block",block}});
        send({{"type","content_block_stop"},{"index",index++}});
    }
    Json change{{"stop_reason",reply.at("stop_reason")}};
    if(reply.contains("stop_details"))change["stop_details"]=reply.at("stop_details");
    Json terminal{{"type","message_delta"},{"delta",change}};
    if(reply.contains("usage"))terminal["usage"]=reply.at("usage");
    send(terminal);
    send({{"type","message_stop"}});
    return {200,0,{},{}};
}
void budgets() {
    for(int total:{32768,65536,131072,262144}) {
        Script m;m.service();
        m.prefs["sustainedTokens"]=total;
        m.update();
        auto q=m.ready();
        assert(q.at("approvedContext").at("reserve")==std::min(total,65536));
        int n=0;
        m.next=[&](const Request& req,const Sink& sink) {
            auto body=Json::parse(req.body);
            assert(req.modelRequest&&req.timeoutMillis>300000&&req.timeoutMillis<=3600000);
            assert(body.at("max_tokens")==std::min(total-7*n,65536));
            assert(!body.contains("sustainedTokens")&&!body.contains("sustainedMinutes"));
            ++n;
            return deliver(sink,n<=8?arithmetic(n):done());
        };
        auto result=m.call(q);
        assert(n==9&&result.at("text")=="Complete."&&result.at("info").at("calls")==8);
        assert(result.at("info").at("usage").at("outputTokens")==59);
        assert(result.at("info").at("usageByRound").size()==9);
    }
    for(int output:{-1,0,32768,32770}) {
        Script m;m.service();
        auto q=m.ready();
        m.next=[&](const Request&,const Sink& sink){return deliver(sink,arithmetic(1,output));};
        m.call(q,output==32768?"sustained_limit":"sustained_usage");
        assert(m.requests.size()==1&&m.count("tool")==0);
    }
    Script m;m.service();
    auto q=m.ready();
    m.next=[](const Request&,const Sink& sink){return deliver(sink,done(-1));};
    assert(m.call(q).at("text")=="Complete."&&m.requests.size()==1);
    m.prefs["sustainedRounds"]=1;m.update();
    auto shortRun=m.ready();
    int turn=0;
    m.next=[&](const Request& req,const Sink& sink) {
        if(++turn==2)assert(!Json::parse(req.body).contains("tools"));
        return deliver(sink,arithmetic(turn));
    };
    m.call(shortRun,"sustained_limit");
    assert(turn==2&&m.count("tool")==1);
    std::cout<<"Sustained token, usage, round and no-forced-continuation controls passed.\n";
}
void googleUsage() {
    // One small receipt and one full request leave a visible reduction in
    // the final wire cap. Repeating an SSE receipt must not debit it again.
    for(bool streaming:{false,true}) {
        Script m;m.service("google","https://generativelanguage.googleapis.com/v1beta",
                           "gemini-2.5-flash",streaming,131072);
        m.prefs["sustainedRounds"]=2;m.update();
        auto q=m.ready();
        int n=0;
        m.next=[&](const Request& req,const Sink& sink) {
            const auto body=Json::parse(req.body);
            const int step=n++;
            assert(step<3&&body.contains("tools")== (step<2));
            assert(body.at("generationConfig").at("maxOutputTokens")== (step<2?16384:16384-24));
            if(step) {
                const auto& result=body.at("contents").back().at("parts").front().at("functionResponse");
                assert(result.at("name")=="calculate"&&result.at("response").dump().find(step==1?"42":"43")!=std::string::npos);
            }
            Json part;
            if(step<2)part["functionCall"]={{"name","calculate"},{"args",{{"expression",step?"42+1":"6*7"}}}};
            else part["text"]="43.";
            const int candidates=step<2?5:3,thoughts=step==0?19:step==1?16384-5:0;
            Json usage{{"promptTokenCount",21},{"candidatesTokenCount",candidates},{"thoughtsTokenCount",thoughts},
                       {"totalTokenCount",21+candidates+thoughts}};
            Json candidate{{"finishReason","STOP"},{"content",{{"role","model"},{"parts",Json::array({part})}}}};
            Json reply{{"candidates",Json::array({candidate})},{"usageMetadata",usage}};
            if(!streaming)return deliver(sink,reply);
            sink("data: "+reply.dump()+"\n\n");
            sink("data: "+Json{{"usageMetadata",usage}}.dump()+"\n\n");
            return Response{200,0,{},{}};
        };
        auto result=m.call(q);
        const auto& info=result.at("info");
        const auto& receipts=info.at("usageByRound");
        assert(n==3&&m.count("tool")==2&&result.at("text")=="43.");
        assert(receipts.size()==3&&receipts[0].at("outputTokens")==24&&receipts[0].at("reasoningTokens")==19);
        assert(info.at("usage").at("outputTokens")==24+16384+3);
    }
}
void pauses() {
    for(bool streaming:{false,true}) {
        Script m;m.service("anthropic",root,"claude-sonnet-5-6",streaming);
        auto q=m.ready();
        int turn=0;
        Json stable;
        m.next=[&](const Request& req,const Sink& sink) {
            ++turn;
            const auto body=Json::parse(req.body);
            assert(req.timeoutMillis>900000&&req.modelRequest);
            assert(body.at("server_timeout_minutes")==15&&body.at("resumption").at("type")=="enabled");
            assert(body.at("max_tokens")==32768-10*(turn-1));
            if(turn==1)stable=body.at("tools");
            else assert(stable==body.at("tools"));
            Json reply;
            if(turn<=2) {
                if(turn==2)assert(body.at("resumption").at("token")=="opaque-fixture-1");
                reply=message(turn==1?"pause_turn":"server_timeout",
                    turn==1?Json::array({content("First ")}):Json::array(),10,"opaque-fixture-"+std::to_string(turn));
            } else {
                assert(body.at("resumption").at("token")=="opaque-fixture-2");
                reply=message("end_turn",Json::array({content("答案。")}),10);
            }
            return streaming?streamMessage(sink,reply):deliver(sink,reply);
        };
        const auto result=m.call(q);
        assert(turn==3&&result.at("text")=="First 答案。"&&m.delta()=="First 答案。");
        assert(result.at("info").at("usage").at("outputTokens")==30&&result.at("info").at("usageByRound").size()==3);
        assert(m.count("reset")==0);
    }
    std::cout<<"Buffered and chunked Messages pauses, text and per-exchange usage passed.\n";
}
void fixedCapMessages() {
    // At exactly half, a small pause can retire future actions but cannot
    // change the original Messages prefix. Above half, start without tools.
    for(int cap:{16384,20000}) {
        Script m;m.service("anthropic",root,"claude-sonnet-5-6");
        auto services=Json::parse(m.records["services"]);
        services["services"][0]["params"]={{"max_tokens",cap}};
        m.records["services"]=services.dump();
        auto q=m.ready();
        const bool offered=cap==16384;
        int n=0;
        Json system,menu;
        m.next=[&](const Request& req,const Sink& sink) {
            const auto body=Json::parse(req.body);
            assert(body.at("max_tokens")==cap&&body.contains("tools")==offered);
            if(++n==1) {
                system=body.at("system");
                menu=body.value("tools",Json::array());
                assert((system.dump().find("local_time")!=std::string::npos)==offered);
                return deliver(sink,message("pause_turn",Json::array({content("First ")}),6,"opaque-fixture-pause"));
            }
            assert(n==2&&body.at("resumption").at("token")=="opaque-fixture-pause");
            assert(body.at("system")==system&&body.value("tools",Json::array())==menu);
            return deliver(sink,message("end_turn",Json::array({content("answer.")}),3));
        };
        auto result=m.call(q);
        assert(n==2&&result.at("text")=="First answer."&&m.count("tool")==0);
        assert(result.at("info").at("toolCount")==menu.size());
    }
}
void fragmentedStreams() {
    for(const std::string separator:{"\r","\n","\r\n"})for(size_t width:{1,7,17,4095,4096,16384}) {
        Script m;m.service("deepseek",flash,"deepseek-flash",true);
        auto q=m.ready();
        const auto frame=[&](const std::string& value,bool done){
            Json choice{{"index",0},{"delta",{{"content",value}}}};
            if(done)choice["finish_reason"]="stop";
            return "data: "+Json{{"choices",Json::array({choice})}}.dump()+separator+separator;
        };
        const std::string first="海辺の café 🪁";
        const auto start=":"+std::string(4090,'a')+separator+separator+frame(first,false);
        const auto boundary=start.size()-(separator=="\r\n"?1:0);
        const auto wire=start+frame(" complete.",true)+
            R"(data: {"choices":[],"usage":{"completion_tokens":103,"prompt_tokens":46}})";
        size_t reads=0,printedAt=0;
        m.onEvent=[&](const Json& event) {
            if(event.at("event")=="delta"&&!printedAt)printedAt=reads;
        };
        m.next=[&](const Request&,const Sink& sink) {
            for(size_t i=0;i<wire.size();i+=width) {
                ++reads;
                assert(sink(std::string_view(wire).substr(i,width)));
            }
            return Response{200,0,{},{}};
        };
        const auto result=m.call(q);
        assert(printedAt==(boundary+width-1)/width);
        assert(m.delta()==first+" complete."&&result.at("text")==m.delta());
        assert(result.at("info").at("usage").at("outputTokens")==103);
    }
    for(const std::string mode:{"context","cancel","broken"}) {
        Script m;m.service("deepseek",flash,"deepseek-flash",true);
        auto q=m.ready();
        m.next=[&](const Request& req,const Sink& sink) {
            const std::string wire=mode=="context"?R"(data: {"error":{"code":"context_length_exceeded"}})":"data: {";
            for(auto byte:wire)assert(sink(std::string_view(&byte,1)));
            if(mode=="cancel")cancel(req.id);
            return Response{200,0,{},{}};
        };
        m.call(q,mode=="context"?"provider_context":mode=="cancel"?"cancelled":"truncated");
        assert(m.delta().empty()&&m.count("tool")==0&&m.requests.size()==1);
    }
    std::cout<<"Fragmented UTF-8, immediate first event, trailing usage, cancellation and EOF errors passed.\n";
}
void combinedCeilings() {
    // A synthetic usage report exercises all four maxima in one exchange.
    // Keep the actual wire and local memory small enough for a normal CI run.
    Script m;m.service("anthropic",root,"claude-sonnet-5-6",true,1000000);
    m.prefs["sustainedTokens"]=262144;m.prefs["sustainedRounds"]=64;
    m.prefs["sustainedMinutes"]=120;m.update();
    auto query=m.preview();query["budget"]=131072;
    auto q=m.ready(query);
    Json firstTools;
    int count=0;
    m.next=[&](const Request& req,const Sink& sink) {
        const auto body=Json::parse(req.body);
        int i=count++;
        assert(i<=72&&req.modelRequest&&req.timeoutMillis>3600000&&req.timeoutMillis<=7200000);
        assert(body.at("max_tokens")==std::min(65536,262144-3600*i));
        if(!i) firstTools=body.at("tools");
        assert(!firstTools.empty()&&firstTools==body.at("tools"));
        const auto ticket=body.at("resumption").value("token","");
        if(i>=1&&i<=8)assert(ticket=="opaque-fixture-step-"+std::to_string(i-1));
        else assert(ticket.empty());
        if(i<8)return streamMessage(sink,message("pause_turn",Json::array({content(".")}),3600,
                                                  "opaque-fixture-step-"+std::to_string(i)));
        if(i>8) {
            const auto& results=body.at("messages").back().at("content");
            assert(results.size()==2);
            for(int offset=0;offset<2;++offset) {
                const auto index=(i-9)*2+offset;
                assert(results[offset].at("tool_use_id")=="math-"+std::to_string(index));
                assert(results[offset].at("content").dump().find(std::to_string(1000+index))!=std::string::npos);
            }
        }
        if(i==72)return streamMessage(sink,message("end_turn",Json::array({content("Finished.")}),2944));
        auto ops=Json::array();
        for(int offset=0;offset<2;++offset) {
            const auto index=(i-8)*2+offset;
            ops.push_back({{"type","tool_use"},{"name","calculate"},{"id","math-"+std::to_string(index)},
                           {"input",{{"expression","1000+"+std::to_string(index)}}}});
        }
        return streamMessage(sink,message("tool_use",ops,3600));
    };
    auto result=m.call(q);
    auto& info=result.at("info");
    assert(count==73&&info.at("rounds")==73&&info.at("calls")==128&&m.count("tool")==128);
    assert(info.at("usageByRound").size()==73&&info.at("usage").at("outputTokens")==262144);
    assert(result.at("text")=="Finished.");
    std::cout<<"Combined Messages ceiling: 8 resumptions, 64 batches, 128 tools, 73 receipts and exact exhaustion passed.\n";
}
void orderedResponses() {
    Script m;
    m.service("openai-responses","https://api.openai.com/v1","gpt-5.4",false,1000000);
    m.prefs["sustainedRounds"]=1;
    m.update();
    auto q=m.ready();
    int step=0;
    Json prefix,menu;
    m.next=[&](const Request& req,const Sink& sink){
        const auto body=Json::parse(req.body);
        assert(req.modelRequest && !body.at("store").get<bool>() && !body.contains("previous_response_id"));
        auto msg=[](const std::string& value,const std::string& phase) {
            return Json{{"type","message"},{"role","assistant"},{"phase",phase},{"content",
                Json::array({{{"type","output_text"},{"text",value}}})}};
        };
        Json items=Json::array();
        if(!step++) {
            prefix=body.at("instructions");
            menu=body.at("tools");
            assert(body.at("max_output_tokens")==32768&&!menu.empty()&&!body.contains("tool_choice"));
            items.push_back(msg("Checking. ","commentary"));
            items.push_back({{"id","item1"},{"type","reasoning"},{"encrypted_content","opaque-fixture"}});
            items.push_back({{"type","function_call"},{"name","calculate"},{"call_id","total"},
                {"arguments",Json{{"expression","6*7"}}.dump()},{"status","completed"}});
            items.push_back(msg("One total.","commentary"));
        } else {
            assert(step==2&&prefix==body.at("instructions")&&body.at("max_output_tokens")==32728);
            assert(body.at("tools")==menu&&body.at("tool_choice")=="none");
            const auto& in=body.at("input");
            assert(in.size()==6&&in[1].at("content")=="Checking. "&&in[2].at("encrypted_content")=="opaque-fixture"&&
                in[3].at("call_id")=="total"&&in[4].at("phase")=="commentary"&&
                in[5].at("type")=="function_call_output"&&in[5].dump().find("42")!=std::string::npos);
            items.push_back(msg("42.","final_answer"));
        }
        return deliver(sink,{{"status","completed"},{"output",items},{"usage",{{"input_tokens",38},{"output_tokens",40}}}});
    };
    assert(m.call(q).at("text")=="42."&&step==2&&m.delta()=="Checking. One total.42.");
    std::cout<<"Ordered Responses history, shrinking allowance and final delivery passed.\n";
}
void resumedTools() {
    for(bool streaming:{false,true}) {
        Script m;m.service("anthropic",root,"claude-sonnet-5-6",streaming);
        m.prefs["sustainedRounds"]=1;m.update();
        auto q=m.ready();
        int step=0;
        Json tools;
        m.next=[&](const Request& req,const Sink& sink) {
            const auto body=Json::parse(req.body);
            if(++step==1)tools=body.at("tools");
            assert(tools==body.at("tools")&&body.at("max_tokens")==32768-6*(step-1));
            Json out;
            if(step==1)out=message("pause_turn",Json::array({content("Part one. ")}),6,"opaque-fixture-token");
            else if(step==2) {
                assert(body.at("resumption").at("token")=="opaque-fixture-token");
                Json op{{"type","tool_use"},{"id","arithmetic"},{"name","calculate"},{"input",{{"expression","6*7"}}}};
                out=message("tool_use",Json::array({content("Part two."),op}),6);
            } else {
                assert(step==3&&body.at("resumption").size()==1);
                assert(req.body.find("opaque-fixture-token")==std::string::npos);
                assert(req.body.find("Part one.")!=std::string::npos&&req.body.find("Part two.")!=std::string::npos);
                assert(req.body.find("tool_result")!=std::string::npos&&req.body.find("42")!=std::string::npos);
                out=message("end_turn",Json::array({content("Final answer.")}),6);
            }
            return streaming?streamMessage(sink,out):deliver(sink,out);
        };
        auto result=m.call(q);
        assert(result.at("text")=="Final answer."&&m.delta()=="Part one. Part two.Final answer.");
        assert(result.at("info").at("usage").at("outputTokens")==18&&step==3&&m.count("tool")==1&&m.count("reset")==1);
    }
    {
        // An incomplete prefix can be replayed during continuation. The
        // codec owns that prefix and the renderer must see it only once.
        Script m;m.service("anthropic",root,"claude-opus-5");
        auto q=m.ready();
        int n=0;
        m.next=[&](const Request&,const Sink& sink) {
            if(++n==1) {
                auto out=message("max_tokens",Json::array({content("A ")}),15,"opaque-fixture-replay");
                out["incomplete_content"]=Json::array({{{"type","incomplete_text"},{"text","re"}}});
                return deliver(sink,out);
            }
            return deliver(sink,message("end_turn",Json::array({content("reply.")}),7));
        };
        assert(m.call(q).at("text")=="A reply."&&m.delta()=="A reply."&&n==2);
    }
    std::cout<<"Messages pause to tool result, terminal settings and exact replay handling passed.\n";
}
void stopCases() {
    // An opening output estimate cannot authorize a second request or a
    // complete tool batch when the terminal frame has no usable receipt.
    for(bool resume:{false,true})for(bool malformed:{false,true}) {
        Script m;m.service("anthropic",root,"claude-sonnet-5-6",true);
        auto q=m.ready();
        int n=0;
        m.next=[&](const Request&,const Sink& sink) {
            if(++n!=1)return Response{0,0,"network",{}};
            Json op{{"type","tool_use"},{"name","calculate"},{"id","metered"},{"input",{{"expression","6*7"}}}};
            Json out=resume?message("max_tokens",Json::array({content("Started.")}),-1,"opaque-fixture-next"):
                            message("tool_use",Json::array({op}),-1);
            if(malformed)out["usage"]={{"output_tokens",-1}};
            return streamMessage(sink,out);
        };
        m.call(q,"sustained_usage");
        assert(n==1&&m.count("tool")==0);
    }
    for(const std::string mode:{"normal","no-token","missing","zero","request-failed","cancelled",
            "revoked","exhausted","too-large","tool-too-large","repeated","resume-cap","refusal"}) {
        Script m;m.service("anthropic",root,"claude-opus-5");
        if(mode=="normal"){m.prefs["sustainedTokens"]=0;m.update();}
        auto q=m.ready();
        int n=0;
        m.next=[&](const Request& req,const Sink& sink) {
            ++n;
            assert(req.modelRequest&&req.body.find("sustainedRounds")==std::string::npos);
            if(mode=="normal") {
                assert(req.timeoutMillis==0&&req.body.find("resumption")==std::string::npos);
            }
            if(mode=="request-failed")return Response{0,0,"network",{}};
            if(mode=="cancelled")cancel(req.id);
            if(mode=="revoked") {m.prefs["sustainedTokens"]=0;m.update();}
            std::string token=mode=="no-token"?"":"opaque-fixture-"+std::to_string(mode=="repeated"?0:n);
            Json blocks=Json::array({content("Visible.")});
            if(mode=="too-large"||mode=="tool-too-large")
                blocks.push_back({{"type","thinking"},{"thinking",std::string(19000,'a')},{"signature","opaque-fixture-sig"}});
            if(mode=="tool-too-large") {
                blocks.push_back({{"type","tool_use"},{"name","calculate"},{"id","a"},{"input",{{"expression","6*7"}}}});
                return deliver(sink,message("tool_use",blocks,2));
            }
            return deliver(sink,message(mode=="refusal"?"refusal":"max_tokens",blocks,
                mode=="missing"?-1:mode=="zero"?0:mode=="exhausted"?32768:2,token));
        };
        const std::string expected=mode=="missing"||mode=="zero"?"sustained_usage":
            mode=="exhausted"||mode=="resume-cap"?"sustained_limit":
            mode=="too-large"||mode=="tool-too-large"?"context":mode=="cancelled"?"cancelled":
            mode=="refusal"?"model_refused":mode=="revoked"?"consent":mode=="request-failed"?"network":"output_limit";
        m.call(q,expected);
        assert(m.count("tool")==0&&n==(mode=="repeated"?2:mode=="resume-cap"?9:1));
    }
    for(bool complete:{true,false}) {
        Script m;m.service("anthropic","https://gateway.invalid/v1","claude-opus-5");
        auto q=m.ready();
        int n=0;
        m.next=[&](const Request& req,const Sink& sink) {
            const auto body=Json::parse(req.body);
            assert(!body.contains("resumption")&&!body.contains("server_timeout_minutes")&&!req.headers.contains("anthropic-beta"));
            assert(body.at("max_tokens")==8192);
            if(++n==1)return deliver(sink,message(complete?"pause_turn":"max_tokens",Json::array({content("One ")}),10,
                "opaque-fixture-untrusted"));
            assert(body.at("messages").back().at("role")=="assistant"&&req.body.find("opaque-fixture")==std::string::npos);
            return deliver(sink,message("end_turn",Json::array({content("two.")}),10));
        };
        if(complete)assert(m.call(q).at("text")=="One two."&&n==2);
        else {m.call(q,"output_limit");assert(n==1);}
    }
    std::cout<<"Pause token, exhausted, missing/zero usage, cancellation, revocation, byte caps and ordinary gateway controls passed.\n";
}
void callAndRouteLimits() {
    for(int total:{2,128}) {
        Script m;m.service();
        auto q=m.preview();
        q["budget"]=131072;
        q=m.ready(q);
        int step=0;
        m.next=[&](const Request& req,const Sink& sink) {
            if(++step==1) {
                auto result=arithmetic(1);
                auto& calls=result["choices"][0]["message"]["tool_calls"];
                for(int n=2;n<=total;++n) {
                    auto other=arithmetic(n);
                    calls.push_back(other.at("choices")[0].at("message").at("tool_calls")[0]);
                }
                return deliver(sink,result);
            }
            assert(step==2&&Json::parse(req.body).contains("tools")== (total==2));
            return deliver(sink,done());
        };
        auto answer=m.call(q);
        assert(step==2&&m.count("tool")==total&&answer.at("info").at("calls")==total);
    }
    {
        Script m;m.service();
        auto services=Json::parse(m.records["services"]);
        services["services"][0]["params"]={{"max_tokens",16384}};
        m.records["services"]=services.dump();
        auto q=m.ready();
        int step=0;
        m.next=[&](const Request& req,const Sink& sink) {
            auto wire=Json::parse(req.body);
            assert(wire.at("max_tokens")==16384&&wire.contains("tools")== (step==0));
            ++step;
            return deliver(sink,step==1?arithmetic(1,16384):done());
        };
        assert(m.call(q).at("text")=="Complete."&&step==2&&m.count("tool")==1);
    }
    // An imported cap above half the total can fund only a direct answer.
    // There is no prior tool result to project into the first request.
    for(int cap:{16385,32768,32769}) {
        Script m;m.service("deepseek",cap==16385?flash:flash+"/v1");
        auto services=Json::parse(m.records["services"]);
        services["services"][0][cap==16385?"params":"extra"]={{"max_tokens",cap}};
        m.records["services"]=services.dump();
        if(cap>32768) {
            m.call(m.preview(),"sustained_limit");
            assert(m.requests.empty());
            continue;
        }
        auto q=m.ready();
        assert(q.at("approvedContext").at("reserve")==cap);
        m.next=[&](const Request& req,const Sink& sink) {
            const auto body=Json::parse(req.body);
            assert(req.modelRequest&&req.timeoutMillis>0&&req.timeoutMillis<=3600000);
            assert(body.at("max_tokens")==cap&&!body.contains("tools"));
            assert(body.at("messages").back()==q.at("messages").back());
            assert(body.at("messages").front().dump().find("local_time")==std::string::npos);
            return deliver(sink,done());
        };
        assert(m.call(q).at("text")=="Complete."&&m.requests.size()==1&&m.count("tool")==0);
    }
    for(bool first:{false,true}) {
        Script m;m.service("deepseek",flash,"deepseek-v4-flash",false,0,true);
        auto q=m.ready();
        int n=0;
        m.next=[&](const Request& req,const Sink& sink) {
            ++n;
            assert(req.proxy.empty()==(first&&n>=2));
            if(n==(first?1:2))return Response{0,407,{},{}};
            if(n==(first?2:1))return deliver(sink,arithmetic(1));
            return deliver(sink,done());
        };
        if(first)assert(m.call(q).at("text")=="Complete."&&n==3&&m.count("fallback")==1);
        else {m.call(q,"proxy_auth");assert(n==2&&m.count("fallback")==0);}
    }
    {
        Script m;m.service("deepseek",flash,"deepseek-v4-flash",false,8192);
        auto q=m.ready();
        assert(q.at("approvedContext").at("reserve")==2048);
        m.next=[](const Request& req,const Sink& sink) {
            assert(Json::parse(req.body).at("max_tokens")==2048);
            return deliver(sink,done());
        };
        assert(m.call(q).at("text")=="Complete.");
        const auto count=m.requests.size();
        auto forged=q;
        forged["sustainedMinutes"]=120;
        m.call(forged,"consent");
        forged=q;forged["sustainedTokens"]=40000;
        m.call(forged,"invalid_output_limit");
        forged=q;forged["researchWorker"]=true;forged["research"]=true;
        m.call(forged,"consent");
        m.prefs["sustainedTokens"]=0;m.update();
        m.call(q,"consent");
        assert(m.requests.size()==count);
    }
    std::cout<<"Two-call and 128-call batches, exactly funded fixed-cap answers, initial-only fallback, window and stale grants passed.\n";
}

void cancellationAndDefaults() {
    for(const std::string stage:{"prepared","step","tool","reset"}) {
        Script m;m.service();
        auto q=m.ready();
        m.onEvent=[&](const Json& e){if(e.at("event")==stage)cancel(e.at("id"));};
        m.next=[](const Request&,const Sink& sink){return deliver(sink,arithmetic(1));};
        m.call(q,"cancelled");
        assert(m.requests.size()==(stage=="prepared"||stage=="step"?0:1));
        assert(m.count("permission")==0&&m.count("reset")==static_cast<int>(stage=="reset"));
    }
    for(bool official:{false,true})for(bool enabled:{false,true}) {
        Script m;m.service("openai",official?"https://api.openai.com/v1":"https://gateway.invalid/v1","gpt-5",true);
        if(!enabled){m.prefs["sustainedTokens"]=0;m.update();}
        auto q=m.ready();
        m.next=[&](const Request& req,const Sink& sink) {
            auto body=Json::parse(req.body);
            assert(body.contains("stream_options")==official);
            if(official)assert(body.at("stream_options").at("include_usage")==true);
            assert(body.contains("max_completion_tokens")==enabled);
            if(enabled)assert(body.at("max_completion_tokens")== (official?32768:8192));
            assert(enabled==(req.timeoutMillis>0));
            sink("data: {\"choices\":[{\"delta\":{\"content\":\"Done.\"},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n");
            return Response{200,0,{},{}};
        };
        assert(m.call(q).at("text")=="Done."&&m.requests.size()==1);
    }
    {
        Script m;m.service();
        auto q=m.ready();
        q["researchWorker"]=true;q["research"]=true;
        m.call(q,"consent");
        assert(m.requests.empty());
        m.prefs["theme"]="light";m.update();
        m.next=[](const Request&,const Sink& sink){return deliver(sink,done());};
        q.erase("researchWorker");q.erase("research");
        assert(m.call(q).at("text")=="Complete.");
    }
    std::cout<<"Cancellation boundaries, ordinary defaults, OpenAI usage scope and appearance-only changes passed.\n";
}
void configured() {
    for(const std::string mode:{"both","time","math","none","mcp-off","overflow","stale","revoked"}) {
        Script m;m.service();
        Json bridge{{"provider","mcp"},{"name","Mock"},{"id","bridge"},{"baseURL","https://tools.invalid/mcp"},
                    {"excludedMethods","code.run\r\nimage/render\nterminal\n"}};
        auto profile=m.call({{"op","service.save"},{"value",bridge}});
        m.version=profile.at("revision");
        m.prefs["mcpId"]="bridge";
        m.prefs["sustainedTokens"]=0;
        m.prefs["disabledChatTools"]=Json::array();
        auto& disabled=m.prefs["disabledChatTools"];
        if(mode=="mcp-off")disabled.push_back("mcp");
        if(mode=="time"||mode=="none")disabled.push_back("calculate");
        if(mode=="math"||mode=="none")disabled.push_back("local_time");
        m.update();
        auto q=m.ready();
        if(mode=="stale"){
            bridge["excludedMethods"]="other";
            auto newer=m.call({{"op","service.save"},{"value",bridge}});
            assert(newer.at("services")[1].at("routeVersion")!=profile.at("services")[1].at("routeVersion"));
            m.call(q,"consent");
            assert(m.requests.empty());continue;
        }
        int models=0,others=0;
        Json first;
        m.next=[&](const Request& req,const Sink& sink) {
            auto body=Json::parse(req.body);
            if(req.modelRequest) {
                ++models;
                const auto menu=body.at("tools");
                if(first.is_null())first=menu;else assert(menu==first);
                const auto wire=menu.dump();
                assert((wire.find("\"calculate\"")!=std::string::npos)==(mode!="time"&&mode!="none"));
                assert((wire.find("local_time")!=std::string::npos)==(mode!="math"&&mode!="none"));
                assert((wire.find("remote__")!=std::string::npos)==(mode!="mcp-off"));
                if(mode!="mcp-off") {
                    assert(wire.find("remote__lookup")!=std::string::npos);
                    assert(wire.find("remote__print")!=std::string::npos);
                    assert(wire.find("private method")==std::string::npos);
                    assert(wire.find("remote__code_run")!=std::string::npos);
                    assert(menu.size()==static_cast<size_t>(mode=="none"?3:mode=="both"?5:4));
                }
                return deliver(sink,done());
            }
            ++others;
            Json result=Json::object();
            if(body.at("method")=="tools/list") {
                result["tools"]=Json::array();
                auto entry=[&](std::string name,bool hidden) {
                    result["tools"].push_back({{"name",name},{"description",hidden?"private method":"Enabled"},
                        {"inputSchema",{{"type","object"}}}});
                };
                for(auto name:{"lookup","print","code_run"})entry(name,false);
                for(auto name:{"code.run","image/render","terminal","page_read","web_search"})entry(name,true);
                if(mode=="overflow")for(int i=0;i<128;i++)entry("extra"+std::to_string(i),false);
                if(mode=="revoked") {m.prefs["disabledChatTools"]=Json::array({"mcp"});m.update();}
            }
            return deliver(sink,{{"jsonrpc","2.0"},{"id",body.at("id")},{"result",result}});
        };
        if(mode=="overflow"||mode=="revoked") {
            m.call(q,mode=="overflow"?"configured_limit":"consent");
            assert(models==0);continue;
        }
        for(auto text:{"Hello.","Just the current time.","What tools can you use?","画像の説明をお願いします。","计算一下。"}) {
            auto draft=m.preview();
            draft["messages"][0]["content"]=text;
            assert(m.call(m.ready(draft)).at("text")=="Complete.");
        }
        assert(models==5&&others==(mode=="mcp-off"?0:10));
        auto narrowed=m.preview();
        narrowed["messages"][0]["content"]="Do not use tools. Reply only.";
        m.next=[](const Request& req,const Sink& sink){
            assert(req.modelRequest&&!Json::parse(req.body).contains("tools"));
            return deliver(sink,done());
        };
        assert(m.call(m.ready(narrowed)).at("text")=="Complete.");
    }
    std::cout<<"Configured local and exact original MCP methods, no ranking, overflow, revocation and opt-outs passed.\n";
}
}
int main(){
    orderedResponses();
    budgets();
    pauses();
    fixedCapMessages();
    resumedTools();
    stopCases();
    callAndRouteLimits();
    cancellationAndDefaults();
    configured();
    googleUsage();
    fragmentedStreams();
    combinedCeilings();
}
