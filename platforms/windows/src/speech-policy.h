// SPDX-License-Identifier: MIT
#pragma once
#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>

namespace vey::windows::speech {
inline bool takePrefix(std::wstring_view& text,std::wstring_view prefix) {
    const auto lower=[](wchar_t c) {return c>=L'A' && c<=L'Z' ? c+(L'a'-L'A') : c;};
    if (text.size()<prefix.size()) return false;
    for (std::size_t i=0;i<prefix.size();++i) if (lower(text[i])!=lower(prefix[i])) return false;
    text.remove_prefix(prefix.size());
    return true;
}

// SAPI has no universal offline flag. Require a recognized desktop voice
// registration and a system speech data path for automatic and private use.
// Read registration metadata only. Do not open the path supplied by a token.
inline bool desktopPack(std::wstring_view token,bool microsoft,std::wstring_view data,
                        std::wstring_view windowsDirectory) {
    if (!microsoft || !takePrefix(token,LR"(HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech\Voices\Tokens\)") ||
        (!takePrefix(token,L"TTS_MS_") && !takePrefix(token,L"MSTTS_V110_")) ||
        token.empty() || token.find_first_of(L"\\/:")!=std::wstring_view::npos) return false;
    if (!takePrefix(data,L"%windir%") && !takePrefix(data,L"%systemroot%") &&
        (windowsDirectory.size()<3 || windowsDirectory[1]!=L':' || !takePrefix(data,windowsDirectory))) return false;
    if (!takePrefix(data,LR"(\Speech\Engines\TTS\)") &&
        !takePrefix(data,LR"(\Speech_OneCore\Engines\TTS\)")) return false;
    return !data.empty() && data.front()!=L'\\' && data.find_first_of(L"/:%")==std::wstring_view::npos &&
           data.find(L"..")==std::wstring_view::npos;
}

inline bool permitted(bool automatic,bool temporary,bool recognized) {
    if (temporary && automatic) return false;
    return recognized || (!automatic && !temporary);
}

// Timer messages can still be queued after KillTimer. A fresh token also
// distinguishes a second reading of the same reply from its predecessor.
class Playback {
    std::string request;
    std::uintptr_t timerId=0;
    std::uintptr_t serial=0x560000;
public:
    std::uintptr_t start(const std::string& id) {
        request=id;
        if (!++serial) ++serial;
        return timerId=serial;
    }
    bool owns(std::uintptr_t id) const {return id && id==timerId;}
    bool matches(const std::string& id) const {return timerId && request==id;}
    std::uintptr_t timer() const {return timerId;}
    std::string retire() {
        timerId=0;
        std::string old;
        old.swap(request);
        return old;
    }
};
} // namespace vey::windows::speech
