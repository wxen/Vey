// SPDX-License-Identifier: MIT
// Test-only stdin driver. Storage and transport must be unreachable.
#include "../../shared/native/engine.h"
#include <cstdlib>
#include <iostream>
#include <string>
using namespace vey::client;

struct DemoHost final:Host {
    Json events=Json::array();
    size_t screens=0;
    bool interrupt=false;
    bool supported=true;
    bool offlineDemo() const override {return supported;}
    Bytes read(const std::string&) override { std::abort(); }
    void write(const std::string&,const Bytes&) override { std::abort(); }
    void erase(const std::string&) override { std::abort(); }
    Response request(const Request&,const Sink&,const std::atomic_bool&) override { std::abort(); }
    void emit(const Json& event) override {
        events.push_back(event);
        if(interrupt)cancel(event.at("id").get<std::string>());
    }
};
int main() {
    std::string line;
    if(!std::getline(std::cin,line))return 1;
    const auto packet=Json::parse(line);
    DemoHost host;
    host.supported=packet.value("android",true);
    host.interrupt=packet.value("interrupt",false);
    if(packet.value("screen",true))host.restricted=[&](std::string_view text){
        ++host.screens;
        return text.find("SYNTHETIC-BLOCK")!=text.npos ||
            (packet.value("blockReply",false)&&text.find(" · ")!=text.npos);
    };
    const auto reply=Json::parse(run(host,packet.at("command").dump()));
    std::cout<<Json({{"reply",reply},{"events",host.events},{"screens",host.screens}}).dump()<<'\n';
}
