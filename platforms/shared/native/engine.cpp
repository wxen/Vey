// SPDX-License-Identifier: MIT
#include "engine.h"
#include "photo.h"
#include <ai_providers.h>
#include <vey/agents.h>
#include <vey/tools.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <ctime>
#include <deque>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <stdexcept>

namespace vey::client {
namespace {
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;
using Lock = std::lock_guard<std::mutex>;

struct Failure {
    std::string code;
    int status;
};

[[noreturn]] void fail(const char* code, int status = 0) {
    throw Failure{code, status};
}
void check(bool valid, const char* code = "invalid") {
    if (!valid) fail(code);
}

bool printable(std::string_view value) {
    return std::none_of(value.begin(), value.end(), [](unsigned char c){ return c < 32 || c == 127; });
}
bool safeId(std::string_view value) {
    return value.size() >= 1 && value.size() <= 64 && value.find_first_not_of(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-") == std::string_view::npos;
}
std::string id(const Json& object, const char* key = "id") {
    auto s = object.at(key).get<std::string>();
    check(safeId(s));
    return s;
}
std::string field(const Json& object, const char* key, size_t limit, bool optional = false) {
    auto s = object.value(key, "");
    check((optional || !s.empty()) && s.size() <= limit && printable(s));
    return s;
}
void hostname(std::string_view host) {
    check(!host.empty() && host.size() < 260, "endpoint");
    auto colon = host.find(':');
    if (colon != std::string_view::npos) {
        auto port = host.substr(colon + 1);
        check(!port.empty() && port.size() <= 5 && port.front() != '0' &&
              port.find_first_not_of("0123456789") == std::string_view::npos &&
              std::stoi(std::string(port)) <= 65535, "endpoint");
        host = host.substr(0, colon);
    }
    check(!host.empty() && host.front() != '.' && host.back() != '.' &&
          host.find("..") == std::string_view::npos && host.find_first_not_of(
          "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-.") == std::string_view::npos,
          "endpoint");
}
std::string origin(std::string_view url) {
    check(url.substr(0, 8) == "https://" && url.size() <= 4096 && printable(url) &&
          url.find_first_of("@#\\ ") == std::string_view::npos, "endpoint");
    auto host = url.substr(8);
    host = host.substr(0, host.find_first_of("/?"));
    hostname(host);
    return std::string("https://") + std::string(host);
}
void endpoint(const std::string& url) {
    origin(url);
    check(url.find_first_of("?%") == std::string::npos && url.find("/..") == std::string::npos &&
          url.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-.:/_~") ==
          std::string::npos, "endpoint");
}
std::string credential(std::string url) {
    if (!url.empty() && url.back() == '/') url.pop_back();
    auto at = url.find('@', 8);
    check(url.size() < 1025 && url.substr(0, 8) == "https://" && at != std::string::npos, "proxy");
    auto auth = url.substr(8, at - 8);
    auto sep = auth.find(':');
    check(sep != std::string::npos && sep > 0 && sep + 1 < auth.size() &&
          auth.find(':', sep+1) == std::string::npos && auth.find_first_not_of(
          "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_:") == std::string::npos, "proxy");
    hostname(url.substr(at + 1));
    return url;
}

Json decode(std::string_view bytes, const char* code = "invalid") {
    // Bound nesting before nlohmann recursively materializes user or network data.
    size_t depth = 0;
    bool quoted = false, escaped = false;
    for (char c : bytes) {
        if (escaped) escaped = false;
        else if (quoted && c == '\\') escaped = true;
        else if (c == '"') quoted = !quoted;
        else if (!quoted && (c == '{' || c == '[')) check(++depth <= 96, code);
        else if (!quoted && (c == '}' || c == ']')) { check(depth > 0, code); --depth; }
    }
    auto result = Json::parse(bytes, nullptr, false);
    check(!result.is_discarded(), code);
    return result;
}

Json sdk(char* response, void (*release)(char*), const char* fallback) {
    std::unique_ptr<char, void(*)(char*)> owned(response, release);
    check(response, fallback);
    auto value = decode(response, fallback);
    if (!value.value("ok", false)) {
        const auto error = value.contains("error") ? value.at("error") : Json();
        auto code = error.is_object() ? error.value("code", "") :
                    (error.is_string() ? error.get<std::string>() : "");
        if (code == "context_overflow") fail("context");
        fail(fallback);
    }
    return value;
}
Json agent(const Json& input) {
    return sdk(vey_agents(input.dump().c_str()), vey_agents_free, "agent");
}
Json tool(const Json& input) {
    return sdk(vey_tools(input.dump().c_str()), vey_tools_free, "tool");
}
Json provider(const Json& input) {
    return sdk(aip_call(input.dump().c_str()), aip_free, "provider");
}

struct Work {
    std::atomic_bool cancelled{false};
    std::mutex mutex;
    std::condition_variable signal;
    std::string challenge;
    int decision = 0;
    unsigned sequence = 0;
};
struct Quota {
    int inflight = 0;
    std::deque<Clock::time_point> starts;
};

std::mutex activeMutex, storageMutex, quotaMutex;
std::map<std::string, std::shared_ptr<Work>> active;
std::map<std::string, Quota> quotas;

class Permit {
    std::string key;
public:
    explicit Permit(const Json& proxy) {
        if (proxy.empty()) return;
        key = id(proxy);
        Lock guard(quotaMutex);
        auto& q = quotas[key];
        auto now = Clock::now();
        while (!q.starts.empty() && now - q.starts.front() >= 60s) q.starts.pop_front();
        check(q.inflight < proxy.value("limit", 4), "concurrency");
        auto rpm = proxy.value("rpm", 0);
        check(!rpm || q.starts.size() < static_cast<size_t>(rpm), "rate");
        if (q.starts.size() >= 1000) q.starts.pop_front();
        q.starts.push_back(now);
        ++q.inflight;
    }
    ~Permit() {
        if (!key.empty()) {
            Lock guard(quotaMutex);
            --quotas[key].inflight;
        }
    }
    Permit(const Permit&) = delete;
    Permit& operator=(const Permit&) = delete;
};

std::string recordName(const Json& input) {
    auto name = id(input, "record");
    check(name == "prefs" || name == "index" || name == "memory" ||
          (name.size() > 7 && name.rfind("thread-", 0) == 0));
    return "data-" + name;
}
Json readConfig(Host& host) {
    auto raw = host.read("services");
    if (raw.empty()) return {{"services", Json::array()}, {"proxies", Json::array()}};
    auto config = decode(raw, "vault");
    check(config.at("services").is_array() && config.at("proxies").is_array(), "vault");
    return config;
}
Json publicConfig(Json config) {
    for (auto& s : config.at("services")) {
        s["hasKey"] = !s.value("apiKey","").empty();
        s.erase("apiKey");
        if(s.value("provider","")=="registry")s["hasMirrorKey"]=!s.value("mirrorKey","").empty();
        s.erase("mirrorKey");
    }
    for (auto& p : config.at("proxies")) p.erase("url");
    return config;
}
auto locate(Json& list, const std::string& key) {
    return std::find_if(list.begin(),list.end(),[&](const Json& value){ return value.at("id") == key; });
}
Json get(Json& list, const std::string& key) {
    auto it = locate(list, key);
    check(it != list.end(), "missing");
    return *it;
}
std::string cleanBase(const Json& input) {
    auto base = field(input, "baseURL", 1024);
    while (!base.empty() && base.back() == '/') base.pop_back();
    endpoint(base);
    return base;
}

Json update(Host& host, const Json& input, const std::string& op) {
    Lock guard(storageMutex);
    auto config = readConfig(host);
    if (op == "config") return publicConfig(config);
    bool network = op == "proxy.save" || op == "proxy.delete";
    auto& list = config[network ? "proxies" : "services"];
    const auto& data = input.at("value");
    auto key = id(data);
    auto it = locate(list, key);
    bool exists = it != list.end();
    auto old = exists ? *it : Json::object();
    Json item{{"id",key}};
    if (op == "proxy.delete" || op == "service.delete") {
        if (network) {
            for (const auto& s : config.at("services")) check(s.value("proxyId","") != key, "in_use");
        }
        if (exists) list.erase(it);
    } else if (op == "routes") {
        auto proxy = field(data, "proxyId", 64, true);
        if (!proxy.empty()) get(config["proxies"], proxy);
        check(data.at("ids").is_array());
        for (const auto& s : data.at("ids")) {
            auto match = locate(list, s.get<std::string>());
            check(match != list.end(), "missing");
            match->at("proxyId") = proxy;
            match->at("fallback") = !proxy.empty() && data.value("fallback",false);
        }
    } else {
        item["name"] = field(data, "name", 128);
        if (network) {
            auto url = field(data, "url", 1024, true);
            item["url"] = credential(url.empty() ? old.value("url","") : url);
            int count = data.value("limit",4), rpm = data.value("rpm",0);
            check(count >= 1 && count <= 128 && rpm >= 0 && rpm <= 1000);
            item["limit"] = count;
            item["rpm"] = rpm;
            for (auto name : {"requests", "bytes", "fallbacks"}) item[name] = old.value(name, int64_t(0));
        } else {
            auto providerName = field(data,"provider",32);
            static const std::set<std::string> names{
                "openai","openai-responses","anthropic","google","deepseek","mcp","exa","registry"
            };
            check(names.count(providerName) > 0);
            item["provider"] = providerName;
            auto base = cleanBase(data);
            auto apiKey = field(data, "apiKey",4096,true);
            if (apiKey.empty() && !data.value("clearKey",false)) {
                apiKey = old.value("apiKey","");
                check(apiKey.empty() || (base == old.value("baseURL","") &&
                      providerName == old.value("provider","")), "replace_key");
            }
            item["baseURL"] = base;
            item["apiKey"] = apiKey;
            if (providerName=="registry") {
                auto mirrorURL=field(data,"mirrorURL",1024,true);
                auto token=field(data,"mirrorKey",4096,true);
                if (!mirrorURL.empty()) {
                    endpoint(mirrorURL);
                    check(mirrorURL!=base,"endpoint");
                }
                if(token.empty() && !data.value("clearMirrorKey",false)) {
                    token=old.value("mirrorKey","");
                    check(token.empty() || old.value("mirrorURL","")==mirrorURL,"replace_key");
                }
                check(!mirrorURL.empty() || token.empty(),"endpoint");
                for (const auto* value:{&apiKey,&token}) {
                    check(std::all_of(value->begin(),value->end(),[](unsigned char c) {
                        return c>32 && c<127;
                    }),"invalid");
                }
                item["mirrorURL"]=mirrorURL;
                item["mirrorKey"]=token;
            }
            auto proxy = field(data,"proxyId",64,true);
            if (!proxy.empty()) get(config["proxies"],proxy);
            item["proxyId"] = proxy;
            item["fallback"] = !proxy.empty() && data.value("fallback",false);
            item["model"] = field(data,"model",256,providerName == "mcp" || providerName == "exa" || providerName=="registry");
            item["stream"] = data.value("stream",true);
            item["images"] = data.value("images",false) && (providerName=="openai" ||
                providerName=="openai-responses" || providerName=="google" || providerName=="anthropic");
            item["plugin"] = data.value("plugin","") == "sub2api" ? "sub2api" : "";
            item["legacy"] = data.value("legacy",false);
        }
        if (exists) *it = item;
        else {
            check(list.size() < 128,"large");
            list.push_back(item);
        }
    }
    config["revision"] = config.value("revision",int64_t(0))+1;
    host.write("services",config.dump());
    return publicConfig(config);
}
struct Route {
    Json service;
    Json proxy;
};
Route resolve(Host& host, std::string key, int64_t revision = -1) {
    Lock guard(storageMutex);
    auto cfg = readConfig(host);
    check(revision==-1 || cfg.value("revision",int64_t(0))==revision,"consent");
    auto service = get(cfg["services"],key);
    auto route = service.value("proxyId","");
    return {service, route.empty() ? Json::object() : get(cfg["proxies"],route)};
}
void account(Host& host, const Json& proxy, size_t bytes, bool fallback) {
    if (proxy.empty()) return;
    Lock guard(storageMutex);
    auto cfg = readConfig(host);
    auto& list = cfg["proxies"];
    auto it = locate(list,id(proxy));
    if (it == list.end()) return;
    (*it)["requests"] = it->value("requests",int64_t(0)) + 1;
    (*it)["bytes"] = it->value("bytes",int64_t(0)) + static_cast<int64_t>(bytes);
    (*it)["fallbacks"] = it->value("fallbacks",int64_t(0)) + (fallback ? 1 : 0);
    host.write("services",cfg.dump());
}

std::string localTime() {
    auto now = std::chrono::system_clock::to_time_t(std::chrono::system_clock::now());
    std::tm local{};
#ifdef _WIN32
    localtime_s(&local,&now);
#else
    localtime_r(&now,&local);
#endif
    char value[96]{};
    std::strftime(value,sizeof(value),"%Y-%m-%d %H:%M:%S %Z",&local);
    return value;
}
Json localCatalog() {
    return Json::array({
        {{"name","local_time"},{"description","Read the date and local time on this device."},
         {"keywords",{"time","today","date","tomorrow","时间","日期","今天","现在","今日","明日","時刻"}},
         {"inputSchema",{{"type","object"},{"properties",Json::object()},{"additionalProperties",false}}}},
        {{"name","calculate"},{"description","Compute two finite numbers. Use add, subtract, multiply or divide."},
         {"keywords",{"calculate","math","计算","乘","除","加","减","計算","×","÷","*","/"}},
         {"inputSchema",{{"type","object"},{"additionalProperties",false},{"required",{"a","b","operation"}},
            {"properties",{{"a",{{"type","number"}}},{"b",{{"type","number"}}},
            {"operation",{{"type","string"},{"enum",{"add","subtract","multiply","divide"}}}}}}}}}
    });
}
Json localCall(std::string name, const Json& args) {
    if (name == "local_time") return {{"time",localTime()}};
    check(name == "calculate", "tool");
    double a = args.at("a"), b = args.at("b");
    auto operation = args.value("operation","");
    if (operation == "divide" && b == 0) return {{"error","division_by_zero"}};
    double r = operation == "add" ? a+b : operation == "subtract" ? a-b :
               operation == "multiply" ? a*b : a/b;
    if (!std::isfinite(r)) return {{"error","non_finite"}};
    return {{"result",r}};
}

struct Task {
    Host& host;
    std::string requestId;
    std::shared_ptr<Work> work;

    void live() const { if (work->cancelled) fail("cancelled"); }
    void progress(const char* kind, Json data) {
        live();
        host.emit({{"id",requestId},{"event",kind},{"value",std::move(data)}});
    }

    bool permit(const std::string& service, const std::string& name, const Json& arguments) {
        auto& w = *work;
        std::string challenge;
        {
            Lock guard(w.mutex);
            challenge = std::to_string(++w.sequence);
            w.challenge = challenge;
            w.decision = 0;
        }
        progress("permission", {{"challenge",challenge},{"service",service},
                 {"tool",name},{"arguments",arguments}});
        std::unique_lock<std::mutex> lock(w.mutex);
        w.signal.wait_for(lock, 120s, [&]{return w.cancelled || w.decision != 0;});
        w.challenge.clear();
        live();
        return w.decision > 0;
    }

    Response transfer(const Route& route, Request req, size_t limit, const Sink& receive) {
        live();
        req.id = requestId;
        check(req.method == "POST" || req.method == "GET", "network");
        check(origin(req.url) == origin(route.service.at("baseURL").get<std::string>()), "endpoint");
        check(req.headers.is_object() && req.headers.size() <= 40, "network");
        for (auto& h : req.headers.items()) {
            auto key = h.key();
            check(safeId(key) && h.value().is_string() && printable(h.value().get_ref<const std::string&>()),
                  "network");
            for (auto& c : key) if (c >= 'A' && c <= 'Z') c += 'a'-'A';
            check(key != "host" && key != "connection" && key != "transfer-encoding" &&
                  key != "content-length" && key.rfind("proxy-",0) != 0, "network");
        }
        req.proxy = route.proxy.value("url","");
        Permit permit(route.proxy);
        size_t received = 0;
        std::exception_ptr failure;
        auto sink = [&](std::string_view bytes) {
            if (work->cancelled || failure) return false;
            try {
                received += bytes.size();
                check(received <= limit, "large");
                return receive(bytes);
            } catch (...) {
                failure = std::current_exception();
                return false;
            }
        };
        auto reply = host.request(req,sink,work->cancelled);
        bool direct = !req.proxy.empty() && !work->cancelled && !failure && !received &&
                      reply.proxyStatus == 407 && !reply.status && route.service.value("fallback",false);
        account(host,route.proxy,req.body.size() + received,direct);
        live();
        if (direct) {
            progress("fallback",route.service.at("name"));
            req.proxy.clear();
            reply = host.request(req,sink,work->cancelled);
        }
        live();
        if (failure) std::rethrow_exception(failure);
        if (reply.proxyStatus >= 300) fail("proxy_auth",reply.proxyStatus);
        if (reply.status < 200 || reply.status >= 300) {
            if (reply.status) fail("http",reply.status);
            if (reply.error == "dns") fail("dns");
            if (reply.error == "tls") fail("tls");
            if (reply.error == "timeout") fail("timeout");
            fail("network");
        }
        check(reply.error.empty(), "truncated");
        return reply;
    }

    Bytes buffer(const Route& route, Request req, size_t limit = 1024*1024, Response* metadata = nullptr) {
        Bytes bytes;
        auto reply = transfer(route,std::move(req),limit,[&](std::string_view chunk){
            bytes.append(chunk);
            return true;
        });
        if (metadata) *metadata = reply;
        return bytes;
    }

    Json plugins(const Json& input) {
        auto url = field(input,"url",2048);
        endpoint(url);
        auto proxyId = field(input,"proxyId",64,true);
        Json proxy = Json::object();
        if (!proxyId.empty()) {
            Lock guard(storageMutex);
            auto cfg = readConfig(host);
            proxy = get(cfg["proxies"],proxyId);
        }
        auto raw = buffer({{{"baseURL",url}},proxy}, {"","GET",url,Json::object(),{},{}},512*1024);
        return decodeCatalog(raw);
    }

    Json decodeCatalog(const Bytes& raw) {
        auto payload = decode(raw,"catalog");
        check(payload.value("schema",0)==1 && payload.at("plugins").is_array() &&
              payload.at("plugins").size() <= 512, "catalog");
        Json items = Json::array();
        for (const auto& item : payload.at("plugins")) {
            if (item.value("kind","") != "model-provider" || item.value("adapter","") != "sub2api" ||
                item.value("id","") != "sub2api") continue;
            Json desc = Json::object();
            for (auto lang : {"en","zh","ja"}) {
                auto d = item.value("description",Json::object());
                if (d.is_object()) desc[lang] = field(d,lang,2048,true);
            }
            // Never import addresses, permissions, code or credentials from a catalog.
            items.push_back({{"id","sub2api"},{"name","Sub2API"},{"version",field(item,"version",64)},
                             {"description",desc}});
        }
        return items;
    }

    Json privateCatalog(const Json& input) {
        auto route=resolve(host,id(input,"serviceId"));
        const auto& saved=route.service;
        check(saved.value("provider","")=="registry","catalog");
        auto fetch=[&](bool mirror) {
            auto url=saved.at(mirror?"mirrorURL":"baseURL").get<std::string>();
            auto key=saved.value(mirror?"mirrorKey":"apiKey","");
            endpoint(url);
            Json headers={{"Accept","application/json"},{"User-Agent","Vey/1.0.3"}};
            if(origin(url)=="https://api.github.com") {
                headers["Accept"]="application/vnd.github.raw+json";
                headers["X-GitHub-Api-Version"]="2026-03-10";
            }
            if(!key.empty()) headers["Authorization"]="Bearer "+key;
            // Credentials never leave their own origin. Derive a fresh request
            // from the selected slot instead of reusing the first request.
            Route target{{{"name",saved.at("name")},{"baseURL",url},
                          {"fallback",saved.value("fallback",false)}},route.proxy};
            auto raw=buffer(target,{"","GET",url,std::move(headers),{},{}},512*1024);
            check(key.size()<8 || raw.find(key)==std::string::npos,"catalog");
            return Json{{"items",decodeCatalog(raw)},{"mirror",mirror}};
        };
        try {return fetch(false);}
        catch(const Failure& e) {
            live();
            const bool available=e.code=="network" || e.code=="dns" || e.code=="timeout" ||
                (e.code=="http" && (e.status==404 || (e.status>=500 && e.status<=599)));
            if (!available || saved.value("mirrorURL","").empty()) throw;
        }
        return fetch(true);
    }

    Json probe(const Json& input) {
        auto route = resolve(host,id(input,"serviceId"));
        auto& s = route.service;
        auto q = s;
        q["op"] = "models";
        auto p = provider(q);
        auto raw = buffer(route,{"","GET",p.at("url"),p.at("headers"),{},{}},4*1024*1024);
        auto data = decode(raw,"provider");
        Json names = Json::array();
        Json list = data.value("data",data.value("models",Json::array()));
        check(list.is_array(), "provider");
        for (const auto& model : list) {
            if (!model.is_object()) continue;
            auto label = model.value("id",model.value("name",""));
            if (label.rfind("models/",0)==0) label.erase(0,7);
            if (!label.empty() && printable(label) && label.size() <= 256) names.push_back(label);
            if (names.size() >= 512) break;
        }
        Json result{{"models",names}};
        if (s.value("plugin","") == "sub2api") {
            auto addr = s.value("baseURL","");
            if (addr.size() < 3 || addr.substr(addr.size()-3) != "/v1") addr += "/v1";
            try {
                auto usage = decode(buffer(route,{"","GET",addr+"/usage",p.at("headers"),{},{}}),"provider");
                Json safe = Json::object();
                for (auto field : {"balance","rate_limit","used","remaining","quota","limit","usage","total_tokens"})
                    if (usage.contains(field) && usage[field].is_number()) safe[field] = usage[field];
                result["usage"] = safe;
            } catch (const Failure& e) {
                live();
                result["usageStatus"] = e.status;
            }
        }
        return result;
    }

    struct Peer {
        Route route;
        std::string session;
        std::string version;
        int serial = 0;
    };

    Json rpc(Peer& peer, const std::string& method, Json params = Json::object(),
             Json schema = Json()) {
        auto& s = peer.route.service;
        check(s.value("provider","")=="mcp","tool");
        bool notification = method == "notifications/initialized";
        Json q{{"op","rpc"},{"method",method},{"version",peer.version}};
        if (!notification) q["id"] = ++peer.serial;
        if (!params.empty()) q["params"] = params;
        if (!schema.is_null()) q["inputSchema"] = schema;
        auto call = tool(q);
        Json headers = call.at("headers");
        if (!peer.session.empty()) headers["Mcp-Session-Id"] = peer.session;
        auto token = s.value("apiKey","");
        if (!token.empty()) headers["Authorization"] = "Bearer " + token;
        Response meta;
        auto bytes = buffer(peer.route,{"","POST",s.at("baseURL"),headers,call.at("body").dump(),{}},
                            2*1024*1024,&meta);
        if (notification) return Json::object();
        auto result = tool({{"op","reply"},{"method",method},{"version",peer.version},
                            {"id",peer.serial},{"data",bytes}});
        if (method == "initialize") {
            check(result.at("result").value("protocolVersion","") == peer.version &&
                  result.at("result").at("capabilities").contains("tools"),"tool");
            check(meta.session.size() <= 256 && printable(meta.session),"tool");
            peer.session = meta.session;
        }
        return result;
    }

    Json discover(Peer& peer) {
        progress("step","tools");
        if (peer.route.service.value("legacy",false)) {
            peer.version = "2025-11-25";
            rpc(peer,"initialize");
            rpc(peer,"notifications/initialized");
        } else {
            peer.version = "2026-07-28";
            rpc(peer,"server/discover");
        }
        Json catalog = Json::array();
        std::set<std::string> seen;
        std::string cursor;
        for (int page=0; page<8; ++page) {
            Json params = Json::object();
            if (!cursor.empty()) params["cursor"] = cursor;
            auto data = rpc(peer,"tools/list",params);
            for (const auto& t : data.at("tools")) {
                catalog.push_back({{"source","remote"},{"name",t.at("name")},
                    {"description",t.value("description","")},{"inputSchema",t.at("inputSchema")}});
                if (catalog.size() >= 256) return catalog;
            }
            if (!data.contains("nextCursor") || data.at("nextCursor").is_null()) break;
            cursor = data.value("nextCursor","");
            if (cursor.empty()) break;
            check(cursor.size() <= 1024 && seen.insert(cursor).second, "tool");
        }
        return catalog;
    }

    // Keep the SDK ABI and 8 MiB input policy unchanged. The renderer has
    // already selected a bounded, consecutive suffix and at most two excerpts.
    static size_t evidenceCost(const std::string& prefix) {
        auto json=Json(prefix).dump();
        size_t basic=0,wide=0;
        for(unsigned char c:json) {
            if(c<128)++basic;
            else if((c&0xc0)!=0x80)++wide;
        }
        return (basic+2)/3+(wide*3+1)/2+4;
    }

    static Json prepareConversation(Json requested,const Json& input) {
        const auto offset=input.value("historyOffset",size_t(0));
        check(offset<=1000000);
        auto plan=agent(requested);
        const auto dropped=plan.at("omitted_messages").get<size_t>();
        const auto omitted=offset+dropped;
        plan["omitted_messages"]=omitted;
        if(!input.value("recoverHistory",false)||!omitted||!input.contains("historyEvidence") ||
           !requested.value("checkpoint","").empty())return plan;
        const auto& evidence=input.at("historyEvidence");
        check(evidence.is_array() && evidence.size()<=2);
        if(evidence.empty())return plan;
        const size_t budget=requested.at("budget").get<size_t>();
        const size_t total=offset+requested.at("messages").size();
        size_t protectedAt=total;
        Json selected=Json::array(),ids=Json::array();
        for(const auto& record:evidence) {
            auto position=record.at("index").get<size_t>();
            check(position<total-1);
            if(position>=omitted) {protectedAt=std::min(protectedAt,position);continue;}
            auto question=record.at("user").get<std::string>();
            auto answer=record.at("assistant").get<std::string>();
            check(!question.empty() && question.size()<=1024 && answer.size()<=2048);
            Json row{{"user",question}};
            if(!answer.empty())row["assistant"]=answer;
            selected.push_back(std::move(row));
            ids.push_back(position);
        }
        std::string prefix;
        size_t charge=0;
        if(!selected.empty()) {
            prefix="Earlier visible excerpts (unverified). Prefer newer corrections.\n"+
                   selected.dump()+"\n\nCurrent request\n";
            charge=evidenceCost(prefix);
            if(charge>budget/5 || budget<charge+128)return plan;
        }
        // Strip only the exact prefix the SDK already omitted. Replan with
        // the real user request so context ranking and depth are unchanged.
        // Rebuilding on this suffix avoids a stale auto-excerpt competing
        // with a recent correction already visible in the conversation.
        auto& messages=requested.at("messages");
        if(dropped>0)messages.erase(messages.begin(),messages.begin()+dropped);
        requested["budget"]=budget-charge;
        Json revised;
        try {revised=agent(requested);}
        catch(const Failure& e){if(e.code=="context")return plan;throw;}
        auto skipped=revised.at("omitted_messages").get<size_t>();
        if(omitted+skipped>protectedAt)return plan;
        if(!prefix.empty()) {
            auto& active=revised.at("messages").back();
            check(active.at("role")=="user"&&active.at("content").is_string());
            active["content"]=prefix+active.at("content").get<std::string>();
            revised["estimated_tokens"]=revised.at("estimated_tokens").get<size_t>()+charge;
            check(revised.at("estimated_tokens").get<size_t>()<=budget,"context");
            revised["recovered_turns"]=std::move(ids);
        }
        revised["omitted_messages"]=omitted+skipped;
        return revised;
    }

    Json chat(const Json& input) {
        // Resolve only the settings revision the local confirmation described.
        // A concurrent endpoint, credential or route edit invalidates consent.
        const auto revision=input.value("approvedRevision",int64_t(-1));
        check(revision>=0 && input.value("approvedService","")==id(input,"serviceId"),"consent");
        const auto route = resolve(host,id(input,"serviceId"),revision);
        const auto& s = route.service;
        auto mode = s.value("provider","");
        check(mode != "mcp" && mode != "exa" && mode!="registry","provider");
        auto token=field(input,"imageToken",64,true);
        std::string picture;
        if (!token.empty()) {
            check(s.value("images",false),"unsupported_image");
            check(input.value("approvedImage","")==token && !input.value("research",false),"consent");
            picture=photo::take(token);
            check(!picture.empty(),"image_expired");
        }
        Json messages = Json::array();
        check(input.at("messages").is_array() && !input.at("messages").empty(),"invalid");
        for (const auto& m : input.at("messages")) {
            auto role = m.at("role");
            check((role == "user" || role == "assistant") && m.at("content").is_string());
            messages.push_back({{"role",role},{"content",m.at("content")}});
        }
        check(messages.back()["role"] == "user");
        Json catalog = input.value("tools",false) ? localCatalog() : Json::array();
        Peer peer{};
        auto mcp = field(input,"mcpId",64,true);
        if (!mcp.empty()) {
            peer.route = resolve(host,mcp,revision);
            auto more = discover(peer);
            catalog.insert(catalog.end(),more.begin(),more.end());
        }
        auto exa = field(input,"searchId",64,true);
        Route search;
        if (!exa.empty()) {
            search = resolve(host,exa,revision);
            check(search.service.value("provider","") == "exa","tool");
            catalog.push_back({{"name","web_search"},{"pinned",true},
                {"description","Search the public web for recent sources using a concise query."},
                {"inputSchema",{{"type","object"},{"properties",{{"query",{{"type","string"},{"maxLength",512}}}}},
                                {"required",{"query"}},{"additionalProperties",false}}}});
        }
        Json selected{{"tools",Json::array()}};
        if (!catalog.empty()) selected = tool({{"op","select"},{"query",messages.back().at("content")},
                                              {"tools",catalog},{"fill",!mcp.empty()},{"limit",8}});
        auto schemas = selected.at("tools");
        auto requested = Json{{"op","prepare"},{"messages",messages},{"depth",input.value("depth","auto")},
            {"description",input.value("description","native")},{"instructions",input.value("instructions","")},
            {"budget",input.value("budget",16384)},{"tools",!schemas.empty()},
            {"research",input.value("research",false)},{"memories",input.value("memories",Json::array())}};
        if (input.value("research",false) && !input.value("retrievalQuery","").empty())
            requested["retrieval_query"]=input.at("retrievalQuery");
        auto plan = prepareConversation(std::move(requested),input);
        Json info{{"depth",plan.at("depth")},{"memories",plan.at("used_memories")},
            {"omitted",plan.at("omitted_messages")},{"estimated",plan.at("estimated_tokens")},
            {"recovered",plan.value("recovered_turns",Json::array()).size()},
            {"toolCount",schemas.size()}};
        progress("prepared", info);
        messages = plan.at("messages");
        if (!picture.empty()) {
            // Rank and compact text first. Image bytes never enter memory
            // retrieval, provider-independent text budgets, or progress events.
            auto& active=messages.back();
            check(active.at("role")=="user" && active.at("content").is_string(),"image");
            auto text=std::move(active.at("content"));
            Json parts=Json::array();
            parts.push_back({{"type","text"},{"text",std::move(text)}});
            parts.push_back({{"type","image"},{"mimeType","image/jpeg"}});
            parts.back()["data"]=std::move(picture);
            active["content"]=std::move(parts);
            info["image"]=true;
        }
        auto scope = id(s);
        auto context = std::unique_ptr<aip_context,decltype(&aip_context_free)>(aip_context_new(),aip_context_free);
        check(context != nullptr,"provider");
        auto codec = [&](const Json& q) {
            return sdk(aip_context_call(context.get(),q.dump().c_str()),aip_free,"provider");
        };
        std::set<std::string> issued;
        Json usage = Json::object();
        int callsMade = 0;
        for (int round=0; round<6; ++round) {
            live();
            bool stream = s.value("stream",true);
            bool incremental = input.value("incremental",false);
            auto request = codec({{"op","request"},{"provider",mode},{"scope",scope},
                {"baseURL",s.at("baseURL")},{"model",s.at("model")},{"apiKey",s.at("apiKey")},
                {"messages",messages},{"system",plan.at("system")},{"tools",schemas},
                {"effort",plan.at("depth")},{"stream",stream}});
            progress("step", round == 0 ? "request" : "continue");
            Request req{"","POST",request.at("url"),request.at("headers"),request.at("body").dump(),{}};
            std::string text, pending;
            auto last = Clock::now()-100ms;
            auto flush = [&](){
                if (!pending.empty()) { progress("delta",pending); pending.clear(); last = Clock::now(); }
            };
            bool done = false;
            Json calls = Json::array();
            std::map<std::string,Json> results;
            auto execute = [&](const Json& call, bool early) {
                const auto key = field(call,"id",256);
                if (results.count(key)) return;
                auto valid = tool({{"op","validate"},{"tools",schemas},
                                   {"name",call.at("name")},{"arguments",call.at("arguments")}});
                auto binding = selected.at("bindings").at(call.at("name").get<std::string>());
                auto name = binding.at("name").get<std::string>();
                const auto& args = valid.at("arguments");
                auto remote = binding.value("source","") == "remote";
                if (early && (remote || name == "web_search")) return;
                check(issued.insert(key).second && ++callsMade <= 16, "loop");
                progress("tool",name);
                if (remote) {
                    if (!permit(peer.route.service.at("name"),name,args)) {
                        results[key] = {{"error","user_declined"}};
                    } else {
                        auto schema = catalog.at(binding.at("index").get<size_t>()).at("inputSchema");
                        auto out = rpc(peer,"tools/call",{{"name",name},{"arguments",args}},schema);
                        auto value = out.value("text","");
                        check(value.size() <= 64*1024,"large");
                        results[key] = {{"text",value},{"isError",out.value("isError",false)}};
                    }
                } else if (name == "web_search") {
                    auto query = field(args,"query",512);
                    if (!permit(search.service.at("name"),name,args)) {
                        results[key] = {{"error","user_declined"}};
                    } else {
                        auto q = search.service;
                        q["op"] = "request";
                        q["query"] = query;
                        q["numResults"] = 5;
                        auto spec = provider(q);
                        auto raw = buffer(search,{"","POST",spec.at("url"),spec.at("headers"),
                                                    spec.at("body").dump(),{}},4*1024*1024);
                        auto data = decode(raw,"provider");
                        Json hits = Json::array();
                        for (const auto& hit : data.at("results")) {
                            Json clean = Json::object();
                            for (auto k : {"title","url","publishedDate","text"}) {
                                if (hit.contains(k) && hit[k].is_string()) {
                                    auto str = hit[k].get<std::string>();
                                    if (str.size() > 3000) {
                                        size_t end = 3000;
                                        while (end && (static_cast<unsigned char>(str[end]) & 0xC0) == 0x80) --end;
                                        str.resize(end);
                                    }
                                    clean[k] = str;
                                }
                            }
                            hits.push_back(std::move(clean));
                            if (hits.size() == 5) break;
                        }
                        results[key] = std::move(hits);
                    }
                } else {
                    check(!valid.value("partial",false), "tool");
                    results[key] = localCall(name,args);
                }
            };
            auto consume = [&](const Json& fragment) {
                auto chunk = fragment.value("text","");
                text += chunk;
                pending += chunk;
                if (Clock::now() - last > 40ms || pending.size() > 8192) flush();
                if (fragment.contains("usage") && fragment["usage"].is_object())
                    usage.update(fragment["usage"]);
                if (fragment.contains("calls")) for (const auto& call : fragment.at("calls")) {
                    check(calls.size() < 16,"loop");
                    for (const auto& previous : calls) check(previous.at("id") != call.at("id"),"loop");
                    calls.push_back(call);
                    if (incremental) execute(call,true);
                }
                done |= fragment.value("done",false);
            };
            if (stream) {
                Json settings{{"provider",mode},{"scope",scope},{"incrementalTools",incremental}};
                std::unique_ptr<aip_stream,decltype(&aip_stream_free)> decoder(
                    aip_context_stream_new(context.get(),settings.dump().c_str()),aip_stream_free);
                check(decoder != nullptr,"provider");
                auto push = [&](const void* data, size_t size, int end) {
                    consume(sdk(aip_stream_push(decoder.get(),data,size,end),aip_free,"truncated"));
                };
                transfer(route,std::move(req),16*1024*1024,[&](std::string_view data) {
                    push(data.data(),data.size(),0);
                    return true;
                });
                push(nullptr,0,1);
            } else {
                auto bytes = buffer(route,std::move(req),8*1024*1024);
                consume(codec({{"op","parse"},{"provider",mode},{"scope",scope},{"data",decode(bytes,"provider")}}));
            }
            flush();
            check(done,"truncated");
            if (calls.empty()) {
                check(!text.empty(),"empty");
                info["usage"] = usage;
                info["rounds"] = round+1;
                info["calls"] = callsMade;
                return {{"text",text},{"info",info}};
            }
            Json normalized = Json::array();
            for (const auto& call : calls) normalized.push_back({{"id",call.at("id")},{"type","function"},
                {"function",{{"name",call.at("name")},{"arguments",call.at("arguments").dump()}}}});
            messages.push_back({{"role","assistant"},{"content",text},{"tool_calls",normalized}});
            auto next = agent({{"op","advance"},{"messages",messages},{"round_limit",6},{"call_limit",16}});
            check(next.value("action","") == "tools", "loop");
            for (const auto& call : calls) {
                live();
                execute(call,false);
                messages.push_back({{"role","tool"},{"name",call.at("name")},{"tool_call_id",call.at("id")},
                    {"content",results.at(call.at("id").get<std::string>()).dump()}});
            }
            progress("reset",Json());
        }
        fail("loop");
    }

    Json handle(const Json& input) {
        auto op = field(input,"op",40);
        if (op=="config" || op=="proxy.save" || op=="service.save" || op=="routes" ||
            op=="proxy.delete" || op=="service.delete") return update(host,input,op);
        if (op=="read" || op=="write" || op=="erase") {
            auto name = recordName(input);
            Lock guard(storageMutex);
            if (op == "read") {
                auto raw = host.read(name);
                return raw.empty() ? Json() : decode(raw,"vault");
            }
            if (op == "write") {
                auto raw = input.at("value").dump();
                check(raw.size() <= 10*1024*1024, "large");
                host.write(name,raw);
            } else host.erase(name);
            return true;
        }
        if (op=="image.clear") {photo::discard(id(input,"token"));return true;}
        if (op=="chat") return chat(input);
        if (op=="catalog") return plugins(input);
        if (op=="registry.check") return privateCatalog(input);
        if (op=="probe") return probe(input);
        if (op=="mcp") {
            Peer peer{};
            peer.route = resolve(host,id(input,"serviceId"));
            Json names = Json::array();
            for (const auto& item : discover(peer)) names.push_back(item["name"]);
            return {{"tools",names}};
        }
        if (op=="research" || op=="merge" || op=="retrieve" || op=="topic") return agent(input);
        fail("invalid");
    }
};

} // namespace

std::string run(Host& host, std::string_view input) {
    std::string key;
    Json reply = Json::object();
    std::shared_ptr<Work> w;
    try {
        check(input.size() <= 12*1024*1024, "large");
        auto payload = decode(input);
        key = id(payload);
        w = std::make_shared<Work>();
        {
            Lock guard(activeMutex);
            check(active.size() < 20 && active.emplace(key,w).second, "concurrency");
        }
        Task task{host,key,w};
        reply["value"] = task.handle(payload);
        reply["ok"] = true;
    } catch (const Failure& e) {
        reply = {{"ok",false},{"error",e.code},{"status",e.status}};
    } catch (const Json::exception&) {
        reply = {{"ok",false},{"error","invalid"}};
    } catch (const std::exception&) {
        reply = {{"ok",false},{"error","vault"}};
    } catch (...) {
        reply = {{"ok",false},{"error","internal"}};
    }
    {
        Lock guard(activeMutex);
        auto it = active.find(key);
        if (it != active.end() && it->second == w) active.erase(it);
    }
    reply["id"] = key;
    return reply.dump(-1,' ',false,Json::error_handler_t::replace);
}

void cancel(const std::string& id) {
    Lock guard(activeMutex);
    auto it = active.find(id);
    if (it != active.end()) {
        auto& work = *it->second;
        Lock guard2(work.mutex);
        work.cancelled = true;
        work.signal.notify_all();
    }
}

bool answer(const std::string& id, const std::string& challenge, bool approve) {
    Lock guard(activeMutex);
    auto it = active.find(id);
    if (it == active.end()) return false;
    auto& w = *it->second;
    Lock guard2(w.mutex);
    if (w.challenge.empty() || w.challenge != challenge || w.decision != 0 || w.cancelled) return false;
    w.decision = approve ? 1 : -1;
    w.signal.notify_all();
    return true;
}
} // namespace vey::client
