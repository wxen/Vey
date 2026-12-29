// SPDX-License-Identifier: MIT
#pragma once
#include "recordings.h"
#include "platform.h"
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <sapi.h>
#include <cstring>

namespace vey::windows::recording {
inline void audioCheck(HRESULT hr) {
    if (FAILED(hr)) throw Error{hr==E_ACCESSDENIED?"permission":"dictation_audio"};
}

inline constexpr WAVEFORMATEX pcmFormat={WAVE_FORMAT_PCM,1,rate,rate*2,2,16,0};

// Each operation keeps the client and its service on one worker. The client
// closes before any speech engine is invoked. No loopback, alternate device,
// persistent volume settings or microphone ownership by a file recognizer.
struct Endpoint {
    ComPtr<IAudioClient> client;
    bool started=false;
    explicit Endpoint(EDataFlow flow) {
        ComPtr<IMMDeviceEnumerator> devices;
        audioCheck(CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_INPROC_SERVER,
                                    IID_PPV_ARGS(devices.GetAddressOf())));
        ComPtr<IMMDevice> device;
        audioCheck(devices->GetDefaultAudioEndpoint(flow,eConsole,device.GetAddressOf()));
        audioCheck(device->Activate(__uuidof(IAudioClient),CLSCTX_INPROC_SERVER,nullptr,
                                    reinterpret_cast<void**>(client.GetAddressOf())));
        audioCheck(client->Initialize(AUDCLNT_SHAREMODE_SHARED,AUDCLNT_STREAMFLAGS_NOPERSIST |
            AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
            1000000,0,&pcmFormat,nullptr));
    }
    void start() {
        audioCheck(client->Start());
        started=true;
    }
    void stop() {
        if (started) audioCheck(client->Stop());
        started=false;
    }
    ~Endpoint() {if (started) client->Stop();}
};

inline void capture(Take& take,const Check& stop,const Progress& progress) {
    if (stop()) return;
    take.bytes.reserve(2*maxSamples);
    Endpoint input(eCapture);
    ComPtr<IAudioCaptureClient> mic;
    audioCheck(input.client->GetService(IID_PPV_ARGS(mic.GetAddressOf())));
    if (stop()) return;
    input.start();
    ULONGLONG start=GetTickCount64(),last=start,next=start;
    int peak=0;
    while (take.count()<maxSamples) {
        // Stop before draining, so no new microphone data is accepted after
        // release. An explicit discard is enforced independently by the owner.
        if (stop()) input.stop();
        auto tick=GetTickCount64();
        require(tick-last<3000 && tick-start<61000,"dictation_audio");
        BYTE* data=nullptr;
        UINT32 frames=0;
        DWORD flags=0;
        audioCheck(mic->GetBuffer(&data,&frames,&flags,nullptr,nullptr));
        if (!frames) {
            if (!input.started) break;
            Sleep(6);
            continue;
        }
        bool silent=(flags&AUDCLNT_BUFFERFLAGS_SILENT)!=0;
        if (!silent && !data) {
            mic->ReleaseBuffer(0);
            throw Error{"dictation_audio"};
        }
        const auto count=std::min<UINT32>(maxSamples-take.count(),frames);
        size_t offset=take.bytes.size();
        if (offset && (flags&AUDCLNT_BUFFERFLAGS_DATA_DISCONTINUITY)) take.partial=true;
        // The maximum 1.92 MB is reserved before Start. Release the packet
        // before emitting events, scanning samples or touching the vault.
        if (silent) take.bytes.append(count*2,'\0');
        else take.bytes.append(reinterpret_cast<const char*>(data),count*2);
        audioCheck(mic->ReleaseBuffer(frames));
        last=tick;
        if (!offset) progress("voiceReady",true);
        while (offset<take.bytes.size()) {
            std::int16_t sample;
            std::memcpy(&sample,take.bytes.data()+offset,2);
            peak=std::max(peak,std::abs(static_cast<int>(sample)));
            offset+=2;
        }
        if (tick>=next) {
            progress("voiceLevel",(peak*100+16384)/32768);
            next=tick+125;
            peak=0;
        }
    }
    input.stop();
}

