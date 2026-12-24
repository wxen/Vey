#include "vey_store.h"
#include <nlohmann/json.hpp>
#include <cassert>
#include <iostream>
#include <string>
#include <cstdio>
#include <cstdlib>
#include <atomic>
#include <thread>
#include <vector>
#include <chrono>
using J=nlohmann::json;
J call(vey_store *s,const J &r,bool ok=true){
    auto raw=vey_store_call(s,r.dump().c_str());assert(raw);
    auto reply=J::parse(raw);vey_store_release(raw);
    assert(reply.at("ok")==ok);return reply;
}
J row(std::string id,int stamp,std::string origin,std::string body){
    return {{"kind","message"},{"parent","T"},{"id",id},{"stamp",stamp},{"origin",origin},
            {"order",stamp},{"data",{{"text",body}}}};
}

void verify_recall(vey_store *s) {
    const auto note=[](const std::string &id, int date, const std::string &text) {
        return J{{"kind","memory"},{"id",id},{"stamp",date},{"origin","A"},
                 {"data",{{"id",id},{"text",text},{"scope",""},{"enabled",true}}}};
    };
    J rows=J::array();
    rows.push_back(note("early",1,"Seabird route Indigo-42 from 羽田"));
    for (int i=2; i<=701; ++i) rows.push_back(note("noise"+std::to_string(i),i,"Unrelated draft"));
    for (auto id : {"wrong","expired","disabled","other","tag","tomb","unrelated"}) {
        auto item=note(id,901,"Seabird Indigo-42");
        auto &data=item["data"];
        if (id==std::string("wrong")) data["scope"]="Elsewhere";
        if (id==std::string("expired")) data["expiresAt"]=1000.0;
        if (id==std::string("disabled")) data["enabled"]=false;
        if (id==std::string("other")) data["id"]="wrong_id";
        if (id==std::string("tag")) { data["tags"]={"Seabird"}; data["text"]="Saved manually"; }
        if (id==std::string("tomb")) item["deleted"]=true;
        if (id==std::string("unrelated")) { item["kind"]="document"; data["text"]="No match"; }
        if (id!=std::string("tag")) data["pinned"]=true;
        rows.push_back(std::move(item));
    }
    call(s,{{"op","write"},{"records",rows}});
    J req={{"op","recall"},{"kind","memory"},{"parent","T"},{"terms",{"seabird","INDIGO","羽田"}},
           {"reference_seconds",1000.0}};
    const auto result=call(s,req);
    assert(result["records"].size()==2 && result["records"][0]["id"]=="early");
    assert(result["records"][1]["id"]=="tag" && result["limited"]==false);
    assert(result["scanned"].get<int>()>700 && result["bytes"].get<int>()<1024);
    req["kind"]="document";
    assert(call(s,req)["records"].empty());
    req["kind"]="message"; call(s,req,false);
    req["kind"]="memory"; req["reference_seconds"]=0; call(s,req,false);
}

void verify_keyed_recall(vey_store *s) {
    J rows=J::array();
    for(int i=0;i<115;++i){
        const auto id="card"+std::to_string(i);
        const auto text=i ? "Shelf KELP-42"+std::to_string(i) : "Shelf KELP-42 label ivory";
        for(const auto *kind:{"memory","document"})
            rows.push_back({{"id",id},{"kind",kind},{"origin","sample"},{"stamp",5000+i},
                            {"data",{{"id",id},{"text",text}}}});
    }
    auto append=[&](std::string id,std::string text){
        auto m=row(id,42,"sample",text);
        m["parent"]="deep";
        m["data"]["role"]="user";
        rows.push_back(m);
    };
    std::string padding;
    for(int i=0;i<1800;++i)padding+="藤";
    append("visible",padding+" 混合KELP-42 的书架标记为云杉。");
    append("clipped",std::string(16376,'x')+" KELP-420 suffix");
    append("prefix","X-KELP-42 shelf");
    append("wrong","KELP-42_v shelf");
    append("inactive","KELP-42 hidden");
    rows.back()["data"]["complete"]=false;
    call(s,{{"op","write"},{"records",rows}});
    const auto terms=J::array({"KELP-42","shelf","42"});
    for(const auto *kind:{"memory","document"}){
        auto matches=call(s,{{"op","recall"},{"kind",kind},{"parent","deep"},
                             {"terms",terms},{"reference_seconds",1000.0}});
        assert(matches["records"].size()==1 && matches["records"][0]["id"]=="card0");
    }
    auto earlier=call(s,{{"op","earlier"},{"parent","deep"},{"before",100},{"terms",terms}});
    assert(earlier["records"].size()==1 && earlier["records"][0]["id"]=="visible");
    const auto excerpt=earlier["records"][0]["text"].get<std::string>();
    assert(excerpt.find("云杉")<180 && excerpt.find("�")==std::string::npos);
    assert(earlier["limited"] && earlier["clamped"]==1 && earlier["extended"]==2);
    assert(earlier["read_bytes"].get<int>()<=4*1024*1024);
}

