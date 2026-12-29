// SPDX-License-Identifier: MIT
#pragma once
#include <algorithm>
#include <charconv>
#include <chrono>
#include <cstdint>
#include <limits>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>
#include <nlohmann/json.hpp>

namespace vey::windows::recording {
using Json=nlohmann::json;
using Time=std::int64_t;
constexpr Time forever=std::numeric_limits<Time>::max();
constexpr int rate=16000, maxSamples=60*rate;
constexpr auto retention="voice_retention_v1";
constexpr std::string_view prefix="voice1_";
struct Error {const char* code;};
inline void require(bool ok,const char* code="invalid") {if (!ok) throw Error{code};}
inline Time now() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
}
inline bool token(std::string_view key,size_t length) {
    return key.size()==length && key.find_first_not_of("0123456789abcdef")==std::string_view::npos;
}
inline int number(const Json& value) {
    require(value.is_number_integer() && value>=0 && value<=2147483647);
    return value.get<int>();
}
inline bool ordinary(const Json& input) {
    for (auto key : {"temporary","private","localOnly"})
        if (!input.contains(key) || input[key]!=false) return false;
    for (auto key : {"privateMode","calculator","offlineDemo"})
        if (input.contains(key) && input[key]!=false) return false;
    return true;
}

struct Take {
    // PCM16 LE, mono, 16 kHz. The bytes never become a JSON value.
    std::string bytes;
    bool partial=false;
    Take()=default;
    explicit Take(std::string data):bytes(std::move(data)) {}
    Take(const Take&)=delete;
    Take& operator=(const Take&)=delete;
    ~Take() {
        volatile char* p=bytes.data();
        for (size_t i=0;i<bytes.size();i++) p[i]=0;
    }
    int count() const {return static_cast<int>(bytes.size()/2);}
    bool valid() const {
        return !bytes.empty() && bytes.size()<=2*maxSamples && bytes.size()%2==0;
    }
};

struct Clip {
    std::string key;
    Time saved;
    int samples;
    bool partial;
    Time expires(int minutes) const {return minutes?saved+60000LL*minutes:forever;}
    static std::optional<Clip> parse(const std::string& key) {
        std::string_view rest(key);
        if (key.size()>80 || rest.substr(0,prefix.size())!=prefix) return {};
        rest.remove_prefix(prefix.size());
        auto field=[&](auto& value) {
            auto n=rest.find('_');
            if (n==rest.npos || !n || rest.front()<'1' || rest.front()>'9') return false;
            auto r=std::from_chars(rest.data(),rest.data()+n,value);
            if (r.ec!=std::errc{} || r.ptr!=rest.data()+n) return false;
            rest.remove_prefix(n+1);
            return true;
        };
        Time stamp;
        int count;
        if (!field(stamp) || stamp>8640000000000000LL || !field(count) || count>maxSamples ||
            (rest.substr(0,2)!="1_" && rest.substr(0,2)!="0_") || !token(rest.substr(2),32)) return {};
        return Clip{key,stamp,count,rest.front()=='1'};
    }
};

struct Page {
    Time next=forever;
    int minutes=0;
    bool removed=false;
    std::vector<Clip> clips;
    Json rows(size_t offset,bool retry) const {
        if (offset>=clips.size()) offset=0;
        Json list=Json::array();
        for (size_t i=offset;i<clips.size() && i<offset+40;i++) {
            const auto& c=clips[i];
            list.push_back({{"clip",c.key},{"saved",c.saved},{"samples",c.samples},{"partial",c.partial}});
        }
        const bool more=offset+list.size()<clips.size();
        return Json{{"offset",offset},{"minutes",minutes},{"more",more},{"retry",retry},{"rows",std::move(list)}};
    }
};

// All storage calls are serialized by a single worker, including maintenance.
// The existing WindowsHost binds each encrypted blob to its record name.
template<class Store> class Library {
    Store& store;
public:
    explicit Library(Store& backend):store(backend) {}
    int period() {
        const auto value=store.read(retention);
        if (value.empty() && !store.exists(retention)) return 0;
        int minutes=-1;
        auto r=std::from_chars(value.data(),value.data()+value.size(),minutes);
        require(r.ec==std::errc{} && minutes>=0 && value==std::to_string(minutes),"recording_io");
        return minutes;
    }
    void setPeriod(int minutes,int previous,bool confirmed) {
        require(minutes>=0 && previous==period() &&
                (!minutes || (previous && minutes>=previous) || confirmed));
        if (minutes==previous) return;
        store.write(retention,std::to_string(minutes));
        require(period()==minutes,"recording_io");
    }
    Clip save(const Take& take,Time stamp) {
        require(take.valid(),"recording_io");
        auto c=Clip::parse(std::string(prefix)+std::to_string(stamp)+"_"+std::to_string(take.count())+
                           (take.partial?"_1_":"_0_")+store.nonce());
        require(c.has_value() && !store.exists(c->key),"recording_io");
        try {
            store.write(c->key,take.bytes);
            Take check(store.read(c->key));
            require(take.bytes==check.bytes,"recording_io");
        } catch (...) {
            store.erase(c->key);
            throw;
        }
        return std::move(*c);
    }
    void remove(const Clip& clip) {
        store.erase(clip.key);
        require(!store.exists(clip.key),"recording_io");
    }
    Time read(const Clip& clip,Take& take,Time at) {
        auto expires=clip.expires(period());
        if (expires<=at) {remove(clip);throw Error{"recording_io"};}
        take.bytes=store.read(clip.key);
        require(take.valid() && take.count()==clip.samples,"recording_io");
        take.partial=clip.partial;
        return expires;
    }
    Page refresh(Time at,bool visible) {
        Page page;
        page.minutes=period();
        if (!visible && !page.minutes) return page;
        bool failed=false;
        for (const auto& name : store.names()) {
            auto c=Clip::parse(name);
            if (!c) continue;
            auto expires=c->expires(page.minutes);
            if (expires<=at) {
                try {
                    remove(*c);
                    page.removed=true;
                } catch (...) {failed=true;}
            } else {
                page.next=std::min(page.next,expires);
                if (visible) page.clips.push_back(std::move(*c));
            }
        }
        require(!failed,"recording_io");
        if (visible) std::sort(page.clips.begin(),page.clips.end(),[](const Clip& a,const Clip& b) {
            return a.saved!=b.saved?a.saved>b.saved:a.key>b.key;
        });
        return page;
    }
};
} // namespace vey::windows::recording