inline void playback(const Take& take,const Check& stop) {
    if (stop()) return;
    Endpoint output(eRender);
    ComPtr<IAudioRenderClient> render;
    audioCheck(output.client->GetService(IID_PPV_ARGS(render.GetAddressOf())));
    UINT32 capacity=0,pos=0,total=static_cast<UINT32>(take.count());
    audioCheck(output.client->GetBufferSize(&capacity));
    require(capacity>0,"recording_play");
    const auto deadline=GetTickCount64()+5000+1000ULL*total/rate;
    while (!stop()) {
        require(GetTickCount64()<deadline,"recording_play");
        UINT32 used=0;
        audioCheck(output.client->GetCurrentPadding(&used));
        require(used<=capacity,"recording_play");
        if (!used && pos==total) break;
        auto count=std::min(capacity-used,total-pos);
        if (count) {
            BYTE* buffer=nullptr;
            audioCheck(render->GetBuffer(count,&buffer));
            std::memcpy(buffer,take.bytes.data()+2*pos,2*count);
            audioCheck(render->ReleaseBuffer(count,0));
            pos+=count;
            if (!output.started && !stop()) output.start();
        }
        Sleep(6);
    }
    output.stop();
}

// The SDK declares SPDFID_WaveFormatEx, but LLVM-MinGW's import library
// omits the data symbol. The value is SpeechAudioFormatGUIDWave in sapi54.idl.
inline constexpr GUID waveFormatId={0xc31adbae,0x527f,0x4ff5,{0xa2,0x30,0xf6,0x2b,0xb6,0x1f,0xf7,0x0c}};
inline void speechCheck(HRESULT hr) {require(SUCCEEDED(hr),"dictation_service");}
struct MemoryAudio {
    ComPtr<IStream> base;
    ComPtr<ISpStream> stream;
    void bind(const Take& take) {
        speechCheck(CreateStreamOnHGlobal(nullptr,TRUE,base.GetAddressOf()));
        ULONG wrote=0;
        speechCheck(base->Write(take.bytes.data(),static_cast<ULONG>(take.bytes.size()),&wrote));
        require(wrote==take.bytes.size(),"dictation_service");
        speechCheck(base->Seek(LARGE_INTEGER{},STREAM_SEEK_SET,nullptr));
        speechCheck(CoCreateInstance(CLSID_SpStream,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(stream.GetAddressOf())));
        speechCheck(stream->SetBaseStream(base.Get(),waveFormatId,&pcmFormat));
    }
    ~MemoryAudio() {
        stream.Reset();
        HGLOBAL memory=nullptr;
        if (base && SUCCEEDED(GetHGlobalFromStream(base.Get(),&memory)) && memory) {
            if (auto* ptr=GlobalLock(memory)) {
                SecureZeroMemory(ptr,GlobalSize(memory));
                GlobalUnlock(memory);
            }
        }
    }
};

inline LANGID languageId(const std::string& locale) {
    return locale=="en-US"?0x409:locale=="zh-CN"?0x804:locale=="ja-JP"?0x411:0;
}

// Restrict archived audio to Microsoft's matching registered desktop pack.
// SetId(FALSE) opens an existing token. It cannot create an absent language,
// replace the selected engine or route the audio to a shared recognizer.
inline ComPtr<ISpObjectToken> desktopEngine(const std::string& locale) {
    auto lang=languageId(locale);
    require(lang,"dictation_language");
    auto name=std::wstring(SPCAT_RECOGNIZERS)+L"\\Tokens\\MS-"+std::to_wstring(lang)+L"-80-DESK";
    ComPtr<ISpObjectToken> engine;
    speechCheck(CoCreateInstance(CLSID_SpObjectToken,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(engine.GetAddressOf())));
    BOOL microsoft=FALSE;
    require(SUCCEEDED(engine->SetId(nullptr,name.c_str(),FALSE)) &&
            SUCCEEDED(engine->MatchesAttributes(L"Vendor=Microsoft",&microsoft)) && microsoft,
            "dictation_language");
    return engine;
}

struct SpeechEvent : SPEVENT {
    SpeechEvent():SPEVENT{} {}
    ~SpeechEvent() {
        if (elParamType==SPET_LPARAM_IS_OBJECT || elParamType==SPET_LPARAM_IS_TOKEN) {
            if (lParam) reinterpret_cast<IUnknown*>(lParam)->Release();
        } else if (elParamType==SPET_LPARAM_IS_POINTER || elParamType==SPET_LPARAM_IS_STRING)
            CoTaskMemFree(reinterpret_cast<void*>(lParam));
    }
};
struct Words {
    wchar_t* raw=nullptr;
    ~Words() {CoTaskMemFree(raw);}
};

