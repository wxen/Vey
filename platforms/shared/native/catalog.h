// SPDX-License-Identifier: MIT
#pragma once
#include "catalog-characters.h"
#include "catalog-offline.h"
#include <algorithm>
#include <array>
#include <cstdint>
#include <iterator>
#include <set>
#include <string>
#include <string_view>
#include <vector>
#include <nlohmann/json.hpp>

namespace vey::catalog {

using Json=nlohmann::json;
using Version=std::array<unsigned,3>;
constexpr size_t maxBytes=512*1024;
constexpr size_t maxEntries=128;

template<size_t N>
inline bool in(std::uint32_t cp,const std::uint32_t (&edges)[N]) {
    return (std::upper_bound(std::begin(edges),std::end(edges),cp)-edges)%2==1;
}

// Match sdk/catalog.py clean(): lengths are Unicode scalar values, and
// category C is excluded even where a platform's locale would allow it.
inline bool label(const Json& value,size_t max) {
    if(!value.is_string())return false;
    const auto& s=value.get_ref<const std::string&>();
    if(s.empty()||s.size()>max*4)return false;
    size_t count=0;
    for(size_t i=0;i<s.size();) {
        const auto first=static_cast<unsigned char>(s[i++]);
        const unsigned n=first<0x80?0:first<0xc2?4:first<=0xdf?1:first<=0xef?2:first<=0xf4?3:4;
        if(n>3||i+n>s.size())return false;
        std::uint32_t cp=n==0?first:first&(0x3f>>n);
        for(unsigned j=0;j<n;++j) {
            auto next=static_cast<unsigned char>(s[i++]);
            if((next&0xc0)!=0x80)return false;
            cp=(cp<<6)|(next&0x3f);
        }
        if((n==2&&cp<0x800)||(n==3&&cp<0x10000)||cp>0x10ffff||
           in(cp,excluded)||((count==0||i==s.size())&&in(cp,spaces)))return false;
        if(++count>max)return false;
    }
    return true;
}

inline bool identifier(std::string_view s) {
    return !s.empty()&&s.size()<=64&&s.front()!='.'&&s.front()!='-'&&s.back()!='.'&&s.back()!='-'&&
        s.find("..")==s.npos&&s.find("--")==s.npos&&
        s.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789.-")==s.npos;
}

inline bool version(std::string_view s,Version& parts) {
    if(s.size()<5||s.size()>29)return false;
    for(size_t i=0;i<parts.size();++i) {
        auto dot=s.find('.');
        if((i==2)!=(dot==s.npos))return false;
        const auto part=s.substr(0,dot);
        if(part.empty()||part.size()>9||(part.size()>1&&part[0]=='0'))return false;
        unsigned n=0;
        for(char c:part) {
            if(c<'0'||c>'9')return false;
            n=n*10+static_cast<unsigned>(c-'0');
        }
        parts[i]=n;
        if(dot!=s.npos)s.remove_prefix(dot+1);
    }
    return true;
}

inline bool format(std::string_view adapter,std::string_view provider) {
    if(adapter=="sub2api")return provider=="openai"||provider=="openai-responses"||provider=="anthropic";
    return adapter==provider && (adapter=="openai"||adapter=="openai-responses"||
        adapter=="anthropic"||adapter=="google"||adapter=="deepseek");
}

inline bool entry(const Json& row) {
    if(!row.is_object()||row.size()!=6||!row.contains("description"))return false;
    for(auto field:{"id","name","version","kind","adapter"})
        if(!row.contains(field)||!row.at(field).is_string())return false;
    auto text=[&](const char* field){return std::string_view(row.at(field).get_ref<const std::string&>());};
    Version parts{};
    auto adapter=text("adapter");
    if(!identifier(text("id"))||!version(text("version"),parts)||!label(row.at("name"),80)||
       text("kind")!="model-provider"||!(adapter=="sub2api"||format(adapter,adapter)))return false;
    const auto& desc=row.at("description");
    if(!desc.is_object()||desc.size()!=3)return false;
    for(auto field:{"en","zh","ja"})if(!desc.contains(field)||!label(desc.at(field),240))return false;
    return true;
}

// Fail the entire profile. Do not salvage entries, ignore extra fields,
// or let a parser's last-key-wins behavior hide duplicated declarations.
inline Json parse(std::string_view raw) {
    if(raw.empty()||raw.size()>maxBytes||raw.find('\0')!=raw.npos||
       raw.substr(0,3)=="\xef\xbb\xbf")return nullptr;
    struct Invalid {};
    std::vector<std::set<std::string>> fields;
    size_t count=0;
    try {
        using Event=Json::parse_event_t;
        auto callback=[&](int depth,Event event,Json& value){
            if(depth>4)throw Invalid{};
            if(depth==2&&(event==Event::object_start||event==Event::value)&&++count>maxEntries)
                throw Invalid{};
            if(event==Event::object_start)fields.emplace_back();
            if(event==Event::object_end) {
                if(fields.empty())throw Invalid{};
                fields.pop_back();
            }
            if(event==Event::key&&(fields.empty()||fields.back().size()>=6||
                !fields.back().insert(value.get<std::string>()).second))throw Invalid{};
            if(event==Event::array_start&&depth!=1)throw Invalid{};
            return true;
        };
        auto root=Json::parse(raw,callback,false);
        if(!root.is_object()||root.size()!=2||!root.contains("schema")||
           !root.at("schema").is_number_integer()||root.at("schema")!=1||!root.contains("plugins"))return nullptr;
        auto& rows=root.at("plugins");
        if(!rows.is_array()||rows.empty()||rows.size()>maxEntries)return nullptr;
        std::set<std::string> names;
        for(const auto& row:rows)
            if(!entry(row)||!names.insert(row.at("id").get<std::string>()).second)return nullptr;
        return std::move(rows);
    }catch(const Invalid&) {return nullptr;}
    catch(const Json::exception&) {return nullptr;}
}

} // namespace vey::catalog
