// SPDX-License-Identifier: MIT
#pragma once

#include <algorithm>
#include <charconv>
#include <chrono>
#include <cstdint>
#include <limits>
#include <nlohmann/json.hpp>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace im {
using J = nlohmann::json;
using S = std::string;
using View = std::string_view;
using Int = std::int64_t;
constexpr size_t KiB = 1024;
constexpr size_t max_packet = 8192 * KiB;
constexpr Int latest_ms = 253402300799999LL;
constexpr int max_attempts = 5;

struct Error {
    const char *code;
};
inline void check(bool condition, const char *code = "invalid_input") {
    if (!condition) throw Error{code};
}

inline bool starts(View value, View prefix) {
    return value.substr(0, prefix.size()) == prefix;
}
inline bool ends(View value, View suffix) {
    return value.size() >= suffix.size() && value.substr(value.size() - suffix.size()) == suffix;
}
inline bool one(View s, std::initializer_list<View> set) {
    return std::find(set.begin(), set.end(), s) != set.end();
}
inline bool digit(unsigned char ch) {
    return ch >= '0' && ch <= '9';
}
inline bool alnum(unsigned char ch) {
    return digit(ch) || (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z');
}
inline bool decimal(View value) {
    return !value.empty() && std::all_of(value.begin(), value.end(), digit);
}
inline bool safe(View s, size_t cap = 512) {
    return !s.empty() && s.size() <= cap &&
           std::none_of(s.begin(), s.end(), [](unsigned char c) { return c <= 32 || c == 127; });
}
inline bool token(View s, View punctuation = "-_.", size_t cap = 128) {
    return !s.empty() && s != "." && s != ".." && s.size() <= cap &&
           std::all_of(s.begin(), s.end(),
                       [&](unsigned char c) { return alnum(c) || punctuation.find(c) != View::npos; });
}
inline Int number(View value, Int lo, Int hi) {
    Int result = 0;
    check(!value.empty(), "invalid_number");
    auto end = value.data() + value.size();
    auto parsed = std::from_chars(value.data(), end, result);
    check(parsed.ec == std::errc{} && parsed.ptr == end && result >= lo && result <= hi,
          "invalid_number");
    return result;
}

inline const J &field(const J &o, const char *key) {
    static const J none;
    auto it = o.find(key);
    return it == o.end() ? none : *it;
}
inline S str(const J &o, const char *k, S fallback = {}) {
    const auto &v = field(o, k);
    if (v.is_null()) return fallback;
    check(v.is_string(), "invalid_string");
    return v.get<S>();
}
inline S identifier(const J &o, const char *k) {
    const auto &v = field(o, k);
    if (v.is_number_integer()) return v.dump();
    return str(o, k);
}
inline Int integer(const J &o, const char *k, Int fallback, Int lo = 0, Int hi = latest_ms) {
    const auto &v = field(o, k);
    if (v.is_null()) return fallback;
    check(v.is_number_integer() && v >= lo && v <= hi, "invalid_number");
    return v.get<Int>();
}
inline bool flag(const J &o, const char *k, bool fallback = false) {
    const auto &v = field(o, k);
    if (v.is_null()) return fallback;
    check(v.is_boolean(), "invalid_boolean");
    return v.get<bool>();
}
inline J parse(const char *json) {
    check(json);
    View raw(json);
    check(!raw.empty() && raw.size() <= max_packet, "packet_limit");
    std::vector<std::set<S, std::less<>>> keys;
    auto validate = [&](int depth, J::parse_event_t event, J &value) {
        check(depth >= 0 && depth <= 64, "packet_limit");
        if (event == J::parse_event_t::object_start)
            keys.emplace_back();
        else if (event == J::parse_event_t::object_end)
            keys.pop_back();
        else if (event == J::parse_event_t::key)
            check(!keys.empty() && keys.back().insert(value.get_ref<const S &>()).second,
                  "duplicate_key");
        return true;
    };
    J result = J::parse(raw.begin(), raw.end(), validate);
    check(result.is_object());
    return result;
}

struct Scope {
    S provider, account;
    Int now;
    explicit Scope(const J &q) : provider(str(q, "provider")), account(str(q, "account")) {
        check(one(provider, {"telegram", "slack", "matrix"}), "unknown_provider");
        check(token(account, "-_.:", 256), "invalid_account");
        auto wall = std::chrono::system_clock::now().time_since_epoch();
        now = integer(q, "nowMs", std::chrono::duration_cast<std::chrono::milliseconds>(wall).count());
    }
};

inline Int slack_stamp(View ts) {
    auto dot = ts.find('.');
    check(dot != View::npos && decimal(ts.substr(0, dot)) && decimal(ts.substr(dot + 1)) &&
              ts.size() - dot <= 10,
          "invalid_timestamp");
    auto millis = S(ts.substr(dot + 1, 3));
    millis.resize(3, '0');
    return number(ts.substr(0, dot), 0, latest_ms / 1000) * 1000 + number(millis, 0, 999);
}
inline bool later(View a, View b) {
    if (a.empty()) return false;
    if (b.empty()) return true;
    auto i = a.find('.'), j = b.find('.');
    if (i != j) return i > j;
    return a > b;
}

inline void valid_room(const Scope &s, View room) {
    check(safe(room), "invalid_room");
    if (s.provider == "telegram") {
        if (room.front() == '@')
            check(token(room.substr(1), "_", 64), "invalid_room");
        else
            check(number(room, -9007199254740991LL, 9007199254740991LL) != 0, "invalid_room");
    } else if (s.provider == "slack")
        check(token(room, "-_"), "invalid_room");
    else
        check(room.front() == '!' && room.size() > 1 && room.size() <= 255, "invalid_room");
}
inline void valid_thread(const Scope &s, View thread) {
    if (thread.empty()) return;
    check(safe(thread), "invalid_thread");
    if (s.provider == "telegram")
        number(thread, 1, 2147483647);
    else if (s.provider == "slack")
        slack_stamp(thread);
    else
        check(thread.front() == '$' && thread.size() > 1, "invalid_thread");
}
inline void valid_text(const Scope &s, View text, bool outgoing) {
    check(!text.empty() && text.find('\0') == View::npos &&
              std::any_of(text.begin(), text.end(), [](unsigned char c) { return c > 32 && c != 127; }),
          "empty_text");
    check(text.size() <= 160 * KiB, "text_limit");
    if (!outgoing) return;
    size_t characters = 0;
    for (unsigned char c : text)
        if ((c & 0xc0) != 0x80) ++characters;
    if (s.provider == "telegram") check(characters <= 4096, "text_limit");
    if (s.provider == "slack") check(characters <= 40000, "text_limit");
    if (s.provider == "matrix") check(J(text).dump().size() <= 48 * KiB, "text_limit");
}
inline S percent(View text) {
    static constexpr char hex[] = "0123456789ABCDEF";
    S result;
    result.reserve(text.size());
    for (unsigned char c : text) {
        if (alnum(c) || c == '_' || c == '-' || c == '.' || c == '~')
            result += char(c);
        else {
            result += '%';
            result += hex[c >> 4];
            result += hex[c & 15];
        }
    }
    return result;
}

inline S root(const Scope &s, const J &q) {
    S url = str(q, "baseURL");
    if (url.empty()) {
        if (s.provider == "telegram") url = "https://api.telegram.org";
        if (s.provider == "slack") url = "https://slack.com";
    }
    check(starts(url, "https://") && url.size() <= 2048, "invalid_url");
    check(std::all_of(url.begin(), url.end(),
                      [](unsigned char c) {
                          return c > 32 && c < 127 && View("@?#%\\").find(c) == View::npos;
                      }),
          "invalid_url");
    while (url.size() > 8 && url.back() == '/')
        url.pop_back();
    auto split = url.find('/', 8);
    auto authority = url.substr(8, split - 8);
    auto colon = authority.find(':');
    auto host = authority.substr(0, colon);
    check(token(host, ".-", 253) && host.front() != '.' && host.back() != '.' &&
              host.find("..") == S::npos,
          "invalid_url");
    if (colon != S::npos) number(View(authority).substr(colon + 1), 1, 65535);
    if (split != S::npos) {
        auto path = url.substr(split) + "/";
        check(token(path, "/-_.~", 2048) && path.find("/./") == S::npos &&
                  path.find("/../") == S::npos && path.find("//") == S::npos,
              "invalid_url");
    }
    if (s.provider == "slack" && !ends(url, "/api")) url += "/api";
    if (s.provider == "matrix" && !ends(url, "/_matrix/client/v3")) url += "/_matrix/client/v3";
    return url;
}

inline J http(const Scope &s, const J &q, S method, const S &path, J body = nullptr) {
    auto url = root(s, q);
    auto key = str(q, "apiKey");
    check(safe(key, 8192) &&
              std::all_of(key.begin(), key.end(), [](unsigned char c) { return c < 127; }),
          "invalid_credential");
    J headers = {{"Accept", "application/json"}};
    if (s.provider == "telegram") {
        auto colon = key.find(':');
        check(colon != S::npos && decimal(View(key).substr(0, colon)) &&
                  token(View(key).substr(colon + 1), "-_", 512),
              "invalid_credential");
        url += "/bot" + key;
    } else
        headers["Authorization"] = "Bearer " + key;
    if (!body.is_null()) headers["Content-Type"] = "application/json";
    return {{"ok", true},
            {"method", std::move(method)},
            {"url", url + path},
            {"headers", std::move(headers)},
            {"body", std::move(body)}};
}
} // namespace im
