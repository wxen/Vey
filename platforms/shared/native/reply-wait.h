// SPDX-License-Identifier: MIT
#pragma once
#include <chrono>

namespace vey::client {

// One model round. Only a later accepted read can advance the waiting line.
// No provider fields, payloads or timer callbacks are needed.
class ReplyWait {
    using Clock=std::chrono::steady_clock;
    enum class Next { first, more, retired };
    Next next;
    Clock::time_point due{};
public:
    explicit ReplyWait(bool eligible):next(eligible?Next::first:Next::retired){}
    bool active() const {return next!=Next::retired;}
    const char* accepted(Clock::time_point arrival,bool waiting) {
        if(!waiting)next=Next::retired;
        if(!active())return nullptr;
        if(next==Next::first) {
            due=arrival+std::chrono::seconds(8);
            next=Next::more;
            return "responseData";
        }
        if(arrival<due)return nullptr;
        next=Next::retired;
        return "responseDataMore";
    }
};

} // namespace vey::client
