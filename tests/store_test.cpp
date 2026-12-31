#include "vey_store.h"
#include <sqlite3.h>
#include <nlohmann/json.hpp>
#include <cassert>
#include <set>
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

void verify_notebook_edits(const char *path) {
    auto first=vey_store_open(path), second=vey_store_open(path);
    assert(first && second);
    const J note={{"id","fixture-edit"},{"updated",100},{"text","original"},{"enabled",true}};
    J edit={{"op","change_recall"},{"kind","memory"},{"id","fixture-edit"},{"origin","one"},
            {"stamp",100},{"original",nullptr},{"data",note}};
    assert(call(first,edit)["changed"]==true);
    assert(call(second,edit)["changed"]==false);
    edit["original"]=note;
    edit["data"]["title"]="one";
    J other=edit;
    other["origin"]="two";
    other["data"]["title"]="two";
    // Separate handles and the same clock. Only one editor can match the original.
    bool won=false;
    std::thread writer([&]{ won=call(first,edit)["changed"].get<bool>(); });
    const bool alsoWon=call(second,other)["changed"].get<bool>();
    writer.join();
    assert(won!=alsoWon);
    J read={{"op","list"},{"kind","memory"},{"id","fixture-edit"},{"deleted",true}};
    auto latest=call(first,read)["records"][0];
    assert(latest["data"]["title"]==(won?"one":"two"));
    assert(latest["stamp"]==101 && latest["data"]["updated"]==101);
    edit["data"]=nullptr;
    assert(call(first,edit)["changed"]==false);

    latest["stamp"]=60100;
    latest["origin"]="peer";
    latest["data"]["text"]="paired";
    latest["data"]["enabled"]=false;
    const J merge={{"op","merge"},{"records",{latest}}};
    assert(call(second,merge)["changed"]==1);
    other["original"]=latest["data"];
    assert(call(first,other)["changed"]==true);
    assert(call(second,merge)["changed"]==0);
    const auto updated=call(second,read)["records"][0];
    assert(updated["stamp"]==60101 && updated["data"]["enabled"]==true);
    edit["original"]=updated["data"];
    assert(call(first,edit)["changed"]==true);
    assert(call(second,{{"op","merge"},{"records",{updated}}})["changed"]==0);
    const auto deleted=call(second,read)["records"][0];
    assert(deleted["stamp"]==60102 && deleted["deleted"]==true && deleted["data"].empty());
    edit["data"]=note;
    assert(call(second,edit)["changed"]==false);
    edit["original"]=nullptr;
    assert(call(second,edit)["changed"]==false);
    edit["kind"]="document";
    edit["original"]=note;
    assert(call(second,edit)["changed"]==false); // Missing original is not an insertion.
    edit["original"]=nullptr;
    assert(call(second,edit)["changed"]==true);
    edit["original"]=note;
    edit["data"]["id"]="other";
    call(first,edit,false);
    edit["kind"]="thread";
    call(first,edit,false);
    // A record at the storage ceiling cannot advance. Never wrap either clock.
    constexpr long long ceiling=32503679999999LL;
    for(const bool outer:{false,true}) {
        auto limit=latest;
        limit["stamp"]=outer?ceiling:100;
        limit["data"]["updated"]=outer?100:ceiling;
        call(first,{{"op","write"},{"records",{limit}}});
        other["original"]=limit["data"];
        assert(call(second,other)["changed"]==false);
        assert(call(second,read)["records"][0]==limit);
    }
    // Distinct IDs, same body and both writers already checked for
    // existence. Only the check inside change_recall resolves this race.
    const std::string shared="Prefers short plans";
    const J exists={{"op","has_note"},{"text",shared}};
    auto insert=[&](const std::string &id) {
        const J data={{"id",id},{"text",shared},{"updated",200}};
        return J{{"op","change_recall"},{"kind","memory"},{"id",id},{"origin","local"},
                 {"stamp",200},{"data",data},{"original",nullptr},{"automatic",true}};
    };
    auto a=insert("automatic-left"),b=insert("automatic-right");
    assert(call(first,exists).at("present")==false);
    assert(call(second,exists).at("present")==false);
    std::thread left([&]{ won=call(first,a).at("changed").get<bool>(); });
    const auto right=call(second,b).at("changed").get<bool>();
    left.join();
    assert(won!=right);
    assert(call(second,exists).at("present")==true);
    auto retry=won?b:a;
    assert(call(second,retry).at("changed")==false);
    auto remove=won?a:b;
    remove["original"]=remove.at("data");
    remove["data"]=nullptr;
    call(first,remove,false);
    remove["automatic"]=false;
    assert(call(first,remove).at("changed")==true);
    assert(call(second,exists).at("present")==false);
    retry["kind"]="document";
    call(second,retry,false);
    retry["kind"]="memory";
    assert(call(second,retry).at("changed")==true);
    auto copy=insert("explicit-copy");
    copy["automatic"]=false;
    assert(call(first,copy).at("changed")==true);
    vey_store_close(first);
    vey_store_close(second);
}

