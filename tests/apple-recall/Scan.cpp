// SPDX-License-Identifier: MIT
#include "vey_store.h"
#include "vey/agents.h"
#include <nlohmann/json.hpp>
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>
using J=nlohmann::json;
namespace fs=std::filesystem;
using clocktype=std::chrono::steady_clock;

static J consume(char *raw, void(*release)(char *)) {
    if(!raw) throw std::runtime_error("missing native response");
    auto j=J::parse(raw);
    release(raw);
    if (!j.at("ok").get<bool>()) throw std::runtime_error("native call failed");
    return j;
}
static J run(vey_store *db, const J &packet){
    return consume(vey_store_call(db,packet.dump().c_str()),vey_store_release);
}
static double elapsed(clocktype::time_point start) {
    return std::chrono::duration<double,std::milli>(clocktype::now()-start).count();
}

struct Scenario {
    std::string title, kind;
    int rows, width, location;
    bool near_ids;
};

static J check(const fs::path &directory,const Scenario &s) {
    auto path=directory / (s.title+".sqlite");
    if(fs::exists(path)) throw std::runtime_error("use a fresh directory");
    auto db=vey_store_open(path.c_str());
    if(!db)throw std::runtime_error("open");
    const std::string target="TAPE-309 label BRONZE";
    J batch=J::array();
    for(int i=0;i<s.rows;i++) {
        const std::string id=i ? "other-"+std::to_string(i) : "approved";
        std::string line(s.width,'x');
        if(i==0) line.insert(s.location," "+target+" ");
        else if(s.near_ids)line.replace(0,0,"TAPE-309"+std::to_string(i)+" label ZINC ");
        batch.push_back({{"kind",s.kind},{"id",id},{"parent","T"},{"order",10+i},
                        {"stamp",10+i},{"origin","offline"},
                        {"data",{{"role","user"},{"text",std::move(line)},{"id",id}}}});
        if(batch.size()==128 || i+1==s.rows) {
            run(db,{{"op","write"},{"records",batch}});
            batch.clear();
        }
    }
    run(db,{{"op","flush"}});
    vey_store_close(db);
    auto hint=consume(vey_agents(R"({"op":"topic","query":"Which label for TAPE-309?"})"),vey_agents_free);
    J packet={{"op",s.kind=="message" ? "earlier":"recall"},{"kind",s.kind},{"parent","T"},
              {"before",1000000},{"reference_seconds",1000},{"terms",hint.at("keywords")}};
    auto started=clocktype::now();
    db=vey_store_open(path.c_str());
    if(!db)throw std::runtime_error("reopen");
    auto opened=elapsed(started);
    started=clocktype::now();
    const auto initial=run(db,packet);
    auto cold=elapsed(started);
    std::vector<double> times;
    for(int trial=0;trial<9;++trial) {
        started=clocktype::now();
        auto result=run(db,packet);
        times.push_back(elapsed(started));
        if(result!=initial)throw std::runtime_error("unstable");
    }
    std::sort(times.begin(),times.end());
    vey_store_close(db);
    fs::remove(path);
    auto result=J{{"case",s.title},{"kind",s.kind},{"rows",s.rows},{"filler_bytes",s.width},
            {"position",s.location},{"opened_ms",opened},{"first_ms",cold},{"median_ms",times[4]},
            {"matched",initial.at("records").dump().find("BRONZE")!=std::string::npos},
            {"returned",initial.at("records").size()},{"scanned",initial.at("scanned")},
            {"limited",initial.at("limited")},{"result_bytes",initial.at("records").dump().size()}};
    for(const char *key:{"clamped","extended","read_bytes"})
        if(initial.contains(key))result[key]=initial.at(key);
    return result;
}

int main(int argc, char **argv) {
    if(argc!=2) return 2;
    J rows=J::array();
    for(const auto &s:std::vector<Scenario>{
        {"history-normal","message",1600,240,0,false},
        {"history-overlap","message",1600,240,0,true},
        {"history-crowded","message",380,14336,0,false},
        {"history-depth","message",28,12600,8120,false},
        {"history-clamped","message",18,22400,21300,false},
        {"history-row-limit","message",8200,32,0,false},
        {"memory-normal","memory",3900,96,0,false},
        {"memory-overlap","memory",3900,96,0,true},
        {"files-overlap","document",288,2048,0,true}})
        rows.push_back(check(argv[1],s));
    std::cout<<rows.dump(2)<<'\n';
}