int main(int argc,char **argv){
    assert(argc==2);
    vey_store *s=vey_store_open(argv[1]);
    assert(s);
    verify_recall(s);
    verify_keyed_recall(s);
    auto a=row("a",1,"A","fine 日本語");
    auto b=row("b",2,"B","😀");
    auto c=row("c",3,"C","说明 abc");
    J req={{"op","list"},{"kind","message"},{"parent","T"},{"ascending",true},{"limit",2}};
    call(s,{{"op","write"},{"records",{a,b,c}}});
    auto list=call(s,req);
    assert(list["more"]==true && list["records"][0]["data"]["text"]=="fine 日本語");
    req["offset"]=2;
    list=call(s,req);
    assert(list["more"]==false && list["records"].size()==1 && list["records"][0]["id"]=="c");
    req["offset"]=0;
    req["query"]="说明 ABC";
    assert(call(s,req)["records"].size()==1);
    req["query"]="日本語";
    assert(call(s,req)["records"][0]["id"]=="a");
    req.erase("query");
    auto bad=b;bad.erase("id");
    call(s,{{"op","write"},{"records",{row("a",3,"A","rollback"),bad}}},false);
    assert(call(s,req)["records"][0]["data"]["text"]==a["data"]["text"]);
    auto changed=row("a",1,"D","from D");
    assert(call(s,{{"op","merge"},{"records",{changed,a}}})["changed"]==1);
    assert(call(s,req)["records"][0]["data"]["text"]=="from D");
    auto evil=changed;evil["parent"]="other";
    call(s,{{"op","merge"},{"records",{evil}}},false);
    J claim={{"op","claim"},{"id","roundA/one"},{"stamp",15}};
    std::atomic<int> granted{0};
    std::vector<std::thread> jobs;
    for(int i=0;i<20;i++)jobs.emplace_back([&]{ if(call(s,claim)["granted"]==true) granted.fetch_add(1);});
    for(auto &j:jobs)j.join();
    assert(granted==1);
    vey_store_close(s);
    s=vey_store_open(argv[1]);assert(s);
    assert(call(s,claim)["granted"]==false);
    assert(call(s,{{"op","delete"},{"kind","thread"},{"id","T"},{"stamp",5},{"origin","C"}})["changed"]==3);
    assert(call(s,req)["records"].empty());
    assert(call(s,{{"op","merge"},{"records",{a,b,c}}})["changed"]==0);
    req["deleted"]=true;
    assert(call(s,req)["records"][0]["data"].empty());
    req["deleted"]=false;
    auto begin=std::chrono::steady_clock::now();
    for(int n=0;n<20;++n){
        J rows=J::array();
        for(int i=0;i<500;i++) rows.push_back(row("z"+std::to_string(n*500+i),i+n*500+9,"A",std::string(200,'x')));
        call(s,{{"op","write"},{"records",rows}});
    }
    auto loaded=std::chrono::steady_clock::now();
    for(int i=0;i<50;++i){req["offset"]=i*100;req["limit"]=50;assert(call(s,req)["records"].size()==50);}
    auto end=std::chrono::steady_clock::now();
    J records=J::array();
    for (int k=0;k<160;k++){
        J item=row("topic"+std::to_string(k),100000+k,"A","status check");
        item["parent"]="L";
        item["data"]["role"]=k%2==0?"user":"assistant";
        if(k<6)item["data"]["text"]="Plover 港口 订单 v"+std::to_string(k);
        if(k==4)item["data"]["complete"]=false;
        if(k==6)item["data"]["attachmentExcerpt"]="Plover unseen attachment";
        records.push_back(item);
    }
    auto outside=records[0];outside["parent"]="M";outside["id"]="other-thread";
    records.push_back(outside);
    call(s,{{"op","write"},{"records",records}});
    auto w=call(s,{{"op","window"},{"id","topic158"},{"parent","L"},{"limit",90}});
    assert(w["more"] && w["records"].size()==90 && w["records"].back()["id"]=="topic158");
    assert(w["records"][0]["id"]=="topic69");
    J lookup={{"op","earlier"},{"parent","L"},{"before",100069},{"terms",{"plover","港口"}}};
    J hits=call(s,lookup)["records"];
    assert(hits.size()==2 && hits[0]["id"]=="topic2" && hits[1]["id"]=="topic0");
    call(s,{{"op","delete"},{"kind","message"},{"id","topic2"},{"origin","A"},{"stamp",100310}});
    assert(call(s,lookup)["records"].size()==1);
    lookup["terms"]=J::array();
    assert(call(s,lookup)["records"].empty());
    call(s,{{"op","window"},{"id","outside"},{"parent","L"}},false);

    std::cout<<"All checks passed. 10k writes (ms) "<<std::chrono::duration_cast<std::chrono::milliseconds>(loaded-begin).count()
             <<", 50 pages of 50 rows (ms) "<<std::chrono::duration_cast<std::chrono::milliseconds>(end-loaded).count()<<"\n";
    vey_store_close(s);
}