// A local correction is an atomic exclusion and a new scoped identity. Link
// metadata belongs to this database and never appears in transfer records.
void verify_local_correction(const std::string &path) {
    auto *s=vey_store_open(path.c_str()), *other=vey_store_open(path.c_str());
    assert(s && other);
    sqlite3 *writer=nullptr;
    assert(sqlite3_open(path.c_str(),&writer)==SQLITE_OK);
    auto sql=[&](const char *statement) {
        assert(sqlite3_exec(writer,statement,nullptr,nullptr,nullptr)==SQLITE_OK);
    };
    const J note{{"id","global"},{"updated",42},{"scope",""},{"title","Private heading"},
                 {"text","Festival receipts use the main office."},{"enabled",true},
                 {"tags",{"hidden"}},{"pinned",true},{"expiresAt",4000000000.0}};
    const J memory{{"kind","memory"},{"id","global"},{"stamp",50},{"origin","local"},{"data",note}};
    const J thread{{"kind","thread"},{"id","owner"},{"stamp",100},{"origin","local"},
                   {"data",{{"id","owner"},{"privateMode",false}}}};
    const J ref{{"id","global"},{"updated",42}};
    const J message{{"kind","message"},{"id","reply"},{"parent","owner"},{"stamp",101},{"origin","local"},
                    {"data",{{"id","reply"},{"role","assistant"},{"complete",true},{"text","A prior reply."},
                             {"initialNotes",J::array({ref})}}}};
    auto write=[&](const J &value){call(other,{{"op","write"},{"records",J::array({value})}});};
    auto read=[&](const std::string &id) {
        auto result=call(other,{{"op","list"},{"kind","memory"},{"id",id}});
        return result.at("records").empty()?J():result["records"][0];
    };
    auto choices=[&](std::string parent="owner") {
        return call(other,{{"op","ignored_notes"},{"parent",parent},{"includeCorrections",true}});
    };
    auto preview=[&](const J &original){
        return call(other,{{"op","note_correction"},{"parent","owner"},{"original",original}});
    };
    auto update=[&](const J &req){return call(s,req).at("changed").get<bool>();};
    write(thread);write(memory);write(message);
    const auto snapshot=read("global");
    J create={{"op","correct_note_here"},{"id","local-copy"},{"parent","owner"},{"reply","reply"},
              {"origin","local"},{"stamp",200},{"original",note},{"title","Festival"},
              {"text","Festival receipts use the branch office."}};
    J finish={{"op","finish_note_correction"},{"parent","owner"},{"original",note},{"origin","local"},
              {"replacement","local-copy"},{"restore",true},{"stamp",300}};
    const J allow={{"op","set_note_ignored"},{"parent","owner"},{"original",note},{"ignored",false}};
    auto unchanged=[&] {
        assert(read("global")==snapshot && read("local-copy").is_null());
        auto selected=choices();
        assert(selected["ids"].empty() && selected["corrections"].empty());
    };
    for(const auto &reason:J::array({{{"privateMode",true}},{{"deviceOnly",true}}})) {
        J unavailable=thread;
        unavailable["data"].update(reason);write(unavailable);
        assert(!update(create));unchanged();
    }
    write(thread);
    for(const auto &reason:J::array({{{"complete",false}},{{"importedHistory",true}},{{"role","user"}},
                 {{"initialNotes",J::array()}},{{"initialNotes",J::array({ref,ref})}},
                 {{"initialNotes",J::array({J{{"id","global"},{"updated",41}}})}}})) {
        J stale=message;
        stale["data"].update(reason);write(stale);
        assert(!update(create));unchanged();
    }
    write(message);
    for(const auto &reason:J::array({{{"scope","owner"}},{{"enabled",false}},{{"expiresAt",1}}})) {
        auto invalid=memory, q=create;
        invalid["data"].update(reason);q["original"]=invalid["data"];write(invalid);
        assert(!update(q));write(memory);unchanged();
    }
    auto stale=create;
    stale["original"]["title"]="Outdated";
    assert(!update(stale));
    stale=create;stale["text"]=note.at("text");assert(!update(stale));
    stale=create;stale["reply"]="different";assert(!update(stale));
    stale=create;stale["text"]=std::string(8193,'f');call(s,stale,false);
    unchanged();

    // Force the last insert to abort after the first two writes succeeded.
    sql("CREATE TRIGGER cut_pair BEFORE INSERT ON note_corrections BEGIN SELECT RAISE(ABORT,'fixture'); END;");
    call(s,create,false);unchanged();
    sql("DROP TRIGGER cut_pair;");
    // Even a tombstone is an ID collision. The failed write must roll back the exclusion.
    auto reserved=memory;
    reserved["id"]="reserved";reserved["deleted"]=true;write(reserved);
    stale=create;stale["id"]="reserved";assert(!update(stale));unchanged();

    bool left=false;
    std::thread save([&]{left=update(create);});
    auto race=create;race["id"]="second-copy";
    const auto right=call(other,race)["changed"].get<bool>();
    save.join();
    assert(left!=right);
    const std::string winner=left?"local-copy":"second-copy";
    assert(read(left?"second-copy":"local-copy").is_null());
    finish["replacement"]=winner;
    auto selected=choices();
    assert(selected["ids"]==J::array({"global"}) && selected["corrections"]==selected["ids"]);
    assert(selected.at("originals").at(winner)=="global" && selected.at("originals").size()==1);
    assert(!call(other,{{"op","ignored_notes"},{"parent","owner"}}).contains("originals"));
    auto original=read("global"), local=read(winner);
    assert(original==snapshot && local["data"]["scope"]=="owner" && local["data"]["text"]==create["text"]);
    assert(local["data"]["pinned"]==false && local["data"]["enabled"]==true && local["data"]["tags"].empty());
    assert(local["data"]["expiresAt"]==note["expiresAt"] && !local["data"].contains("source"));
    assert(!update(allow) && !update(create));
    // An earlier client can issue the plain DELETE on this same version-1 store.
    sql("DELETE FROM ignored_notes WHERE thread='owner' AND note='global';");
    assert(sqlite3_changes(writer)==0 && choices()["corrections"]==J::array({"global"}));
    assert(preview(note)["restore"]==true && preview(note)["replacement"]==winner);
    assert(!preview(note).contains("text"));
    auto branch=thread;branch["id"]="child";branch["data"]["id"]="child";branch["data"]["parentThread"]="owner";
    call(other,{{"op","fork"},{"id","child"},{"records",{branch}}});
    assert(choices("child")["ids"]==J::array({"global"}) && choices("child")["corrections"].empty());
    assert(choices("child").at("originals").empty() && choices("peer").at("originals").empty());
    auto eligible=[&](const char *id) {
        return call(other,{{"op","recall"},{"kind","memory"},{"parent",id},{"terms",{"festival"}},
                           {"reference_seconds",1000.0}})["records"];
    };
    assert(eligible("owner")==J::array({local["data"]}) && eligible("child").empty());
    assert(eligible("peer")==J::array({note}));
    vey_store_close(s);s=vey_store_open(path.c_str());assert(s);
    assert(!update(allow) && preview(note)["restore"]==true);
    // Interrupt restoration at the last write. Neither change may escape.
    sql("CREATE TRIGGER cut_restore BEFORE DELETE ON ignored_notes BEGIN SELECT RAISE(ROLLBACK,'fixture'); END;");
    call(s,finish,false);
    assert(preview(note)["restore"]==true && read(winner)==local && eligible("owner")==J::array({local["data"]}));
    sql("DROP TRIGGER cut_restore;");
    auto detach=finish;detach["restore"]=false;
    assert(!update(detach));
    assert(update(finish) && !update(finish));
    assert(read("global")==snapshot && read(winner)["data"]["enabled"]==false);
    assert(choices()["ids"].empty() && choices("child")["ids"]==J::array({"global"}));
    assert(eligible("owner")==J::array({note}));

    // Never mutate either side of a changed pair, even if a subsequent write
    // restores its exact bytes and timestamps. Explicit unlink keeps the exclusion.
    for(const std::string reason:{"edited","disabled","expired","moved","deleted","source","reverted","merged"}) {
        const auto key="local-"+reason;
        create["id"]=key;finish["replacement"]=key;
        assert(update(create));assert(!update(stale));
        assert(preview(note)["restore"]==true);
        auto copy=read(key),changed=reason=="source"||reason=="reverted"?snapshot:copy;
        if(reason=="disabled")changed["data"]["enabled"]=false;
        else if(reason=="expired")changed["data"]["expiresAt"]=1;
        else if(reason=="moved")changed["data"]["scope"]="other";
        else if(reason=="deleted")changed["deleted"]=true;
        else changed["data"]["title"]="Another editor";
        if(reason=="merged") {
            changed["stamp"]=401;
            call(other,{{"op","merge"},{"records",{changed}}});
        } else write(changed);
        if(reason=="reverted")write(snapshot);
        const auto fresh=read("global"),previous=read(key);
        assert(!update(finish) && !update(allow));
        auto review=preview(fresh.at("data"));
        assert(review["restore"]==false && review["replacement"]==key);
        detach["replacement"]=key;detach["original"]=fresh.at("data");
        assert(update(detach) && !update(detach));
        assert(read(key)==previous && read("global")==fresh);
        assert(choices()["ids"]==J::array({"global"}) && choices()["corrections"].empty());
        auto explicitAllow=allow;explicitAllow["original"]=fresh.at("data");
        assert(update(explicitAllow));
        write(snapshot);
    }
    create["id"]="final-copy";assert(update(create));
    call(s,{{"op","delete"},{"kind","memory"},{"id","global"},{"stamp",990},{"origin","local"}});
    assert(choices()["ids"].empty() && choices()["corrections"].empty());
    assert(!update(allow) && read("final-copy")["data"]["enabled"]==true);
    sqlite3_close(writer);vey_store_close(s);vey_store_close(other);
    std::cout<<"Local corrections, stale edits, restore and transaction interruptions passed.\n";
}

