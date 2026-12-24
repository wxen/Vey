// SPDX-License-Identifier: MIT
#include <vey/agents.h>
#include "vey_store.h"
#include <nlohmann/json.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <memory>
#include <set>
#include <stdexcept>
#include <string>
#include <sys/resource.h>
#include <vector>

using J = nlohmann::json;
using S = std::string;
using Clock = std::chrono::steady_clock;
using Handle = std::unique_ptr<vey_store, decltype(&vey_store_close)>;

static void check(bool ok) {
    if(!ok) throw std::runtime_error("synthetic fixture invariant failed");
}

static J call(vey_store *database,const J &args) {
    std::unique_ptr<char,decltype(&vey_store_release)> output(
        vey_store_call(database,args.dump().c_str()),vey_store_release);
    check(bool(output));
    auto j=J::parse(output.get());
    check(j.at("ok"));
    return j;
}

static void seed(vey_store *db,const J &request) {
    auto rows=J::array();
    int index=0;
    for(const auto &m: request.at("messages")) {
        ++index;
        rows.push_back({{"kind","message"},{"id","m"+std::to_string(index)},{"parent","current"},
                        {"stamp",index},{"origin","local"},{"order",index},
                        {"data",{{"role",m.at("role")},{"text",m.at("content")},{"complete",true}}}});
        if(rows.size()==400) {call(db,{{"op","write"},{"records",rows}});rows.clear();}
    }
    // Same topic on a different thread. No row from that thread should surface.
    rows.push_back({{"kind","message"},{"id","decoy"},{"parent","other"},{"stamp",index+1},
        {"origin","elsewhere"},{"order",index+1},
        {"data",{{"role","user"},{"text",request.at("topic").get<S>()+" FOREIGN_THREAD_SENTINEL"},{"complete",true}}}});
    call(db,{{"op","write"},{"records",rows}});
    call(db,{{"op","flush"}});
}

static J readPage(vey_store *db,int limit,int offset,const S &topic="") {
    return call(db,{{"op","list"},{"kind","message"},{"parent","current"},
                   {"limit",limit},{"offset",offset},{"query",topic}});
}

static J prepare(vey_store *db,const S &mode,const J &request) {
    J messages=J::array(), notes=J::array();
    std::set<S> recent;
    const bool whole=mode=="all";
    int offset=0;
    for(;;){
        auto page=readPage(db,whole?400:80,offset);
        for(const auto &row:page.at("records")){
            check(row.at("parent")=="current");
            const auto &data=row.at("data");
            if(data.at("complete")!=true)continue;
            messages.push_back({{"role",data.at("role")},{"content",data.at("text")}});
            if(!whole)recent.insert(data.at("text").get<S>());
        }
        if(!whole || !page.at("more") || page.at("records").empty())break;
        offset+=static_cast<int>(page.at("records").size());
    }
    std::reverse(messages.begin(),messages.end());
    messages.push_back(request.at("question"));
    if(mode=="topic"){
        const S topic=request.at("topic");
        const auto page=readPage(db,32,0,topic);
        for(const auto &row:page.at("records")){
            check(row.at("parent")=="current");
            const auto &data=row.at("data");
            if(data.at("role")!="user" || data.at("complete")!=true)continue;
            const auto &text=data.at("text").get_ref<const S&>();
            if(text.size()>640||!recent.insert(text).second) continue;
            notes.push_back({{"id",row.at("id")},{"text",text},{"updated",row.at("stamp")},
                {"enabled",true},{"pinned",false},{"tags",J::array({topic})}});
            if(notes.size()==4) break;
        }
    }
    const size_t keptCandidates=notes.size();
    J input{{"op","prepare"},{"depth","low"},{"budget",mode=="topic"?8192:24576},
            {"messages",std::move(messages)},{"memories",std::move(notes)},
            {"memory_mode","broad"},{"memory_limit",4},{"tools",false},{"research",false}};
    const S payload=input.dump();
    std::unique_ptr<char,decltype(&vey_agents_free)> ptr(vey_agents(payload.c_str()),vey_agents_free);
    check(bool(ptr));
    const auto result=J::parse(ptr.get());
    check(result.at("ok"));
    // Direct application data, identified only by visible text.
    J projected=J::array();
    for(const auto &m:result.at("messages"))
        projected.push_back(m.at("content"));
    return {{"texts",std::move(projected)},{"candidates",keptCandidates},
            {"sdkBytes",payload.size()},{"estimate",result.at("estimated_tokens")}};
}

static long long cpu(const rusage &r) {
    return 1000000LL*(r.ru_utime.tv_sec+r.ru_stime.tv_sec)+r.ru_utime.tv_usec+r.ru_stime.tv_usec;
}

int main(int argc,char **argv) {
    try {
        check(argc==3);
        const S mode=argv[1];
        const std::filesystem::path file=argv[2];
        check(file.filename()=="synthetic.sqlite");
        check(file.parent_path().filename().string().rfind("vey-long-",0)==0);
        check(mode=="seed"||mode=="all"||mode=="page"||mode=="topic");
        check(!std::filesystem::is_symlink(file));
        check(std::filesystem::exists(file)==(mode!="seed"));
        J request;
        std::cin>>request;
        Handle db(vey_store_open(file.string().c_str()),vey_store_close);
        check(bool(db));
        if(mode=="seed"){
            seed(db.get(),request);
            return 0;
        }
        constexpr int repeats=21;
        for(int k=0;k<3;++k) (void)prepare(db.get(),mode,request);
        std::vector<long long> times;
        rusage before{},after{};
        check(!getrusage(RUSAGE_SELF,&before));
        for(int k=0;k<repeats;++k){
            auto start=Clock::now();
            (void)prepare(db.get(),mode,request);
            times.push_back(std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-start).count());
        }
        check(!getrusage(RUSAGE_SELF,&after));
        std::sort(times.begin(),times.end());
        auto result=prepare(db.get(),mode,request);
        result["samples"]=repeats;
        result["p50us"]=times[10];
        result["p95us"]=times[19];
        result["averageCpuUs"]=(cpu(after)-cpu(before))/repeats;
        result["peakRSS"]=static_cast<long long>(after.ru_maxrss)
#if !defined(__APPLE__)
            *1024
#endif
            ;
        std::cout << result.dump() << '\n';
    } catch(...) {return 1;}
}
