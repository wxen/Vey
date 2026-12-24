// SPDX-License-Identifier: MIT
// Test-only transport with a deterministic calculator scenario. No sockets.
#include "platform.h"
#include <atomic>
#include <chrono>
#include <map>

namespace vey::windows {
namespace {
std::map<std::string,std::string> records;
const char* locales[]={"en","zh","ja"};
const char* labels[]={"Local demo","本地演示","ローカルデモ"};
const char* questions[]={
    "I have six album pages with seven photos each. Calculate 6 × 7 and show me how to check it.",
    "相册有 6 页，每页放 7 张照片。帮我计算 6 × 7，再用另一种方法验算。",
    "アルバムは 6 ページで、各ページに写真が 7 枚あります。6 × 7 を計算して、別の方法で確かめてください。"
};
const char* answers[]={
    "Your album holds **42 photos**.\n\n"
    "### Check by pairing the pages\n\n"
    "Two pages hold 7 + 7 = **14 photos**. There are three pairs of pages.\n\n"
    "| Pages | Photos | Running total |\n|---|---|---|\n| 1–2 | 14 | 14 |\n| 3–4 | 14 | 28 |\n| 5–6 | 14 | 42 |\n\n"
    "Adding the three pairs gives **14 + 14 + 14 = 42**.",
    "这本相册一共能放 **42 张照片**。\n\n"
    "### 把相邻的两页放在一起验算\n\n"
    "每两页能放 7 + 7 = **14 张**。6 页刚好分成 3 组。\n\n"
    "| 页码 | 每组照片 | 累计照片 |\n|---|---|---|\n| 第 1–2 页 | 14 张 | 14 张 |\n| 第 3–4 页 | 14 张 | 28 张 |\n| 第 5–6 页 | 14 张 | 42 张 |\n\n"
    "三组相加，**14 + 14 + 14 = 42 张**。",
    "アルバムには **42 枚** の写真が入ります。\n\n"
    "### 2 ページずつまとめて検算\n\n"
    "2 ページには 7 + 7 = **14 枚** の写真が入ります。6 ページで 3 組です。\n\n"
    "| ページ | 写真の枚数 | 累計 |\n|---|---|---|\n| 1–2 | 14 枚 | 14 枚 |\n| 3–4 | 14 枚 | 28 枚 |\n| 5–6 | 14 枚 | 42 枚 |\n\n"
    "3 組を足すと **14 + 14 + 14 = 42 枚** になります。"
};
std::atomic<int> current{0};
std::string event(const Json& delta,const std::string& reason="") {
    Json choice{{"delta",delta},{"index",0}};
    if (!reason.empty()) choice["finish_reason"]=reason;
    Json body{{"choices",Json::array({choice})}};
    return "data: "+body.dump()+"\n\n";
}
}
Bytes WindowsHost::read(const std::string& name) {return records[name];}
void WindowsHost::write(const std::string& name,const Bytes& data) {records[name]=data;}
void WindowsHost::erase(const std::string& name) {records.erase(name);}
Response WindowsHost::request(const Request& request,const Sink& sink,const std::atomic_bool& stopped) {
    if (request.url!="https://demo.invalid/v1/chat/completions" || !request.proxy.empty() ||
        request.headers.contains("Authorization") || stopped) return {403,0,{},{}};
    auto body=Json::parse(request.body);
    auto& last=body.at("messages").back();
    if (last.at("role")=="user" && last.at("content")==questions[current] &&
        body.at("tools").dump().find("calculate")!=std::string::npos) {
        Json args{{"operation","multiply"},{"a",6},{"b",7}};
        Json call{{"index",0},{"type","function"},{"id","demo-1"},
            {"function",{{"name","calculate"},{"arguments",args.dump()}}}};
        sink(event({{"tool_calls",Json::array({call})}}));
        sink(event(Json::object(),"tool_calls"));
    } else if(last.at("role")=="tool" && last.at("tool_call_id")=="demo-1" &&
              Json::parse(last.at("content").get<std::string>()).at("result")==42) {
        sink(event({{"content",answers[current]}}));
        sink(event(Json::object(),"stop"));
    } else return {422,0,{},{}};
    sink("data: [DONE]\n\n");
    return {200,0,{},{}};
}

bool prepareSample(int locale) {
    using namespace std::chrono;
    WindowsHost host([](std::string){});
    records.clear();
    current=locale;
    auto call=[&](Json input) {
        input["id"]="demo-run";
        auto reply=Json::parse(vey::client::run(host,input.dump()));
        if (!reply.at("ok").get<bool>()) throw std::runtime_error("Sample check failed");
        return reply.at("value");
    };
    auto timestamp=duration_cast<milliseconds>(system_clock::now().time_since_epoch()).count();
    Json spec{{"id","sample"},{"provider","openai"},{"name",labels[locale]},
        {"baseURL","https://demo.invalid/v1"},{"model","offline-calculator"},{"stream",true}};
    auto config=call({{"op","service.save"},{"value",spec}});
    auto begin=steady_clock::now();
    auto reply=call({{"op","chat"},{"serviceId","sample"},{"tools",true},
        {"approvedService","sample"},{"approvedRevision",config["revision"]},
        {"messages",Json::array({{{"role","user"},{"content",questions[locale]}}})}});
    if (reply.at("info").at("calls")!=1 || reply.at("text")!=answers[locale]) return false;
    auto info=reply.at("info");
    info["ms"]=duration_cast<milliseconds>(steady_clock::now()-begin).count();
    auto save=[&](std::string name,const Json& value) {
        call({{"op","write"},{"record",name},{"value",value}});
    };
    const char* titles[]={"Album capacity","相册能放多少张照片","アルバムの写真の枚数"};
    Json transcript=Json::array({
        {{"role","user"},{"text",questions[locale]}},
        {{"role","assistant"},{"text",reply.at("text")},{"model",labels[locale]},{"info",info}}
    });
    Json entry{{"id","album"},{"title",titles[locale]},{"updated",timestamp}};
    save("prefs",{{"language",locales[locale]},{"model","sample"},{"reopen",true}});
    save("thread-album",{{"id","album"},{"title",titles[locale]},{"created",timestamp},
        {"messages",transcript},{"temporary",false}});
    save("index",{{"items",Json::array({entry})},{"last","album"}});
    return true;
}
} // namespace vey::windows