void verify_ignored_notes(const std::string &path) {
    auto first=vey_store_open(path.c_str()), second=vey_store_open(path.c_str());
    assert(first && second);
    const auto chat=[](const std::string &id,bool temporary=false) {
        return J{{"kind","thread"},{"id",id},{"origin","here"},{"stamp",10},
                 {"data",{{"id",id},{"privateMode",temporary}}}};
    };
    J note={{"kind","memory"},{"id","pin"},{"stamp",10},{"origin","here"},
            {"data",{{"id","pin"},{"updated",10},{"text","Solandra quay"},{"pinned",true},{"scope",""}}}};
    auto doc=note;
    doc["kind"]="document";
    const auto parent=chat("owner");
    call(first,{{"op","write"},{"records",{parent,chat("peer"),chat("private",true),note,doc}}});
    const auto ignored=[&](const std::string &id) {
        return call(second,{{"op","ignored_notes"},{"parent",id}})["ids"];
    };
    auto choice=J{{"op","set_note_ignored"},{"parent","owner"},{"original",note["data"]},{"ignored",true}};
    auto lookup=J{{"op","recall"},{"kind","memory"},{"parent","owner"},{"terms",{"Solandra"}},
                  {"reference_seconds",1000.0}};
    const J read={{"op","list"},{"kind","memory"},{"id","pin"}};
    const auto before=call(first,read);
    for(auto id:{"missing","private"}) {
        auto bad=choice; bad["parent"]=id;
        assert(!call(first,bad)["changed"].get<bool>() && ignored(id).empty());
    }
    // Both writers observed an unmuted pin. The loser may not reverse the winner.
    bool left=false;
    std::thread writer([&]{left=call(first,choice)["changed"].get<bool>();});
    auto right=call(second,choice)["changed"].get<bool>();
    writer.join();
    assert(left!=right && ignored("owner")==J::array({"pin"}));
    assert(call(first,read)==before && ignored("peer").empty());
    auto hidden=call(first,lookup);
    assert(hidden["records"].empty() && hidden["scanned"]==0 && hidden["eligible"]==0);
    lookup["parent"]="peer";
    assert(call(second,lookup)["records"][0]==note["data"]);
    lookup["parent"]="owner"; lookup["kind"]="document";
    assert(call(second,lookup)["records"][0]==doc["data"]);
    call(first,{{"op","delete"},{"kind","document"},{"id","pin"},{"stamp",11},{"origin","here"}});
    vey_store_close(first); vey_store_close(second);
    first=vey_store_open(path.c_str()); second=vey_store_open(path.c_str());
    assert(first && second && ignored("owner")==J::array({"pin"}));

    // A winning edit keeps the preference. A losing deletion or aborted
    // batch must leave it intact, including across independent handles.
    note["stamp"]=20; note["data"]["title"]="revised";
    assert(call(first,{{"op","merge"},{"records",{note}}})["changed"]==1);
    choice["ignored"]=false;
    assert(call(first,choice)["changed"]==false); // same updated, different body
    auto tomb=note; tomb["deleted"]=true; tomb["stamp"]=19;
    assert(call(first,{{"op","merge"},{"records",{tomb}}})["changed"]==0);
    tomb["stamp"]=21;
    call(first,{{"op","merge"},{"records",{tomb,J::object()}}},false);
    assert(ignored("owner")==J::array({"pin"}) && call(second,read)["records"][0]["data"]==note["data"]);

    // Fork creation and inheritance roll back together, even on an ID
    // collision. A normal incoming thread can never request inheritance.
    auto branch=chat("branch");
    branch["data"]["parentThread"]="owner";
    auto invalid=row("orphan",1,"here","wrong parent");
    call(first,{{"op","fork"},{"id","branch"},{"records",{branch,invalid}}},false);
    assert(ignored("branch").empty());
    auto fork=J{{"op","fork"},{"id","branch"},{"records",{branch}}};
    call(first,fork);
    assert(ignored("branch")==J::array({"pin"}));
    auto incoming=chat("incoming"); incoming["data"]["parentThread"]="owner";
    call(first,{{"op","merge"},{"records",{incoming}}});
    assert(ignored("incoming").empty());
    choice["original"]=note["data"]; choice["parent"]="branch";
    assert(call(second,choice)["changed"]==true && call(first,choice)["changed"]==false);
    call(first,fork,false);
    assert(ignored("branch").empty() && ignored("owner")==J::array({"pin"}));
    choice["ignored"]=true;
    assert(call(first,choice)["changed"]==true);
    call(first,{{"op","delete"},{"kind","thread"},{"id","owner"},{"stamp",30},{"origin","here"}});
    assert(ignored("owner").empty() && ignored("branch")==J::array({"pin"}));
    assert(call(second,{{"op","merge"},{"records",{tomb}}})["changed"]==1);
    assert(ignored("branch").empty() && call(first,choice)["changed"]==false);

    // Filtering a completed shortlist would drop this older unpinned hit.
    J cards=J::array();
    for(int i=0;i<=96;++i) {
        auto card=note;
        card["stamp"]=100+i;
        card["id"]="card-"+std::to_string(i);
        card["data"]["id"]=card["id"];
        card["data"]["pinned"]=i!=0;
        cards.push_back(card);
    }
    call(first,{{"op","write"},{"records",cards}});
    lookup["kind"]="memory"; lookup["parent"]="branch";
    assert(call(first,lookup)["records"].size()==96);
    for(size_t i=1;i<cards.size();++i) {
        choice["original"]=cards[i]["data"];
        assert(call(first,choice)["changed"]==true);
    }
    const auto remaining=call(second,lookup);
    assert(remaining["records"]==J::array({cards[0]["data"]}));
    assert(remaining["scanned"]==1 && remaining["eligible"]==1);
    vey_store_close(first);
    vey_store_close(second);
}

