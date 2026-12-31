// SPDX-License-Identifier: MIT
#pragma once
#include <cstddef>
#include <string>
#include <string_view>
#include <algorithm>
#include <cstring>
#include <vector>
#include <utility>

namespace vey::history {
// ASCII case folding leaves UTF-8 offsets unchanged. Compile once per scan,
// then find a literal without copying the body or backtracking in it.
class Phrase {
    std::string term;
    std::vector<std::size_t> fallback;
    static char fold(char c) { return c >= 'A' && c <= 'Z' ? char(c + 'a' - 'A') : c; }
public:
    explicit Phrase(std::string value) : term(std::move(value)), fallback(term.size()) {
        for(auto &c:term)c=fold(c);
        for(std::size_t i=1,k=0;i<term.size();++i) {
            while(k&&term[i]!=term[k])k=fallback[k-1];
            if(term[i]==term[k])++k;
            fallback[i]=k;
        }
    }
    std::size_t size() const {return term.size();}
    template<class Check> std::size_t find(std::string_view text,Check active) const {
        if(term.empty()||text.size()<term.size())return text.npos;
        const auto first=term.front();
        const auto alt=first>='a'&&first<='z'?char(first+'A'-'a'):first;
        std::size_t k=0;
        for(std::size_t begin=0;begin<text.size();begin+=4096) {
            if((begin&65535)==0)active();
            const auto size=std::min<std::size_t>(4096,text.size()-begin);
            // Library-wide scans usually have no match. Skip blocks without
            // a possible first byte, unless a match crosses the boundary.
            if(!k&&!std::memchr(text.data()+begin,first,size)&&
               (alt==first||!std::memchr(text.data()+begin,alt,size)))continue;
            for(std::size_t i=begin;i<begin+size;++i) {
                const auto ch=fold(text[i]);
                while(k&&ch!=term[k])k=fallback[k-1];
                if(ch==term[k]&&++k==term.size())return i+1-k;
            }
        }
        return text.npos;
    }
};
}
