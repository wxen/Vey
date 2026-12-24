// SPDX-License-Identifier: MIT
// Loopback-only integration. Use the actual shared client and Windows curl
// sender with a disposable, in-memory service and a one-use synthetic key.
#include "../native/engine.h"
#include "../native/local-model.h"
#include <cassert>
#include <curl/curl.h>
#include <iostream>
#include <map>

namespace vey::windows {
using namespace vey::client;
Response sendHTTP(const Request&,const Sink&,const std::atomic_bool&);
}
namespace {
using namespace vey::client;
struct Local final:Host {
    bool plain=true;
    bool localHTTP() const override {return plain;}
    std::map<std::string,Bytes> data;
    Bytes read(const std::string& name) override {return data[name];}
    void write(const std::string& name,const Bytes& bytes) override {data[name]=bytes;}
    void erase(const std::string& name) override {data.erase(name);}
    std::string address,key;
    int attempts=0,sequence=0,events=0;
    void emit(const Json& event) override {
        assert(event.at("event")!="permission"&&event.at("event")!="fallback");
        assert(event.dump().find(key)==std::string::npos);
        ++events;
    }
    Response request(const Request& req,const Sink& sink,const std::atomic_bool& cancelled) override {
        assert(req.localChat&&req.proxy.empty()&&req.url==address+"/chat/completions"&&req.method=="POST");
        assert(req.headers.at("Authorization")=="Bearer "+key);
        assert(req.body.find(key)==std::string::npos&&req.body.find("web_search")==std::string::npos);
        ++attempts;
        return vey::windows::sendHTTP(req,sink,cancelled);
    }
    Json call(std::string op,Json args,const char* error="") {
        args["op"]=op;
        args["id"]="test-"+std::to_string(++sequence);
        auto packet=Json::parse(run(*this,args.dump()));
        assert(packet.dump().find(key)==std::string::npos);
        if(packet.value("error","")!=error||packet.at("ok")!=(*error=='\0')) {
            std::cerr<<"Unexpected response to "<<op<<" "<<sequence<<": "<<packet.value("error","success")<<"\n";
            std::abort();
        }
        return packet.value("value",Json());
    }
};
void strictAddress() {
    using vey::local::matches;
    assert(matches("http://127.0.0.1:1",true));
    assert(matches("http://127.0.0.1:65535/v1",true));
    assert(matches("https://127.0.0.1:49311/v1",false));
    assert(!matches("http://127.0.0.1:19648/v1",false));
    for(const auto* s:{"http://127.0.0.1","http://127.0.0.1:0","http://127.0.0.1:0123","http://127.0.0.1:65536",
        "http://localhost:19648/v1","http://[::1]:19648/v1","http://0.0.0.0:19648/v1","http://127.1:19648/v1",
        "http://127.0.0.2:19648/v1","http://127.0.0.1.test:19648/v1","http://127.0.0.1:19648@other.invalid/v1",
        "http://2130706433:19648/v1","http://0x7f000001:19648/v1","http://0177.0.0.1:19648/v1",
        "http://127.0.0.1:19648/v1/","http://127.0.0.1:19648/v1?x","http://127.0.0.1:19648/v1#x",
        "http://127.0.0.1:19648//v1","http://127.0.0.1:19648/%76%31","http://127.0.0.1:19648/v1/../x",
        "http://127.0.0.1:19648/v1/models","http://127.0.0.1:19648/v1/chat/completions?x=1",
        "file:///127.0.0.1:19648/v1","http://127.0.0.1:19648\\other","http://127.0.0.1:19648/\r\n"}) {
        assert(!matches(s,true)&&!matches(s,true,true));
    }
    const std::atomic_bool stop{false};
    auto reject=[&](Request r) {
        auto response=vey::windows::sendHTTP(r,[](std::string_view){assert(false);return false;},stop);
        assert(!response.status&&response.error=="endpoint");
    };
    reject({"test","GET","http://127.0.0.1:19648/v1/models",Json::object(),{},{},true});
    reject({"test","POST","http://127.0.0.1:19648/v1/chat/completions",Json::object(),{},{},false});
    reject({"test","POST","http://127.0.0.1:19648/v1/chat/completions",Json::object(),{},"https://invalid.test",true});
    reject({"test","POST","http://other.invalid/v1/chat/completions",Json::object(),{},{},true});
}
void checkTurns(Local& host) {
    Json model{{"id","local"},{"name","Fixture"},{"provider","openai"},{"baseURL",host.address},{"apiKey",host.key},
        {"model","vey-local"},{"stream",false}};
    auto save=[&](const Json& s,const char* error=""){return host.call("service.save",{{"value",s}},error);};
    host.plain=false;
    save(model,"local_route");
    auto restricted=model;
    restricted["baseURL"]="https://127.0.0.1:19648/v1";
    auto tls=save(restricted);
    assert(!tls.at("localHTTP")&&tls["services"][0]["localOnly"]);
    auto remote=restricted;
    remote["baseURL"]="https://gateway.invalid/v1";
    save(remote,"local_route");
    host.call("service.delete",{{"value",{{"id","local"}}}});
    host.plain=true;
    auto state=save(model);
    assert(state["localHTTP"]&&state["services"][0]["localOnly"]);
    host.call("effort.preview",{{"serviceId","local"},{"revision",state["revision"]}});
    host.call("probe",{{"serviceId","local"}},"local_route");
    host.call("mcp",{{"serviceId","local"}},"tool");
    host.call("registry.check",{{"serviceId","local"}},"catalog");
    host.call("catalog",{{"url",host.address}},"endpoint");
    auto keyless=model;
    keyless["id"]="other";
    keyless["apiKey"]="";
    save(keyless,"local_key");
    auto wrong=model;
    wrong["images"]=true;
    save(wrong,"local_route");
    wrong=model;wrong["fallback"]=true;
    save(wrong,"local_route");
    wrong=model;wrong["provider"]="anthropic";
    save(wrong,"local_route");
    wrong=model;wrong["provider"]="registry";
    wrong["id"]="catalog";
    save(wrong,"endpoint");
    wrong=model;wrong["baseURL"]="http://127.0.0.1:19649/v1";
    if(wrong["baseURL"]==host.address)wrong["baseURL"]="http://127.0.0.1:19650/v1";
    save(wrong,"local_key");
    remote["id"]="cloud";
    save(remote,"local_key");
    remote["apiKey"]="";
    save(remote);
    remote["baseURL"]=host.address;
    remote["apiKey"]=host.key;
    save(remote,"local_route");
    state=host.call("proxy.save",{{"value",{{"id","relay"},{"name","Fixture"},
        {"url",std::string("https://qa:")+host.key.substr(0,12)+"@relay.invalid:443"}}}});
    wrong=model;wrong["proxyId"]="relay";save(wrong,"local_route");
    host.call("routes",{{"value",{{"id","group"},{"ids",{"cloud","local"}},{"proxyId","relay"}}}},"local_route");
    assert(host.call("config",Json::object())["services"][1]["proxyId"]=="");
    Json q{{"serviceId","local"},{"approvedService","local"},{"approvedRevision",state["revision"]},{"approvedLocal",true},
        {"messages",Json::array({{{"role","user"},{"content","plain"}}})}};
    auto chat=[&](const Json& data,const char* error=""){return host.call("chat",data,error);};
    for(auto feature:{"mcpId","searchId","approvedResearchSearch","imageToken","approvedImage"}) {
        auto blocked=q;blocked[feature]="cloud";chat(blocked,"local_route");
        blocked["research"]=true;blocked["researchWorker"]=true;chat(blocked,"local_route");
    }
    auto changed=q;
    changed["approvedLocal"]=false;chat(changed,"local_route");
    changed=q;changed["approvedRevision"]=0;chat(changed,"consent");
    changed=q;changed["serviceId"]="cloud";changed["approvedService"]="cloud";chat(changed,"local_route");
    assert(host.attempts==0);
    auto send=[&](std::string text,const char* error="",int count=1) {
        const int before=host.attempts;
        q["messages"][0]["content"]=text;
        auto answer=chat(q,error);
        assert(host.attempts==before+count);
        return answer;
    };
    assert(send("plain")["text"]=="ok");
    for(const auto* status:{"redirect","forbidden","upstream","proxy-failure"})send(status,"http");
    send("injected-tool","tool");
    q["tools"]=true;
    assert(send("Calculate 6 × 7","",2)["text"]=="42");
    q["research"]=true;q["researchWorker"]=true;
    assert(send("independent review")["text"]=="ok");
    q["researchWorker"]=false;
    assert(send("synthesis")["text"]=="ok");
    q["research"]=false;model["stream"]=true;
    q["approvedRevision"]=save(model)["revision"];
    assert(send("stream")["text"]=="ok");
    send("interrupted","truncated");
}
} // namespace
int main() {
    assert(curl_global_init(CURL_GLOBAL_DEFAULT)==CURLE_OK);
    strictAddress();
    Local host;
    std::string input;
    std::getline(std::cin,input);
    auto params=Json::parse(input);
    auto port=params.at("port").get<int>();
    assert(port>0&&port<=65535);
    host.address="http://127.0.0.1:"+std::to_string(port)+"/v1";
    host.key=params.at("key").get<std::string>();
    checkTurns(host);
    std::cout<<"Destination checks passed. "<<host.attempts<<" same-machine HTTP attempts.\n";
    curl_global_cleanup();
}
