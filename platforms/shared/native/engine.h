// SPDX-License-Identifier: MIT
#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <nlohmann/json.hpp>

namespace vey::client {

using Json = nlohmann::json;
using Bytes = std::string;
using Sink = std::function<bool(std::string_view)>;

struct Request {
    std::string id;
    std::string method;
    std::string url;
    Json headers;
    Bytes body;
    std::string proxy;
    bool localChat=false;
    bool modelRequest=false;
    // Zero preserves host defaults. A positive value is native-only and
    // bounded by the remaining wall time of an approved sustained answer.
    int timeoutMillis=0;
    bool modelDiscovery=false;
    // Only for a credential-free GET of an approved public article.
    bool publicPage=false;
    bool acceptsModelError() const { return modelRequest || modelDiscovery; }
};

inline constexpr size_t modelErrorLimit=8192;

struct Response {
    int status = 0;
    // Set only for the outer CONNECT response, never the origin status.
    int proxyStatus = 0;
    std::string error;
    std::string session;
    // Transient, bounded model rejection body. Never passed to the stream
    // decoder, web view, event log, or saved history.
    Bytes modelError{};
    // Canonical media type of a complete, validated public page only.
    std::string pageMime{};
};

// All methods run on worker threads. request() must call the sink synchronously,
// only for 2xx response bytes, and must not follow redirects.
class Host {
public:
    // Optional on-device text check. No network, disk writes or prompt edits.
    std::function<bool(std::string_view)> restricted;
    // Optional worker-side request for ONE delayed UI callback. Only the
    // opaque ticket and ID cross threads. Never carry a native address.
    std::function<bool(const std::string&,uint64_t)> deferDelta;
    // Opt in to a separate, credential-free text statistics conversation.
    virtual bool offlineDemo() const {return false;}
    virtual ~Host() = default;
    virtual bool localHTTP() const {return false;}
    virtual Bytes read(const std::string& name) = 0;
    virtual void write(const std::string& name, const Bytes& plaintext) = 0;
    virtual void erase(const std::string& name) = 0;
    virtual void emit(const Json& event) = 0;
    virtual bool offlineCalculator() const {return false;}
    virtual Response request(const Request&, const Sink&, const std::atomic_bool& cancelled) = 0;
};

// A request has one terminal reply and zero or more progress events, all with
// the same id. Hosts deliver cancel() independently of the worker queue.
std::string run(Host&, std::string_view input);
// Only a serial UI queue may deliver, either directly or by committing
// a checked copy. A staging worker can only prepare, never claim bytes.
enum class DeltaPass { direct, main, stage, commit };
enum class DeltaStatus { stale, retry, ready, background, staged };
DeltaStatus takeDelta(const std::string& id,uint64_t ticket,
    const std::function<bool(std::string_view)>& restricted,
    const std::function<bool(const std::string&)>& prepare,DeltaPass pass=DeltaPass::direct);
void cancel(const std::string& id);
bool answer(const std::string& id, const std::string& challenge, bool approve);

} // namespace vey::client
