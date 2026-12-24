// SPDX-License-Identifier: MIT
// Exercise the Windows picker's portable framing check. Web Crypto authenticates content.
#include "../../windows/src/transfer-file.h"

#include <cstdlib>
#include <iostream>
#include <string>
#include <vector>

int main() {
    namespace file = vey::windows::transfer;
    int checks=0;
    auto check=[&](bool valid) {
        ++checks;
        if (!valid) {
            std::cerr << "Transfer framing check failed at " << checks << '\n';
            std::exit(1);
        }
    };
    check(file::limit==1'400'000);
    check(file::prefix=="eyJhbGciOiJkaXIiLCJlbmMiOiJBMjU2R0NNIiwidHlwIjoidmV5LXRyYW5zZmVyK2p3ZSJ9..");
    const auto prefix=std::string(file::prefix);
    const auto start=prefix+"ABCdef_01234567-.";
    const auto tail="."+std::string(22,'A');
    const auto frame=start+"AQ"+tail;
    const auto maximum=start+std::string(file::limit-start.size()-tail.size(),'A')+tail;
    for (auto name:{L"Vey.veytransfer",L"Backup.VEYTRANSFER",L"Q.veytransfer.txt",L"Vey (2).veytransfer "})
        check(file::protectedName(name));
    for (auto name:{L"Vey.txt",L"safe.veytransfer.log",L"veytransfer"})
        check(!file::protectedName(name));
    check(file::containsEnvelope(frame));
    check(file::containsEnvelope("wrapped note\\n"+frame));
    check(!file::containsEnvelope("Vey text"));
    check(file::valid(frame));
    check(file::valid(maximum));
    check(!file::valid(maximum.substr(0,maximum.size()-tail.size())+"A"+tail));
    for (const auto& invalid : std::vector<std::string>{
            "", "ordinary text", " "+frame, frame+"\n", frame.substr(1), prefix+"A.AA"+tail,
            start+tail, start+"A.A"+tail, start+"A+"+tail, start+"A="+tail,
            start+std::string(1,'\0')+tail, start+"\xC3\xA9"+tail,
            frame.substr(0,frame.size()-1), frame+"A"}) {
        check(!file::valid(invalid));
    }
    std::cout << checks << " Windows file framing checks passed.\n";
}