// Do not use the first phrase as the result for an entire recording. Require
// a clean end-of-stream and all final phrases. Unmatched or incomplete input,
// emulation, interim text and interrupted streams cannot produce a draft.
inline std::string collect(ISpRecoContext* context,LANGID language,const Check& cancelled) {
    const auto deadline=GetTickCount64()+75000;
    bool draining=false,pending=false,heard=false,unmatched=false;
    std::wstring final;
    for (;;) {
        require(!cancelled(),"cancelled");
        require(GetTickCount64()<deadline,"dictation_service");
        if (!draining) {
            const auto wait=context->WaitForNotifyEvent(50);
            speechCheck(wait);
            if (wait!=S_OK) continue;
        }
        SpeechEvent event;
        ULONG count=0;
        speechCheck(context->GetEvents(1,&event,&count));
        draining=count!=0;
        if (!draining) continue;
        if (event.eEventId==SPEI_PHRASE_START) {
            if (pending) unmatched=true;
            heard=pending=true;
        } else if (event.eEventId==SPEI_FALSE_RECOGNITION) {
            heard=unmatched=true;
            pending=false;
        } else if (event.eEventId==SPEI_RECOGNITION) {
            pending=false;
            heard=true;
            if (!event.lParam || event.elParamType!=SPET_LPARAM_IS_OBJECT ||
                (event.wParam&(SPREF_Emulated|SPREF_Hypothesis|SPREF_FalseRecognition|SPREF_ReSent))) {
                unmatched=true;
                continue;
            }
            auto* result=reinterpret_cast<ISpRecoResult*>(event.lParam);
            Words words;
            speechCheck(result->GetText(0,static_cast<ULONG>(-1),TRUE,&words.raw,nullptr));
            if (!words.raw || !*words.raw) {unmatched=true;continue;}
            if (!final.empty() && language==0x409) final.push_back(L' ');
            require(final.size()+wcslen(words.raw)<=16384,"dictation_unmatched");
            final+=words.raw;
        } else if (event.eEventId==SPEI_END_SR_STREAM) {
            speechCheck(static_cast<HRESULT>(event.lParam));
            require(!(event.wParam&SPESF_EMULATED) && !cancelled(),"cancelled");
            require(!pending && !unmatched && !final.empty(),heard?"dictation_unmatched":"dictation_silent");
            return utf8(final);
        }
    }
}

inline std::string recognize(const Take& take,const std::string& locale,const Check& cancelled) {
    require(take.valid() && !cancelled(),"cancelled");
    auto engine=desktopEngine(locale);
    MemoryAudio audio;
    audio.bind(take);
    ComPtr<ISpRecognizer> recognizer;
    ComPtr<ISpRecoContext> context;
    ComPtr<ISpRecoGrammar> grammar;
    speechCheck(CoCreateInstance(CLSID_SpInprocRecognizer,nullptr,CLSCTX_INPROC_SERVER,
                                 IID_PPV_ARGS(recognizer.GetAddressOf())));
    speechCheck(recognizer->SetRecognizer(engine.Get()));
    speechCheck(recognizer->SetInput(audio.stream.Get(),FALSE));
    speechCheck(recognizer->CreateRecoContext(context.GetAddressOf()));
    speechCheck(recognizer->SetRecoState(SPRST_INACTIVE));
    SPRECOGNIZERSTATUS status{};
    speechCheck(recognizer->GetStatus(&status));
    auto lang=languageId(locale);
    bool found=false;
    for (ULONG i=0;i<status.cLangIDs && i<SP_MAX_LANGIDS;i++) if (status.aLangID[i]==lang) found=true;
    require(found,"dictation_language");
    speechCheck(context->SetNotifyWin32Event());
    const ULONGLONG interest=SPFEI(SPEI_RECOGNITION)|SPFEI(SPEI_END_SR_STREAM)|
                             SPFEI(SPEI_PHRASE_START)|SPFEI(SPEI_FALSE_RECOGNITION);
    speechCheck(context->SetInterest(interest,interest));
    speechCheck(context->CreateGrammar(1,grammar.GetAddressOf()));
    require(SUCCEEDED(grammar->ResetGrammar(lang)),"dictation_language");
    speechCheck(grammar->LoadDictation(nullptr,SPLO_STATIC));
    speechCheck(grammar->SetDictationState(SPRS_ACTIVE));
    require(!cancelled(),"cancelled");
    speechCheck(recognizer->SetRecoState(SPRST_ACTIVE_ALWAYS));
    try {
        return collect(context.Get(),lang,cancelled);
    } catch (...) {
        recognizer->SetRecoState(SPRST_INACTIVE_WITH_PURGE);
        throw;
    }
}
} // namespace vey::windows::recording
