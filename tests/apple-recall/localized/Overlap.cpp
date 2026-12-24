// SPDX-License-Identifier: MIT
// A separate single-translation-unit diagnostic uses the unchanged SDK lexical helpers.
// The three seen questions have one uppercase Latin token and no mixed identifier.
#include "agents.cpp"
#include <iostream>

int main() {
    J input;
    std::cin >> input;
    J out=J::array();
    for (const auto &item:input.at("cases")) {
        const auto id=item.at("id").get<S>();
        if(id!="H03" && id!="H08" && id!="H17") continue;
        auto q=item.at("question").get<S>();
        auto answer=item.at("expected").get<S>();
        const auto clean=retrieval_text(J::object(),q);
        const auto words=terms(clean);
        for (const auto &record:item.at("notes")) {
            const auto text=record.get<S>();
            if(text.find(answer)==S::npos)continue;
            const auto tokens=terms(text);
            size_t count=0;
            for(const auto &word:words)count+=tokens.count(word);
            out.push_back({{"id",id},{"terms",words.size()},{"hits",count},
                {"spaceUppercase",clean.find(" UNKNOWN ")!=S::npos},
                {"missingAnchor",words.count("unknown") && !tokens.count("unknown")},
                {"lessThanHalf",2*count<words.size()},
                {"noMixedId",vey::record_keys::extract(lower(clean)).empty()}});
        }
    }
    std::cout<<out.dump()<<'\n';
}