// A lower-priority copy cannot take the last shortlist slot from another
// note. The SDK can only resolve aliases that survived this first stage.
void verify_recall_slots() {
    auto s=vey_store_open(":memory:");
    assert(s);
    auto note=[](const std::string &id,int stamp,const std::string &text) {
        return J{{"kind","memory"},{"id",id},{"stamp",stamp},{"origin","local"},
                 {"data",{{"id",id},{"text",text},{"enabled",true},{"updated",stamp}}}};
    };
    const J request={{"op","recall"},{"kind","memory"},{"parent","desk"},
                     {"terms",{"orchid","gate","code"}},{"reference_seconds",1000.0}};
    auto scan=[&]() {return call(s,request);};
    J rows=J::array();
    for(int i=0;i<93;++i)rows.push_back(note("extra-"+std::to_string(i),510+i,"gate code "+std::to_string(i)));
    for(const std::string id:{"b","c","k"}) {
        auto peer=note(id,500,"north code port"+id);
        peer["data"]["tags"]={"Orchid"};
        rows.push_back(peer);
    }
    const auto winner=rows.back();
    const auto write=[&](const J &item){call(s,{{"op","write"},{"records",J::array({item})}});};
    call(s,{{"op","write"},{"records",rows}});
    auto initial=scan();
    assert(initial["records"].size()==96 && initial["records"].back()["id"]=="b");
    auto alias=note("a",501,"north code portk");
    alias["data"]["title"]="Orchid";
    write(alias);
    auto result=scan();
    assert(result["records"]==initial["records"]);
    assert(result["scanned"]==97 && result["eligible"]==97 && !result["limited"].get<bool>());
    assert(result["bytes"]==initial["bytes"]);

    alias["data"]["pinned"]=true;
    write(alias);
    const auto pinned=scan();
    assert(pinned["records"][0]==alias["data"] && pinned["records"].back()["id"]=="b");
    auto original=winner;
    original["data"]["pinned"]=true;
    write(original);
    assert(scan()["records"][0]==original["data"]);
    // A word fragment in a tag cannot outrank the exact tag.
    alias["data"]["tags"]={"orchidarium"};
    write(alias);
    assert(scan()["records"][0]==original["data"]);
    alias["data"]["tags"]={"late ORCHID"};
    write(alias);
    assert(scan()["records"][0]==alias["data"]);
    // The bounded aggregate label used for coarse scoring can fill before
    // the last allowed tag. That tag still belongs to the selected source.
    alias["data"]["tags"]=std::vector<std::string>(24,std::string(240,'x'));
    alias["data"]["tags"].push_back("Orchid");
    write(alias);
    assert(scan()["records"][0]==alias["data"]);
    // Eligibility and local exclusions take effect before comparing copies.
    for(const J &reason:J::array({{{"enabled",false}},{{"scope","other"}},{{"expiresAt",999.0}}})) {
        auto blocked=alias;
        blocked["data"].update(reason);
        write(blocked);
        assert(scan()["records"][0]==original["data"]);
    }
    write(alias);
    write({{"kind","thread"},{"id","desk"},{"origin","local"},{"stamp",5},
           {"data",{{"id","desk"},{"privateMode",false}}}});
    assert(call(s,{{"op","set_note_ignored"},{"parent","desk"},{"ignored",true},
                   {"original",alias["data"]}})["changed"].get<bool>());
    assert(scan()["records"][0]==original["data"]);
    // A moved or revised copy must be evaluated using its current body and scope.
    original["data"]["scope"]="other";
    write(original);
    assert(scan()["records"].size()==95);
    original["data"]["scope"]="desk";
    original["data"]["text"]="revised notice";
    write(original);
    assert(scan()["records"][0]==original["data"]);
    vey_store_close(s);

    // A title can score well in the first pass without matching a tag.
    // The strongest source can arrive before or after the provisional cutoff.
    for(bool lateWinner:{false,true}) {
        s=vey_store_open(":memory:");
        assert(s);
        rows=J::array();
        for(int i=0;i<96;++i)rows.push_back(note("d"+std::to_string(i),400+i,"orchid gate "+std::to_string(i)));
        auto strong=note("k",lateWinner?1:999,"orchid night");
        strong["data"]["tags"]={"gate"};
        rows.push_back(strong);
        call(s,{{"op","write"},{"records",rows}});
        const auto expected=scan();
        assert(expected["records"].size()==96);
        auto weak=note("a",lateWinner?999:1,"orchid night");
        weak["data"]["title"]="orchid gate code";
        write(weak);
        assert(scan()["records"]==expected["records"]);
        vey_store_close(s);
    }

    // Title keys match exact identifiers. The topic hints also contain the
    // individual parts, which must not give KELP-420 priority over KELP-42.
    s=vey_store_open(":memory:");
    assert(s);
    rows=J::array();
    for(int i=0;i<95;++i)rows.push_back(note("d"+std::to_string(i),520+i,"KELP-42 shelf "+std::to_string(i)));
    auto tagged=note("z",500,"KELP-42 shelf");
    tagged["data"]["title"]="KELP-42";
    auto partial=note("a",501,"KELP-42 shelf");
    partial["data"]["tags"]={"kelp-420"};
    rows.push_back(tagged);
    rows.push_back(partial);
    call(s,{{"op","write"},{"records",rows}});
    auto keyed=request;
    keyed["terms"]={"kelp-42","kelp","42","shelf"};
    auto keyedResult=call(s,keyed);
    assert(keyedResult["records"].size()==96 && keyedResult["records"][0]==tagged["data"]);
    partial["data"]["text"]="kelp-42 shelf";
    write(partial);
    keyedResult=call(s,keyed);
    assert(keyedResult["records"][0]==partial["data"] && keyedResult["records"][1]==tagged["data"]);
    // Files have separate source identities even when their text is identical.
    rows=J::array();
    for(int i=0;i<17;++i) {
        auto file=note("d"+std::to_string(i),600+i,"KELP-42 shelf");
        file["kind"]="document";
        rows.push_back(file);
    }
    call(s,{{"op","write"},{"records",rows}});
    keyed["kind"]="document";
    auto files=call(s,keyed);
    assert(files["records"].size()==16 && files["records"][0]==rows.back()["data"]);
    assert(files["records"].back()==rows[1]["data"] && files["limited"]==false);
    vey_store_close(s);
}

