// SPDX-License-Identifier: MIT
#pragma once
#include "engine.h"
#include <cstddef>
#include <utility>

namespace vey::client::page {
inline constexpr size_t byteLimit = 1'400'000;
inline constexpr int timeoutMillis = 20'000;
inline constexpr std::string_view accept = "text/html,text/plain";

// Hosts apply this independent of the caller's source, turn and consent checks.
inline bool destination(std::string_view url) {
    if (url.size() > 512 || url.substr(0, 8) != "https://" ||
        url.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-.:/_~") != url.npos ||
        url.find("/..") != url.npos || url.find("/./") != url.npos || url.substr(url.size() - 2) == "/.")
        return false;
    url.remove_prefix(8);
    std::string name(url.substr(0, url.find('/')));
    if (name.size() > 253 || name.find('.') == name.npos) return false;
    for (auto& c : name) if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
    std::string_view host(name);
    constexpr auto letters = "abcdefghijklmnopqrstuvwxyz";
    for (;;) {
        auto end = host.find('.');
        const auto label = host.substr(0, end);
        if (label.empty() || label.size() > 63 || label.front() == '-' || label.back() == '-' ||
            label.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789-") != label.npos ||
            label.substr(0, 4) == "xn--") return false;
        if (end == host.npos) break;
        host.remove_prefix(end + 1);
    }
    for (auto suffix : {"alt","arpa","corp","example","home","internal","intranet","invalid",
                        "lan","local","localdomain","localhost","onion","private","test"})
        if (host == suffix) return false;
    return host.size() >= 2 && host.find_first_not_of(letters) == host.npos;
}

inline bool permitted(const Request& request) {
    return request.publicPage && !request.localChat && !request.acceptsModelError() &&
           request.method == "GET" && request.body.empty() && request.proxy.empty() &&
           request.timeoutMillis >= 0 && request.headers.is_object() && request.headers.size() == 1 &&
           request.headers.contains("Accept") && request.headers.at("Accept") == accept.data() &&
           destination(request.url);
}

// Inspect network-order bytes at the socket boundary. Exclude multicast and
// every special-purpose range, including shared, documentation and transition
// ranges in the IANA IPv4 and IPv6 special-purpose address registries.
inline bool publicAddress(const unsigned char* bytes, size_t length) noexcept {
    if (!bytes || (length != 4 && length != 16)) return false;
    const auto a = bytes[0], b = bytes[1], c = bytes[2];
    if (length == 4) {
        if (a == 0 || a == 10 || a == 127 || a >= 224) return false;
        if (a == 100 && (b & 0xc0) == 0x40) return false;
        if (a == 169 && b == 254) return false;
        if (a == 172 && (b & 0xf0) == 16) return false;
        if (a == 192 && ((b == 0 && (c == 0 || c == 2)) || b == 168 ||
            (b == 31 && c == 196) || (b == 52 && c == 193) ||
            (b == 88 && c == 99) || (b == 175 && c == 48))) return false;
        if (a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100))) return false;
        return !(a == 203 && b == 0 && c == 113);
    }
    // Only ordinary IPv6 global unicast within 2000::/3.
    if ((a & 0xe0) != 0x20 || (a == 0x20 && b == 2)) return false;
    if (a == 0x20 && b == 1 && (c < 2 || (c == 0x0d && bytes[3] == 0xb8))) return false;
    if (a == 0x26 && b == 0x20 && c == 0 && bytes[3] == 0x4f &&
        bytes[4] == 0x80 && bytes[5] == 0) return false;
    return !(a == 0x3f && b == 0xff && c < 0x10);
}

inline std::string_view trim(std::string_view value) {
    auto head = value.find_first_not_of(" \t");
    if (head == value.npos) return {};
    return value.substr(head, value.find_last_not_of(" \t") - head + 1);
}
inline bool same(std::string_view token, std::string_view lowercase) {
    if (token.size() != lowercase.size()) return false;
    for (size_t i = 0; i < token.size(); ++i) {
        char c = token[i];
        if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
        if (c != lowercase[i]) return false;
    }
    return true;
}

struct Format {
    std::string_view mime;
    bool ascii = false;
};

inline Format format(std::string_view type, std::string_view encoding) {
    if (!encoding.empty() && !same(trim(encoding), "identity")) return {};
    const auto separator = type.find(';');
    auto mime = trim(type.substr(0, separator));
    Format result;
    if (same(mime, "text/html")) result.mime = "text/html";
    else if (same(mime, "text/plain")) result.mime = "text/plain";
    else return {};
    if (separator == type.npos) return result;
    const auto arg = trim(type.substr(separator + 1));
    const auto eq = arg.find('=');
    if (eq == arg.npos || !same(trim(arg.substr(0, eq)), "charset")) return {};
    auto charset = trim(arg.substr(eq + 1));
    if (charset.size() >= 2 && charset.front() == '"' && charset.back() == '"')
        charset = charset.substr(1, charset.size() - 2);
    result.ascii = same(charset,"us-ascii") || same(charset,"ascii");
    if (!result.ascii && !same(charset,"utf-8") && !same(charset,"utf8")) return {};
    return result;
}

// The parser consumes one complete UTF-8 page. Withhold all bytes from
// the normal sink until the declared encoding and final scalar agree.
inline bool text(std::string_view data, bool ascii) noexcept {
    const auto* ptr = reinterpret_cast<const unsigned char*>(data.data());
    for (size_t i = 0; i < data.size();) {
        auto first = ptr[i++];
        if (first == 0) return false;
        if (first < 0x80) continue;
        if (ascii || first < 0xc2 || first > 0xf4) return false;
        unsigned remaining = first < 0xe0 ? 1 : first < 0xf0 ? 2 : 3;
        if (remaining > data.size() - i) return false;
        if ((first == 0xe0 && ptr[i] < 0xa0) || (first == 0xed && ptr[i] > 0x9f) ||
            (first == 0xf0 && ptr[i] < 0x90) || (first == 0xf4 && ptr[i] > 0x8f)) return false;
        while (remaining--) if ((ptr[i++] & 0xc0) != 0x80) return false;
    }
    return true;
}

class Payload {
    Bytes data;
    bool overflow = false;
public:
    bool append(std::string_view chunk) {
        if (chunk.size() > byteLimit - data.size()) overflow = true;
        if (!overflow) data.append(chunk);
        return !overflow;
    }

    Response deliver(int status, std::string error, Format type, const Sink& receive,
                     const std::atomic_bool& cancelled) const {
        if (cancelled) return {status,0,"cancelled",{}};
        if (overflow) return {status,0,"large",{}};
        if (!error.empty() || status < 200 || status >= 300) return {status,0,std::move(error),{}};
        if (status != 200 || type.mime.empty() || !text(data, type.ascii))
            return {status,0,"page_type",{}};
        if (cancelled || (!data.empty() && !receive(data))) return {status,0,cancelled ? "cancelled" : "network",{}};
        return {status,0,{}, {}, {}, std::string(type.mime)};
    }
};
} // namespace vey::client::page
