// SPDX-License-Identifier: MIT
// Isolated fake transport for browser tests. No system credentials or socket access.
#include "../native/engine.h"
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <thread>

using namespace vey::client;
using Guard=std::lock_guard<std::mutex>;
std::mutex outputMutex;
void print(const std::string& message) {
    Guard guard(outputMutex);
    std::cout << message << std::endl;
}

class BrowserFixture final : public Host {
    std::map<std::string,Bytes> records;
public:
    Bytes read(const std::string& name) override {return records[name];}
    void write(const std::string& name,const Bytes& data) override {records[name]=data;}
    void erase(const std::string& name) override {records.erase(name);}
    void emit(const Json& event) override {print(event.dump());}
    Response request(const Request& r,const Sink& sink,const std::atomic_bool& stopped) override {
        if (r.url=="https://raw.githubusercontent.com/wxen/vey-plugins/main/index.json") {
            sink(R"({"schema":1,"plugins":[{"kind":"model-provider","adapter":"sub2api","id":"sub2api","version":"1.0.0","description":{"en":"Use a gateway."}}]})");
            return {200,0,{},{}};
        }
        if (r.url=="https://chat.example/v1/models") {
            sink(R"({"data":[{"id":"demo"}]})");
            return {200,0,{},{}};
        }
        if (r.url!="https://chat.example/v1/chat/completions") return {404,0,{},{}};
        if (r.proxy.find("denied")!=std::string::npos) return {0,407,{},{}};
        auto body=Json::parse(r.body);
        auto question=body.at("messages").back().at("content").get<std::string>();
        if(question=="abort") {
            for (int i=0;i<250&&!stopped;i++) std::this_thread::sleep_for(std::chrono::milliseconds(20));
        }
        std::string result="### Reply\nA **formatted** answer. <img src=x onerror=alert(1)>\n\n";
        if (question.find("markdown")!=std::string::npos)
            result+="| A | B |\n|---|---|\n| One | Two |\n\n> A quote\n\n~~~cpp\nint i = 1;\n~~~";
        else if (question.find("Evidence (unverified reports)")!=std::string::npos) result+="Merged";
        else result+="Done.";
        if (body.value("stream",false)) {
            Json part{{"choices",Json::array({{{"delta",{{"content",result}}}}})}};
            sink("data: "+part.dump()+"\n\n");
            sink("data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n");
        } else {
            Json msg{{"role","assistant"},{"content",result}};
            sink(Json{{"choices",Json::array({{{"message",msg},{"finish_reason","stop"}}})}}.dump());
        }
        return {200,0,{},{}};
    }
};

int main() {
    auto host=std::make_shared<BrowserFixture>();
    std::string line;
    while(std::getline(std::cin,line)) {
        auto msg=Json::parse(line);
        if (msg.at("op")=="cancel") {
            cancel(msg["target"]);
            print(Json{{"id",msg["id"]},{"ok",true},{"value",true}}.dump());
        } else if(msg.at("op")=="answer") {
            answer(msg["target"],msg["challenge"],msg["allow"]);
            print(Json{{"id",msg["id"]},{"ok",true},{"value",true}}.dump());
        } else std::thread([host,line]{print(run(*host,line));}).detach();
    }
}
