// SPDX-License-Identifier: MIT
// Deterministic synthetic PCM and in-memory records. No Windows APIs, devices,
// external speech engines, real recordings, browser sessions or network.
#include "../src/recordings.h"
#include <cassert>
#include <iostream>
#include <map>

using namespace vey::windows::recording;
namespace {
int checks=0;
void check(bool b) {assert(b);++checks;}
template<class F> void rejects(F f,std::string code) {
    try {f();check(false);}
    catch (Error e) {check(e.code==code);}
}
struct Device {
    std::map<std::string,std::string> files;
    std::atomic<int> captures{0},replays{0},decodes{0},clear{0};
    int serial=0;
    bool failWrite=false,corrupt=false,failDelete=false,failDecode=false,missingLanguage=false,
         drop=false,mute=false,failBefore=false,stallDecode=false,stallRecord=false,stallPlay=false;
    std::atomic<bool> recording{false},transcribing{false},playing{false};
    std::string audio=std::string(3200,'\0')+"\x01\x10\x11\x34";
    std::string heard,played;
    std::string nonce() {
        auto last=std::to_string(++serial);
        return std::string(32-last.size(),'a')+last;
    }
    bool initialize(){return true;}
    void uninitialize(){}
    void clearPending(){clear++;}
    bool exists(const std::string& key){return files.count(key);}
    std::vector<std::string> names() {
        std::vector<std::string> out;
        for (auto& entry : files) out.push_back(entry.first);
        return out;
    }
    std::string read(const std::string& key) {
        if (!exists(key)) return {};
        return corrupt?files.at(key)+"-error":files.at(key);
    }
    void write(const std::string& key,const std::string& bytes) {
        if (failWrite) throw Error{"recording_io"};
        files[key]=bytes;
    }
    void erase(const std::string& key) {
        if (failDelete) throw Error{"recording_io"};
        files.erase(key);
    }
    bool supported(const std::string&){return !missingLanguage;}
    void record(Take& take,const Check& stop,const Progress& event) {
        captures++;
        if (failBefore) throw Error{"permission"};
        take.bytes=mute?std::string(100,'\0'):audio;
        recording=true;
        event("voiceReady",true);
        if (stallRecord) while (!stop()) std::this_thread::yield();
        recording=false;
        if (drop) throw Error{"dictation_audio"};
    }
    void play(const Take& take,const Check& stop) {
        assert(!recording);
        replays++;
        played=take.bytes;
        playing=true;
        if (stallPlay) while (!stop()) std::this_thread::yield();
        playing=false;
    }
    std::string transcribe(const Take& take,const std::string&,const Check& stop) {
        assert(!recording);
        decodes++;
        heard=take.bytes;
        transcribing=true;
        if (stallDecode) while (!stop()) std::this_thread::yield();
        transcribing=false;
        if (missingLanguage) throw Error{"dictation_language"};
        if (failDecode) throw std::runtime_error("synthetic engine");
        return "final";
    }
};

void library() {
    Device d;
    Library<Device> lib(d);
    auto time=now();
    check(lib.period()==0);
    Take full(std::string(2*maxSamples,'a'));
    auto saved=lib.save(full,time);
    check(Clip::parse(saved.key)->samples==maxSamples && !saved.partial);
    check(lib.refresh(time+4000000000000LL,true).clips.size()==1);
    Take copy;
    check(lib.read(saved,copy,time)==forever && copy.bytes==full.bytes);
    Take bad("x");
    rejects([&]{lib.save(bad,time);},"recording_io");
    Take tooLarge(std::string(2*maxSamples+2,'b'));
    rejects([&]{lib.save(tooLarge,time);},"recording_io");
    for (auto s : {"", "data-prefs","voice_retention_v1","..","voice1_1_1_0_../x",
                   "voice1_00_1_0_", "voice1_8640000000000001_1_0_","voice1_1_960001_0_",
                   "voice1_1_3_2_","voice1_1_1_0_A","voice1_1_+1_0_","voice1_1_-1_0_"})
        check(!Clip::parse(s+std::string(32,'a')));
    for (const auto& v : Json::array({true,false,-1,0.5,2147483648LL,nullptr,"1",Json::object()}))
        rejects([&]{number(v);},"invalid");
    check(number(2147483647)==2147483647);
    for (int i=0;i<64;i++) {
        Json flags={{"temporary",false},{"private",false},{"localOnly",false},
                    {"privateMode",false},{"calculator",false},{"offlineDemo",false}};
        int b=1;
        for(auto& v:flags){v=(i&b)!=0;b*=2;}
        check(ordinary(flags)==(i==0));
    }
    d.failWrite=true;
    rejects([&]{lib.save(full,time);},"recording_io");
    d.failWrite=false;
    d.corrupt=true;
    rejects([&]{lib.save(full,time);},"recording_io");
    d.corrupt=false;
    check(d.files.size()==1 && d.files.at(saved.key)==full.bytes);
    d.serial=0;
    rejects([&]{lib.save(full,time);},"recording_io");
    check(d.files.size()==1 && d.files.at(saved.key)==full.bytes);
    d.files[retention]="-1";
    rejects([&]{lib.refresh(time,true);},"recording_io");
    d.files[retention]="";
    rejects([&]{lib.period();},"recording_io");
    d.files.erase(retention);
    rejects([&]{lib.setPeriod(1,0,false);},"invalid");
    rejects([&]{lib.setPeriod(1,2,true);},"invalid");
    lib.setPeriod(2,0,true);
    rejects([&]{lib.setPeriod(1,2,false);},"invalid");
    lib.setPeriod(1,2,true);
    check(lib.refresh(time+59999,true).next==time+60000);
    d.failDelete=true;
    rejects([&]{lib.refresh(time+60000,true);},"recording_io");
    d.failDelete=false;
    rejects([&]{lib.read(saved,copy,time+60000);},"recording_io");
    check(!d.exists(saved.key));
    lib.setPeriod(0,1,false);
    Take shortTake("xy");
    d.files["data-prefs"]="untouched";
    d.files["voice1_invalid"]="unrelated";
    for(int i=0;i<91;i++) lib.save(shortTake,time+i);
    auto page=lib.refresh(time+91,true);
    check(page.rows(0,true).at("rows").size()==40);
    check(page.rows(40,true).at("rows").front().at("saved")==time+50);
    check(page.rows(80,false).at("rows").size()==11 && !page.rows(80,false).at("more"));
    check(page.rows(91,false).at("offset")==0);
    lib.setPeriod(1,0,true);
    check(lib.refresh(time+60091,false).removed);
    check(d.files.size()==3 && d.files.at("data-prefs")=="untouched");
}

struct Results {
    std::mutex mutex;
    std::condition_variable signal;
    std::map<std::string,std::pair<Json,std::string>> values;
    std::map<std::string,Json> events;
    void receive(const std::string& id,Json value,const char* code) {
        std::lock_guard<std::mutex> guard(mutex);
        assert(!values.count(id));
        values[id]={value,code};
        signal.notify_all();
    }
    void emit(const std::string& id,const char* name,Json value) {
        std::lock_guard<std::mutex> guard(mutex);
        events[id+":"+name]=std::move(value);
        signal.notify_all();
    }
    Json get(std::string id,std::string error="") {
        std::unique_lock<std::mutex> guard(mutex);
        check(signal.wait_for(guard,std::chrono::seconds(3),[&]{return values.count(id);}));
        auto pair=values.at(id);
        check(error==pair.second);
        return pair.first;
    }
    Json event(std::string name) {
        std::unique_lock<std::mutex> guard(mutex);
        check(signal.wait_for(guard,std::chrono::seconds(3),[&]{return events.count(name);}));
        return events.at(name);
    }
};
void started(std::atomic<bool>& state) {
    auto limit=std::chrono::steady_clock::now()+std::chrono::seconds(3);
    while (!state && std::chrono::steady_clock::now()<limit) std::this_thread::yield();
    check(state);
}

void maintenance() {
    Device d;
    Library<Device> lib(d);
    Take take("ab");
    lib.save(take,now()-60001);
    lib.setPeriod(1,0,true);
    Results r;
    Recordings<Device> service(d,
        [&](auto& id,Json v,const char* code){r.receive(id,v,code);},
        [&](auto& id,const char* name,Json v){r.emit(id,name,v);});
    service.start();
    check(r.event(":recordings.changed").at("lastExpired")==false);
    service.shutdown();
    check(d.files.size()==1 && d.captures==0 && d.replays==0 && d.decodes==0);
}

void lifecycle() {
    Device d;
    Results r;
    Recordings<Device> service(d,
        [&](auto& id,Json v,const char* code){r.receive(id,v,code);},
        [&](auto& id,const char* name,Json v){r.emit(id,name,v);});
    service.start();
    Json normal={{"op","listen"},{"temporary",false},{"private",false},{"localOnly",false},
                 {"archive",true},{"locale","en-US"},{"held",false}};
    auto send=[&](const std::string& id,Json q){return service.submit(id,q,true,false);};
    auto panel=normal;
    panel["view"]=std::string(24,'a');
    panel["op"]="recordings";
    panel["action"]="open";
    for(auto key:{"temporary","private","localOnly"}) {
        auto invalid=normal;
        invalid[key]=true;
        rejects([&]{send("a",invalid);},"cancelled");
        invalid[key]=0;
        rejects([&]{send("a",invalid);},"cancelled");
        invalid.erase(key);
        rejects([&]{send("a",invalid);},"cancelled");
    }
    rejects([&]{service.submit("x",normal,false,false);},"cancelled");
    rejects([&]{service.submit("x",normal,true,true);},"busy");
    check(!service.busy() && !d.captures);
    d.failBefore=true;
    check(send("permit",normal));
    r.get("permit","permission");
    check(d.files.empty()&&!d.decodes);
    d.failBefore=false;
    auto held=normal;
    held["held"]=true;
    check(send("held",held));
    check(r.event("held:voiceLimit")==false);
    check(d.files.empty() && !d.decodes);
    rejects([&]{send("overlap",normal);},"busy");
    check(!service.finishListening("stale","older",true,true));
    check(service.finishListening("swipe","held",true,true));
    r.get("swipe");
    r.get("held","cancelled");
    check(d.files.empty() && !d.decodes);
    d.stallRecord=true;
    d.failDecode=true;
    check(send("failed",held));
    r.event("failed:voiceReady");
    check(!service.finishListening("up","failed",false,false));
    auto saved=r.event("failed:voiceStored");
    r.get("failed","dictation_service");
    check(d.files.size()==1 && d.files.at(saved.at("clip"))==d.audio && d.heard==d.audio);
    d.stallRecord=d.failDecode=false;
    check(send("open",panel));
    auto list=r.get("open");
    check(list["minutes"]==0 && list["retry"]==true && list["rows"].size()==1);
    check(list["rows"][0]["clip"]==saved.at("clip") && !list["rows"][0].contains("audio"));
    rejects([&]{send("busy",normal);},"busy");
    auto stale=panel;
    stale["action"]="play";
    stale["view"]=std::string(24,'b');
    rejects([&]{send("stale",stale);},"cancelled");
    int count=d.captures;
    panel["action"]="play";
    panel["clip"]=saved.at("clip");
    check(send("play",panel));
    check(r.get("play")==true && d.replays==1 && d.played==d.audio && d.captures==count);
    panel["action"]="retry";
    check(send("retry",panel));
    check(r.get("retry")=="final" && d.heard==d.audio && d.captures==count && d.files.size()==1);
    d.missingLanguage=true;
    check(send("unsupported",panel));
    r.get("unsupported","recording_unsupported");
    check(d.captures==count && d.files.size()==1);
    d.missingLanguage=false;
    d.stallDecode=true;
    check(send("late",panel));
    started(d.transcribing);
    service.hide();
    r.get("late","cancelled");
    check(!service.busy() && d.files.size()==1);
    d.stallDecode=false;
    panel["action"]="open";
    check(send("again",panel));
    r.get("again");
    panel["action"]="play";
    d.stallPlay=true;
    check(send("stalled",panel));
    started(d.playing);
    panel["action"]="end";
    panel["target"]="older";
    panel["cancel"]=true;
    rejects([&]{send("end",panel);},"cancelled");
    panel["target"]="stalled";
    check(!send("end",panel));
    r.get("stalled","cancelled");
    panel["action"]="period";
    panel["previous"]=0;panel["minutes"]=3;panel["confirm"]=false;
    check(send("missing",panel));
    r.get("missing","invalid");
    panel["confirm"]=true;
    check(send("period",panel));
    r.get("period");
    check(d.files.at(retention)=="3");
    panel["action"]="delete";
    panel["confirm"]=false;
    check(send("forbidden",panel));
    r.get("forbidden","invalid");
    check(d.files.count(saved.at("clip")));
    panel["confirm"]=true;
    check(send("delete",panel));
    r.get("delete");
    check(!d.files.count(saved.at("clip")));
    panel["action"]="close";
    check(!send("close",panel) && !service.busy());
    d.missingLanguage=true;
    check(send("language",normal));
    r.get("language","dictation_language");
    check(d.files.size()==2);
    d.missingLanguage=false;
    d.stallDecode=true;
    check(send("processing",normal));
    started(d.transcribing);
    check(service.finishListening("escape","processing",true,true));
    r.get("escape");r.get("processing","cancelled");
    check(d.files.size()==2);
    d.stallDecode=false;
    check(send("ok",normal));
    check(r.get("ok")=="final");
    check(!service.finishListening("stale","language",true,true));
    check(service.finishListening("race","ok",true,true));
    r.get("race");
    check(d.files.size()==2 && !service.finishListening("twice","ok",true,true));
    d.failWrite=true;
    check(send("disk",normal));
    check(r.event("disk:voiceUnsaved")==true && r.get("disk")=="final" && d.files.size()==2);
    d.failWrite=false;
    d.drop=true;
    count=d.decodes;
    check(send("drop",normal));
    r.get("drop","dictation_audio");
    check(r.event("drop:voiceStored").at("partial")==true && d.decodes==count);
    d.drop=false;
    d.mute=true;
    check(send("mute",normal));
    r.get("mute","dictation_silent");
    check(d.decodes==count);
    d.mute=false;
    d.stallRecord=true;
    check(send("hidden",held));
    r.event("hidden:voiceReady");
    service.hide();
    r.get("hidden","cancelled");
    check(d.files.size()==5 && d.decodes==count);
    check(send("destroy",normal));
    r.event("destroy:voiceReady");
    service.shutdown();
    r.get("destroy","cancelled");
    check(d.files.size()==6 && d.decodes==count && d.clear==1);
}
}
int main() {
    library();
    maintenance();
    lifecycle();
    std::cout<<"Recording library and worker passed "<<checks<<" synthetic assertions.\n";
}
