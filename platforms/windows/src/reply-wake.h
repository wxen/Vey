// SPDX-License-Identifier: MIT
#pragma once
#include <cstdint>
#include <map>
#include <mutex>
#include <string>

namespace vey::windows {
// At most one wake message and one window timer per queue. Neither carries
// text or an address. A ticket is checked again by the native coordinator.
class ReplyWake {
    std::mutex mutex;
    std::map<std::string,uint64_t> tickets;
    bool closing=false;
public:
    template<typename Post>
    bool request(const std::string& id,uint64_t ticket,Post post) {
        std::lock_guard<std::mutex> guard(mutex);
        if(closing)return false;
        const bool first=tickets.empty();
        auto at=tickets.find(id);
        if(at!=tickets.end()){
            if(at->second<ticket)at->second=ticket;
            return true;
        }
        if(tickets.size()>=20)return false;
        tickets.emplace(id,ticket);
        if(!first||post())return true;
        tickets.clear();
        return false;
    }
    std::map<std::string,uint64_t> take() {
        std::map<std::string,uint64_t> next;
        std::lock_guard<std::mutex> guard(mutex);
        next.swap(tickets);
        return next;
    }
    void close() {
        std::lock_guard<std::mutex> guard(mutex);
        closing=true;
        tickets.clear();
    }
};
} // namespace vey::windows
