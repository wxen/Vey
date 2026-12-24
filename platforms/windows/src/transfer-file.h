// SPDX-License-Identifier: MIT
#pragma once
#include <string_view>

namespace vey::windows::transfer {
inline constexpr std::size_t limit = 1'400'000;
inline constexpr std::string_view prefix =
    "eyJhbGciOiJkaXIiLCJlbmMiOiJBMjU2R0NNIiwidHlwIjoidmV5LXRyYW5zZmVyK2p3ZSJ9..";

inline bool protectedName(std::wstring_view name) {
    while (!name.empty() && (name.back()==L' ' || name.back()==L'.')) name.remove_suffix(1);
    auto ends=[&](std::wstring_view suffix){
        if (name.size()<suffix.size()) return false;
        const auto tail=name.substr(name.size()-suffix.size());
        for (size_t i=0;i<tail.size();++i) {
            auto c=tail[i];
            if(c>=L'A' && c<=L'Z') c+=L'a'-L'A';
            if(c!=suffix[i]) return false;
        }
        return true;
    };
    return ends(L".veytransfer") || ends(L".veytransfer.txt");
}
inline bool containsEnvelope(std::string_view data) {
    return data.find(prefix)!=std::string_view::npos;
}

// The picker handles encrypted ASCII only. Authentication is performed by Web Crypto.
inline bool valid(std::string_view text) {
    constexpr auto ivEnd = prefix.size() + 16;
    if (text.size() > limit || text.size() <= ivEnd + 24 || text.substr(0, prefix.size()) != prefix)
        return false;
    const auto tagStart = text.size() - 23;
    if (text[ivEnd] != '.' || text[tagStart] != '.') return false;
    for (auto i = prefix.size(); i < text.size(); ++i) {
        const auto c = text[i];
        if (i == ivEnd || i == tagStart || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
            || (c >= '0' && c <= '9') || c == '-' || c == '_') continue;
        return false;
    }
    return true;
}
} // namespace vey::windows::transfer
