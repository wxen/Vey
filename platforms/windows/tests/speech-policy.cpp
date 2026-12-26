// SPDX-License-Identifier: MIT
// Pure decision and lifetime checks, without COM, audio or registry access.
#include "../src/speech-policy.h"
#include <cassert>
#include <iostream>

using namespace vey::windows::speech;

int main() {
    const std::wstring base=LR"(HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech\Voices\Tokens\)";
    const std::wstring data=LR"(%windir%\Speech\Engines\TTS\en-US\fixture)";
    const std::wstring root=LR"(C:\Windows)";
    const std::wstring standard=base+L"TTS_MS_EN-US_FIXTURE_11.0";
    assert(desktopPack(standard,true,data,root));
    assert(desktopPack(base+L"MSTTS_V110_jaJP_Test",true,LR"(C:\WINDOWS\Speech_OneCore\Engines\TTS\ja-JP\test)",root));
    assert(!desktopPack(standard,false,data,root));
    assert(!desktopPack(base+L"MyCustomVoice",true,data,root));
    assert(!desktopPack(standard,true,L"",root));
    assert(!desktopPack(standard,true,LR"(C:\App\Speech\Engines\TTS\x)",root));
    assert(!desktopPack(standard,true,LR"(\\server\voices\en-US)",root));
    assert(!desktopPack(standard,true,L"https://fixture.invalid/sample",root));
    assert(!desktopPack(standard,true,data+LR"(\..\..\other)",root));
    assert(!desktopPack(standard,true,data+LR"(\%other%)",root));
    assert(!desktopPack(L"HKEY_CURRENT_USER"+base,true,data,root));

    // Manually initiated ordinary reading preserves a user-selected voice.
    assert(permitted(false,false,false));
    assert(permitted(false,false,true));
    assert(!permitted(true,false,false));
    assert(permitted(true,false,true));
    assert(!permitted(false,true,false));
    assert(permitted(false,true,true));
    assert(!permitted(true,true,true));
    assert(!permitted(true,true,false));

    Playback life;
    assert(!life.owns(0) && !life.matches("") && life.retire().empty());
    const auto first=life.start("a");
    assert(life.matches("a") && !life.matches("b") && life.owns(first));
    assert(life.timer()==first && life.retire()=="a");
    const auto second=life.start("b");
    assert(!life.owns(first) && second!=first && !life.matches("a"));
    assert(life.matches("b") && life.retire()=="b");
    const auto third=life.start("b");
    assert(!life.owns(second) && life.owns(third));
    assert(life.retire()=="b" && life.retire().empty());
    assert(!life.owns(third));
    std::cout<<"Offline SAPI eligibility and playback ownership passed."<<std::endl;
}