void verify_recall_byte_limit() {
    auto s=vey_store_open(":memory:");
    assert(s);
    constexpr size_t cap=1536*1024;
    const J request={{"op","recall"},{"kind","memory"},{"parent","desk"},
                     {"terms",{"orchid"}},{"reference_seconds",1000.0}};
    auto note=[](int n) {
        const auto id="n"+std::to_string(n+100);
        const auto body="orchid "+id+" "+std::string(8180,'x');
        return J{{"kind","memory"},{"id",id},{"stamp",n+100},{"origin","test"},
                 {"data",{{"id",id},{"text",body},{"updated",n+100},
                          {"tags",std::vector<std::string>(40,std::string(256,'y'))}}}};
    };
    const auto length=note(0)["data"].dump().size();
    const auto count=cap/length;
    assert(count>2 && count<96);
    auto rows=J::array();
    for(size_t i=0;i<count;++i)rows.push_back(note(int(i)));
    call(s,{{"op","write"},{"records",rows}});
    const auto before=call(s,request);
    assert(before["records"].size()==count && before["limited"]==false);
    auto copy=note(1);
    copy["id"]=copy["data"]["id"]="zzzz";
    copy["stamp"]=copy["data"]["updated"]=900;
    call(s,{{"op","write"},{"records",{copy}}});
    const auto after=call(s,request);
    assert(after["records"]==before["records"] && after["limited"]==true);
    assert(after["bytes"]==length*count && after["bytes"].get<size_t>()<=cap);
    vey_store_close(s);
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

void verify_window_bytes(const std::string &unit) {
    auto s=vey_store_open(":memory:");
    assert(s);
    constexpr int block=512*1024;
    auto data=J{{"id","m10"},{"complete",true},{"role","user"},{"text",""}};
    const auto size=block-data.dump().size();
    std::string text="quotes \" and newline\n";
    // The quote and newline each take one extra byte after JSON encoding.
    text.reserve(size);
    while(text.size()+unit.size()<=size-2)text+=unit;
    text.resize(size-2,'x');
    data["text"]=text;
    assert(data.dump().size()==block);
    for(int i=10;i<=20;++i) {
        const auto id="m"+std::to_string(i);
        auto message=row(id,i,"local","");
        data["id"]=id;
        message["data"]=data;
        call(s,{{"op","write"},{"records",{message}}});
    }
    J request={{"op","window"},{"id","m20"},{"parent","T"},{"bytes",9999999},{"limit",99999}};
    auto check=[&](int count,bool more) {
        const auto result=call(s,request);
        const auto &records=result.at("records");
        assert(int(records.size())==count && result["bytes"]==count*block && result["more"]==more);
        const int last=request["id"]=="m20"?20:19;
        for(int i=0;i<count;++i) {
            const int order=last-count+i+1;
            assert(records[i]["order"]==order && records[i]["id"]=="m"+std::to_string(order));
            assert(records[i]["data"]["id"]==records[i]["id"] && records[i]["data"]["text"]==text);
        }
    };
    check(3,true); // The old 1.5 MiB maximum remains the default.
    request["extended"]=true;
    check(10,true); // Exactly 5 MiB of stored payloads, excluding the result envelope.
    request["bytes"]=10*block-1;
    check(9,true);
    request["bytes"]=4096;
    check(1,true); // Even an oversized anchor must survive.
    request["id"]="m19";
    request["bytes"]=10*block;
    check(10,false);
    vey_store_close(s);
}

void verify_window_count() {
    auto s=vey_store_open(":memory:");
    assert(s);
    constexpr int cap=12288;
    auto id=[](int n){return "count"+std::to_string(100000+n);};
    J batch=J::array();
    for(int i=0;i<=cap+1;++i) {
        // Adjacent messages have tied sort keys. The anchor excludes its later peer.
        batch.push_back(row(id(i),i/2,"local","m"));
        if(batch.size()==512 || i==cap+1) {
            call(s,{{"op","write"},{"records",std::move(batch)}});
            batch=J::array();
        }
    }
    J request={{"op","window"},{"id",id(cap)},{"parent","T"}};
    auto check=[&](int count) {
        const auto result=call(s,request);
        const auto &records=result.at("records");
        assert(int(records.size())==count && result["more"]==true);
        for(int i=0;i<count;++i) {
            const int index=cap-count+i+1;
            assert(records[i]["id"]==id(index) && records[i]["order"]==index/2);
        }
    };
    check(512);
    request["extended"]=true;
    check(512);
    request["limit"]=99999;
    check(8192); // Omitted byte budget is still 98,304 bytes (12 per payload).
    request["bytes"]=9999999;
    request["extended"]=false;
    check(1024);
    request["extended"]=true;
    request["limit"]=1e30;
    check(cap);
    request["bytes"]=1;
    check(341); // At least 4,096 bytes.
    request["limit"]=1;
    check(2);
    request["extended"]="true";
    assert(call(s,request,false)["error"]=="bad_request");
    vey_store_close(s);
}

// Local presentation state must not displace a real message at an exact cutoff.
void verify_window_notice() {
    auto s=vey_store_open(":memory:");
    assert(s);
    J rows=J::array();
    int limit=0;
    for(int i=0;i<5;++i) {
        auto a=row("m"+std::to_string(i),i+1,"local",std::string(930,'s')+" 语");
        a["data"]["id"]=a["id"];
        a["data"]["complete"]=true;
        a["data"]["role"]=i%2?"assistant":"user";
        limit+=int(a["data"].dump().size());
        rows.push_back(std::move(a));
    }
    assert(limit>4096);
    J request={{"op","window"},{"id","m4"},{"parent","T"},{"bytes",limit},{"localPageNotices",true}};
    call(s,{{"op","write"},{"records",rows}});
    auto baseline=call(s,request);
    assert(!baseline["more"] && baseline["bytes"]==limit && baseline["records"].size()==5);
    for(int i:{1,3})rows[i]["data"]["searchWithoutPage"]=true;
    call(s,{{"op","write"},{"records",rows}});
    for(bool extended:{false,true}) {
        request["extended"]=extended;
        auto marked=call(s,request);
        assert(marked["bytes"]==limit && !marked["more"] && marked["records"].size()==5);
        for(int i:{1,3}) {
            assert(marked["records"][i]["data"]["searchWithoutPage"]==true);
            marked["records"][i]["data"].erase("searchWithoutPage");
        }
        assert(marked==baseline);
        request["bytes"]=limit-1;
        assert(call(s,request)["records"].size()==4);
        request["bytes"]=limit;
        request["localPageNotices"]=false;
        assert(call(s,request)["records"].size()==4);
        request["localPageNotices"]=true;
    }
    // No credit for a similarly named nested value, quoted text or a non-Boolean.
    for(auto extra:J::array({J{{"searchWithoutPage",false}},J{{"searchWithoutPage",1}},
            J{{"nested",{{"searchWithoutPage",true}}}},J{{"tag",R"("searchWithoutPage":true,)"}}})) {
        auto changed=rows[1];
        changed["data"].erase("searchWithoutPage");
        int earlier=int(changed["data"].dump().size());
        changed["data"].update(extra);
        request["bytes"]=limit+int(changed["data"].dump().size())-earlier-1;
        call(s,{{"op","write"},{"records",J::array({changed})}});
        assert(call(s,request)["records"].size()==4);
        request["bytes"]=request["bytes"].get<int>()+1;
        assert(call(s,request)["records"].size()==5);
    }
    vey_store_close(s);
}

void verify_window_scope() {
    auto s=vey_store_open(":memory:");
    assert(s);
    J rows=J::array();
    for(int i=0;i<8;++i)rows.push_back(row("turn"+std::to_string(i),i,"local","test"));
    rows[1]["parent"]="elsewhere";
    rows[2]["deleted"]=true;
    rows[3]["data"]["complete"]=false;
    rows[4]["data"]["complete"]=false;
    rows[5]["data"]["nested"]={{"complete",false},{"id","decoy"}};
    rows[7]["data"]["id"]="mismatch";
    call(s,{{"op","write"},{"records",rows}});
    J request={{"op","window"},{"id","turn5"},{"parent","T"},{"limit",2}};
    auto result=call(s,request);
    assert(result["records"].size()==1 && result["more"]==true);
    request["extended"]=true;
    result=call(s,request);
    const auto &records=result.at("records");
    assert(records.size()==2 && records[0]["id"]=="turn0" && records[1]["id"]=="turn5");
    assert(records[1]["data"]==rows[5]["data"] && result["more"]==false);
    size_t bytes=0;
    for(int n:{0,3,4,5})bytes+=rows[n]["data"].dump().size();
    assert(result["bytes"]==bytes); // Includes scanned drafts, excludes deleted and foreign rows.
    for(auto id:{"turn1","turn2","turn3","missing"}) {
        request["id"]=id;
        assert(call(s,request,false)["error"]=="unknown_turn");
    }
    request["id"]="turn7";
    assert(call(s,request,false)["error"]=="bad_id");
    request["id"]="turn5";
    call(s,{{"op","delete"},{"kind","message"},{"id","turn5"},{"origin","local"},{"stamp",10}});
    assert(call(s,request,false)["error"]=="unknown_turn");
    request["id"]="turn6";
    result=call(s,request);
    assert(result["records"].size()==2 && result["records"][0]["id"]=="turn0");
    assert(result["records"].back()["id"]=="turn6");
    call(s,{{"op","delete"},{"kind","thread"},{"id","T"},{"origin","local"},{"stamp",11}});
    assert(call(s,request,false)["error"]=="unknown_turn");
    request["id"]="turn1";
    request["parent"]="elsewhere";
    assert(call(s,request)["records"].size()==1);
    vey_store_close(s);
}

void verify_large_writes(const std::string &path) {
    constexpr size_t limit=1024*1024;
    const std::string end="\n引用 \"資料\" 🗺️ Final-Stop";
    auto content=std::string(limit-end.size(),'x')+end;
    auto s=vey_store_open(path.c_str());
    assert(s);
    auto exact=row("large",1,"A",content);
    const J missing={{"kind","task"},{"id","task-a"},{"stamp",1},{"origin","A"},{"data",J::object()}};
    call(s,{{"op","write"},{"records",{exact,missing}}});
    vey_store_close(s);
    s=vey_store_open(path.c_str());
    J search={{"op","list"},{"kind","message"},{"query","final-stop"}};
    assert(call(s,search)["records"][0]["data"]["text"]==content);
    assert(call(s,{{"op","list"},{"kind","task"}})["records"][0]["data"].empty());
    auto update=row("large",2,"A","replacement");
    for(auto body:{J(nullptr),J(false),J(std::string("a\0b",3)),J(std::string(limit+1,'a')),
                   J(std::string(limit,'\n'))}) {
        auto invalid=row("other",3,"A","");
        invalid["data"]["text"]=std::move(body);
        call(s,{{"op","write"},{"records",{update,invalid}}},false);
    }
    assert(call(s,search)["records"][0]["data"]["text"]==content);
    assert(call(s,{{"op","merge"},{"records",{update,exact}}})["changed"]==1);
    assert(call(s,search)["records"].empty());
    update["deleted"]=true;
    update["stamp"]=4;
    update.erase("data");
    call(s,{{"op","merge"},{"records",{update}}});
    auto deleted=call(s,{{"op","list"},{"kind","message"},{"deleted",true}})["records"];
    assert(deleted.size()==1 && deleted[0]["deleted"]==true && deleted[0]["data"].empty());
    vey_store_close(s);
}

void verify_message_inspection() {
    auto *s=vey_store_open(":memory:");
    assert(s);
    J owner={{"kind","thread"},{"id","T"},{"origin","one"},{"stamp",1},
             {"data",{{"id","T"},{"title","Workshop"},{"privateMode",false},{"checkpoint","HIDDEN_TITLE"}}}};
    auto make=[](const std::string &id,int t,const std::string &text) {
        auto item=row(id,t,"one",text);
        item["data"].update({{"id",id},{"role","assistant"},{"time",t},{"complete",true},
                             {"usage","HIDDEN_COST"},{"notes",{"HIDDEN_NOTE"}}});
        return item;
    };
    std::string body;
    for(int i=0;i<400;++i)body+="🍂街";
    const std::string term="山川🧭 Québec";
    auto center=make("b",900,body+term+body);
    center["data"].update({{"starred",true},{"searchWithoutPage",true}});
    auto previous=make("a",900,body+" before");
    previous["data"].update({{"attachmentExcerpt","HIDDEN_FILE"},{"searchWithoutPage",true}});
    auto following=make("c",900,"after "+body);
    following["data"].update({{"complete",false},{"searchWithoutPage",true}});
    auto gone=make("bc",900,"HIDDEN_DELETED");gone["deleted"]=true;
    auto other=make("bb",900,"HIDDEN_OTHER");other["parent"]="U";
    auto rows=J::array({owner,previous,center,following,gone,other});
    for(int i=1;i<=78;++i)rows.push_back(make("next"+std::to_string(i),900+i,"newer"));
    call(s,{{"op","write"},{"records",rows}});
    J request={{"op","inspect_message"},{"id","b"},{"parent","T"},{"match",term},{"starred",true}};
    assert(call(s,request).at("recent")==true); // 80th with a tie
    call(s,{{"op","write"},{"records",J::array({make("extra",2000,"newest")})}});
    auto detail=call(s,request);
    auto panel=detail.at("records");
    assert(detail.at("title")=="Workshop"&&panel.size()==3);
    assert(detail.dump().find("HIDDEN_")==std::string::npos&&detail.dump().size()<7000);
    assert(panel[0].at("id")=="a"&&panel[0].at("notice")==false&&panel[0].at("prefix").get<std::string>().find("before")!=std::string::npos);
    assert(panel[1].at("id")=="b"&&panel[1].at("match")==term&&panel[1].at("notice")==true);
    assert(panel[1].at("prefix").get<std::string>().find("…")==0&&panel[1].at("suffix").get<std::string>().find("…")!=std::string::npos);
    assert(panel[2].at("id")=="c"&&panel[2].at("complete")==false&&panel[2].at("notice")==false);
    assert(panel[2].at("suffix").get<std::string>().find("after")==0);
    auto bad=request;
    bad["id"]="bc";call(s,bad,false);
    bad=request;bad["parent"]="U";call(s,bad,false);
    bad=request;bad["match"]="Revised";call(s,bad,false);
    bad=request;bad["match"]="";assert(call(s,bad).at("records").size()==3);
    bad["starred"]=false;call(s,bad,false);
    center["stamp"]=2600;center["data"]["starred"]=false;
    call(s,{{"op","write"},{"records",J::array({center})}});
    call(s,request,false);
    request["starred"]=false;
    assert(call(s,request).at("records")==panel);
    owner["data"]["privateMode"]=true;owner["stamp"]=2700;
    call(s,{{"op","write"},{"records",J::array({owner})}});
    call(s,request,false);
    vey_store_close(s);

    // Even a nearby row may lie beyond the normal five MiB page.
    s=vey_store_open(":memory:");assert(s);
    owner["data"]["privateMode"]=false;
    call(s,{{"op","write"},{"records",J::array({owner,center})}});
    for(int i=0;i<6;++i) {
        auto item=make("later"+std::to_string(i),1000+i,"after");
        item["data"]["attachmentExcerpt"]=std::string(900000,'x');
        call(s,{{"op","write"},{"records",J::array({item})}});
    }
    auto capped=call(s,request);
    assert(capped["records"].size()==2&&capped.dump().size()<7000);
    call(s,{{"op","delete"},{"kind","thread"},{"id","T"},{"stamp",4000},{"origin","one"}});
    call(s,request,false);
    vey_store_close(s);
}

void verify_message_hits() {
    auto *s=vey_store_open(":memory:");
    assert(s);
    J thread={{"kind","thread"},{"id","T"},{"origin","one"},{"stamp",1},
              {"data",{{"id","T"},{"title","Archive 🏔️"},{"privateMode",false},{"checkpoint","PRIVATE_NOTE"}}}};
    auto rows=J::array({thread});
    const std::string phrase="TimE🕒 変更 票";
    const auto body=std::string(4094,'a')+phrase+std::string(8100,'c');
    auto item=row("focus",900,"one",body);
    item["data"].update({{"id","focus"},{"role","assistant"},{"starred",true},{"notes",{"PRIVATE_NOTE"}},
                         {"attachmentExcerpt","PRIVATE_FILE"},{"usage","PRIVATE_METER"}});
    rows.push_back(item);
    for(int i=0;i<63;++i)rows.push_back(row("tie-"+std::to_string(i),500,"one","time🕒 変更 票"));
    auto other=row("orphan",1300,"one",phrase);other["parent"]="absent";rows.push_back(other);
    other["parent"]="hidden";other["id"]="secret";rows.push_back(other);
    auto hidden=thread;hidden["id"]="hidden";hidden["data"]["id"]="hidden";hidden["data"]["privateMode"]=true;
    rows.push_back(hidden);
    auto gone=row("gone",901,"one",phrase);gone["deleted"]=true;rows.push_back(gone);
    auto marked=row("marked",902,"one","prefix %_🧭 suffix");marked["data"]["starred"]=1;rows.push_back(marked);
    rows.push_back(row("huge",903,"one",std::string(1000000,'a')+"aaAab"));
    call(s,{{"op","write"},{"records",rows}});
    J find={{"op","message_hits"},{"query","time🕒 変更 票"}};
    auto page=call(s,find);
    assert(page.at("more")==true&&page.at("records").size()==60);
    auto first=page.at("records").front();
    assert(first.at("match")==phrase&&first.at("id")=="focus"&&first.at("parent")=="T");
    assert(first.at("title")=="Archive 🏔️"&&first.at("prefix")=="…"+std::string(20,'a'));
    assert(first.at("suffix")==std::string(140,'c')+"…");
    assert(page.dump().find("PRIVATE_")==std::string::npos&&page.dump().size()<30000);
    std::set<std::string> ids;
    for(const auto &record:page["records"])assert(ids.insert(record.at("id")).second);
    find["before"]=page["before"];
    // A new reply between pages cannot push a previous hit onto this page.
    call(s,{{"op","write"},{"records",J::array({row("updated",2500,"one",phrase)})}});
    auto tail=call(s,find);
    assert(tail.at("more")==false&&tail.at("records").size()==4);
    for(const auto &record:tail["records"])assert(ids.insert(record.at("id")).second);
    assert(ids.size()==64);
    assert(!ids.count("updated")&&!ids.count("gone")&&!ids.count("orphan")&&!ids.count("secret"));
    for(const auto &invalid:{J{{"id",""},{"order",0}},J{{"order",-1},{"id","ok"}},J(true)}) {
        find["before"]=invalid;call(s,find,false);
    }
    find.erase("before");
    for(auto query:{"PRIVATE_FILE","PRIVATE_NOTE","PRIVATE_METER","Archive 🏔️"}) {
        find["query"]=query;assert(call(s,find).at("records").empty());
    }
    find["query"]="%_🧭";
    assert(call(s,find).at("records").front().at("id")=="marked");
    find["query"]=std::string(1023,'a')+"b";
    assert(call(s,find).at("records").front().at("id")=="huge");
    find["query"]=std::string(1025,'x');call(s,find,false);
    find["query"]="";call(s,find,false);
    find["starred"]=true;
    auto starred=call(s,find);
    assert(starred.at("records").size()==1&&starred.at("records").front().at("id")=="focus");
    assert(starred.dump().size()<900&&starred.dump().find("PRIVATE_")==std::string::npos);
    find["query"]="TIME";
    auto localized=call(s,find);
    assert(localized.at("records").size()==1&&localized.at("records").front().at("starredText")==body);
    assert(localized.dump().find("PRIVATE_")==std::string::npos);
    call(s,{{"op","delete"},{"kind","thread"},{"id","T"},{"stamp",3000},{"origin","one"}});
    assert(call(s,find).at("records").empty());
    vey_store_close(s);
}

void verify_reopening(const std::string& path) {
    auto *first=vey_store_open(path.c_str());
    assert(first);
    call(first,{{"op","write"},{"records",J::array({row("saved",5,"origin","First value")})}});
    vey_store_close(first);
    sqlite3 *observer=nullptr;
    assert(sqlite3_open(path.c_str(),&observer)==SQLITE_OK);
    auto read=[&](const char *command) {
        sqlite3_stmt *statement=nullptr;
        assert(sqlite3_prepare_v2(observer,command,-1,&statement,nullptr)==SQLITE_OK);
        assert(sqlite3_step(statement)==SQLITE_ROW);
        const auto value=sqlite3_column_int(statement,0);
        sqlite3_finalize(statement);
        return value;
    };
    auto run=[&](const char *command) {
        assert(sqlite3_exec(observer,command,nullptr,nullptr,nullptr)==SQLITE_OK);
    };
    assert(read("PRAGMA user_version")==1);
    const int stamp=read("PRAGMA data_version");
    for(int i=0;i<3;++i) {
        auto *reader=vey_store_open(path.c_str());
        assert(reader);
        vey_store_close(reader);
        assert(read("PRAGMA data_version")==stamp);
    }
    // A concurrent writer does not prevent a new connection from reading
    // an already initialized WAL store. Only committed rows are visible.
    run("BEGIN IMMEDIATE; UPDATE records SET stamp=7 WHERE id='saved';");
    auto *reader=vey_store_open(path.c_str());
    assert(reader);
    const J query={{"op","list"},{"kind","message"},{"id","saved"}};
    assert(call(reader,query).at("records").front().at("stamp")==5);
    run("COMMIT");
    assert(call(reader,query).at("records").front().at("stamp")==7);
    vey_store_close(reader);
    // Idempotent additions for older version-one stores must still run.
    run("DROP INDEX ledger_dates");
    reader=vey_store_open(path.c_str());
    assert(reader);
    vey_store_close(reader);
    assert(read("SELECT count(*) FROM sqlite_master WHERE name='ledger_dates' AND type='index'")==1);
    run("PRAGMA user_version=0");
    reader=vey_store_open(path.c_str());
    assert(reader);
    vey_store_close(reader);
    assert(read("PRAGMA user_version")==1);
    run("PRAGMA user_version=2");
    assert(!vey_store_open(path.c_str())&&read("PRAGMA user_version")==2);
    assert(sqlite3_close(observer)==SQLITE_OK);
}

int main(int argc,char **argv){
    assert(argc==2);
    verify_message_hits();
    verify_message_inspection();
    verify_reopening(std::string(argv[1])+".open");
    verify_large_writes(std::string(argv[1])+".large");
    verify_recall_slots();
    verify_recall_byte_limit();
    verify_ignored_notes(std::string(argv[1])+".ignored");
    verify_local_correction(std::string(argv[1])+".correction");
    verify_notebook_edits(argv[1]);
    verify_window_scope();
    verify_window_notice();
    verify_window_count();
    verify_window_bytes("a");
    verify_window_bytes("语言😀");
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
