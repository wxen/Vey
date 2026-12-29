// SPDX-License-Identifier: MIT
#include "platform.h"
#include "photo.h"
#include "speech-policy.h"
#include "reply-wake.h"
#include "recording-device.h"
#include <WebView2.h>
#include <curl/curl.h>
#include <dwmapi.h>
#include <sapi.h>
#include <shellapi.h>
#include <condition_variable>
#include <deque>
#include <memory>
#include <mutex>
#include <set>
#include <thread>
#include <vector>

namespace vey::windows {
namespace {

constexpr auto startPage = L"https://vey.invalid/index.html";
constexpr UINT delivery = WM_APP+23;
constexpr UINT microphone = WM_APP+24;
constexpr UINT startReplyWake = WM_APP+25;
constexpr UINT_PTR replyTimer = 0x5244; // separate from speech tokens
using Guard = std::lock_guard<std::mutex>;

void checked(HRESULT code) {
    if (FAILED(code)) throw std::runtime_error("platform");
}
struct OwnedText {
    wchar_t* value=nullptr;
    ~OwnedText(){CoTaskMemFree(value);}
};

template<class Interface,typename A,typename B>
class Handler final : public Interface {
    std::atomic<ULONG> references{1};
    IID iid;
    std::function<HRESULT(A,B)> callback;
public:
    Handler(REFIID iid,std::function<HRESULT(A,B)> fn) : iid(iid),callback(std::move(fn)) {}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void** out) override {
        if (!out) return E_POINTER;
        *out=nullptr;
        if (id != IID_IUnknown && id != iid) return E_NOINTERFACE;
        *out=static_cast<Interface*>(this);
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override {return ++references;}
    ULONG STDMETHODCALLTYPE Release() override {
        auto n=--references;
        if (!n) delete this;
        return n;
    }
    HRESULT STDMETHODCALLTYPE Invoke(A a,B b) override {
        try {return callback(a,b);}
        catch (...) {return E_FAIL;}
    }
};

template<typename I,typename A,typename B,typename F>
ComPtr<I> handler(REFIID iid,F fn) {
    ComPtr<I> ptr;
    ptr.Attach(new Handler<I,A,B>(iid,std::move(fn)));
    return ptr;
}

struct VoiceFailure {const char* code;};
struct RecognitionEvent : SPEVENT {
    RecognitionEvent():SPEVENT{} {}
    ~RecognitionEvent() {
        if (elParamType==SPET_LPARAM_IS_OBJECT || elParamType==SPET_LPARAM_IS_TOKEN) {
            if (lParam) reinterpret_cast<IUnknown*>(lParam)->Release();
        } else if (elParamType==SPET_LPARAM_IS_POINTER || elParamType==SPET_LPARAM_IS_STRING)
            CoTaskMemFree(reinterpret_cast<void*>(lParam));
    }
};
void inputCheck(HRESULT hr) {
    if (FAILED(hr)) throw VoiceFailure{hr==E_ACCESSDENIED?"permission":"dictation_audio"};
}
using VoiceProgress=std::function<void(const char*,Json)>;
std::string transcribe(const std::atomic<int>& stop,const std::string& locale,const VoiceProgress& notify) {
    ComPtr<ISpRecognizer> recognizer;
    ComPtr<ISpAudio> audio;
    ComPtr<ISpRecoContext> context;
    ComPtr<ISpRecoGrammar> grammar;
    const LANGID language=locale=="en-US"?MAKELANGID(LANG_ENGLISH,SUBLANG_ENGLISH_US):
        locale=="zh-CN"?MAKELANGID(LANG_CHINESE,SUBLANG_CHINESE_SIMPLIFIED):
        locale=="ja-JP"?MAKELANGID(LANG_JAPANESE,SUBLANG_DEFAULT):0;
    if (!language) throw VoiceFailure{"dictation_language"};
    checked(CoCreateInstance(CLSID_SpInprocRecognizer,nullptr,CLSCTX_INPROC_SERVER,IID_ISpRecognizer,
                            reinterpret_cast<void**>(recognizer.GetAddressOf())));
    if (stop.load()) throw VoiceFailure{"cancelled"};
    inputCheck(CoCreateInstance(CLSID_SpMMAudioIn,nullptr,CLSCTX_INPROC_SERVER,IID_ISpAudio,
                               reinterpret_cast<void**>(audio.GetAddressOf())));
    inputCheck(recognizer->SetInput(audio.Get(),TRUE));
    checked(recognizer->CreateRecoContext(context.GetAddressOf()));
    // The configured SAPI engine is now initialized. Verify it before activating any grammar.
    checked(recognizer->SetRecoState(SPRST_INACTIVE));
    SPRECOGNIZERSTATUS status{};
    checked(recognizer->GetStatus(&status));
    bool supported=false;
    for (ULONG i=0;i<status.cLangIDs && i<SP_MAX_LANGIDS;i++)
        if (status.aLangID[i]==language) supported=true;
    if (!supported) throw VoiceFailure{"dictation_language"};
    checked(context->SetNotifyWin32Event());
    ULONGLONG interest = (1ULL<<SPEI_RECOGNITION) | (1ULL<<SPEI_HYPOTHESIS) |
                         (1ULL<<SPEI_START_SR_STREAM) | (1ULL<<SPEI_END_SR_STREAM) |
                         (1ULL<<SPEI_PHRASE_START) | (1ULL<<SPEI_FALSE_RECOGNITION) |
                         (1ULL<<SPEI_SR_AUDIO_LEVEL) | (1ULL<<SPEI_RESERVED1) | (1ULL<<SPEI_RESERVED2);
    checked(context->SetInterest(interest,interest));
    checked(context->CreateGrammar(1,grammar.GetAddressOf()));
    if (FAILED(grammar->ResetGrammar(language))) throw VoiceFailure{"dictation_language"};
    checked(grammar->LoadDictation(nullptr,SPLO_STATIC));
    checked(grammar->SetDictationState(SPRS_ACTIVE));
    if (stop.load()) throw VoiceFailure{"cancelled"};
    inputCheck(recognizer->SetRecoState(SPRST_ACTIVE_ALWAYS));
    std::string value,partial;
    bool ready=false,heard=false,finished=false,finishing=false,draining=false;
    ULONGLONG nextLevel=0,nextText=0,until=GetTickCount64()+60000ULL;
    while (stop.load()!=2 && !finished && GetTickCount64()<until) {
        const auto now=GetTickCount64();
        if (stop.load()==1 && !finishing) {
            // Stop input and drain buffered results. Never promote a hypothesis.
            inputCheck(recognizer->SetRecoState(SPRST_INACTIVE));
            finishing=true;
            until=now+3000;
        }
        if (!partial.empty() && now>=nextText) {
            notify("dictating",partial);
            nextText=now+125;
            partial.clear();
        }
        if (!draining) {
            const auto wait=context->WaitForNotifyEvent(80);
            checked(wait);
            if (wait!=S_OK) continue;
        }
        RecognitionEvent event;
        ULONG count=0;
        checked(context->GetEvents(1,&event,&count));
        draining=count!=0;
        if (!draining) continue;
        if (event.eEventId==SPEI_START_SR_STREAM && !ready && !finishing) {
            ready=true;
            notify("voiceReady",true);
        } else if (event.eEventId==SPEI_PHRASE_START && !heard && !finishing) {
            heard=true;
            notify("voiceSpeech",true);
        } else if (event.eEventId==SPEI_SR_AUDIO_LEVEL && !finishing && now>=nextLevel && event.wParam<=100) {
            notify("voiceLevel",static_cast<unsigned>(event.wParam));
            nextLevel=now+125;
        } else if (event.eEventId==SPEI_FALSE_RECOGNITION) {
            heard=finished=true;
        } else if (event.eEventId==SPEI_END_SR_STREAM) {
            if (!partial.empty()) {notify("dictating",partial);partial.clear();}
            inputCheck(static_cast<HRESULT>(event.lParam));
            finished=true;
        } else if ((event.eEventId==SPEI_RECOGNITION || event.eEventId==SPEI_HYPOTHESIS) && event.lParam) {
            heard=true;
            auto* result=reinterpret_cast<ISpRecoResult*>(event.lParam);
            OwnedText raw;
            checked(result->GetText(0,static_cast<ULONG>(-1),TRUE,&raw.value,nullptr));
            if (event.eEventId==SPEI_RECOGNITION) {
                if (raw.value) value=utf8(raw.value);
                finished=true;
            } else if (raw.value && *raw.value && wcslen(raw.value)<=16384) partial=utf8(raw.value);
        }
    }
    grammar->SetDictationState(SPRS_INACTIVE);
    recognizer->SetRecoState(SPRST_INACTIVE_WITH_PURGE);
    if (stop.load()==2) throw VoiceFailure{"cancelled"};
    if (value.empty()) {
        if (!partial.empty()) notify("dictating",partial);
        throw VoiceFailure{heard?"dictation_unmatched":ready?"dictation_silent":"dictation_service"};
    }
    return value;
}

class Window {
    HWND window=nullptr;
    HMODULE loader=nullptr;
    ComPtr<ICoreWebView2Controller> controller;
    ComPtr<ICoreWebView2> view;
    ComPtr<ISpVoice> speaker;
    speech::Playback reading;
    std::atomic<int> stopMic{0};
    std::string microphoneId;
    std::thread recognizer;
    WindowsHost host;
    ReplyWake replyWake;
    std::mutex mutex;
    std::condition_variable signal;
    struct Job {
        std::string id;
        std::string raw;
        fs::path picked;
    };
    std::deque<Job> queue;
    std::deque<std::string> replies;
    std::set<std::string> active;
    std::vector<std::thread> workers;
    bool exiting=false;
    recording::WindowsDevice recorder{host,window};
    recording::Recordings<recording::WindowsDevice> recordings{recorder,
        [this](const std::string& id,Json data,const char* error){status(id,std::move(data),error);},
        [this](const std::string& id,const char* name,Json data){
            post(Json{{"id",id},{"event",name},{"value",std::move(data)}}.dump());
        }};
public:
    Window():host([this](std::string data){post(std::move(data));}) {
        host.deferDelta=[this](const std::string& id,uint64_t ticket) {
            return replyWake.request(id,ticket,[this]{return PostMessageW(window,startReplyWake,0,0)!=0;});
        };
    }
    ~Window() {
        replyWake.close();
        {
            Guard lock(mutex);
            exiting=true;
            for (const auto& id : active) cancel(id);
            queue.clear();
        }
        stopMic=2;
        recordings.shutdown();
        signal.notify_all();
        for (auto& worker : workers) worker.join();
        if (recognizer.joinable()) recognizer.join();
        endSpeech("cancelled",false);
        if (controller) controller->Close();
        view.Reset();
        controller.Reset();
        photo::discard();
        if (loader) FreeLibrary(loader);
    }

    void post(std::string value) {
        Guard lock(mutex);
        if (exiting) return;
        replies.push_back(std::move(value));
        PostMessageW(window,delivery,0,0);
    }
    void status(std::string id,Json data,std::string error={}) {
        post(Json{{"id",std::move(id)},{"ok",error.empty()},{"value",std::move(data)},{"error",error}}.dump());
    }
    bool trusted() {
        OwnedText text;
        return view && SUCCEEDED(view->get_Source(&text.value)) && text.value && wcscmp(text.value,startPage)==0;
    }
    void drain() {
        std::deque<std::string> pending;
        { Guard lock(mutex);pending.swap(replies); }
        if (!trusted()) return;
        for (auto& value : pending) view->PostWebMessageAsString(wide(value).c_str());
    }
    void drainReplyWake() {
        auto tickets=replyWake.take();
        if(tickets.empty())return;
        // A previous delivery may still be queued. Preserve its place before
        // claiming any prefix from these tickets, then deliver inline.
        drain();
        for(const auto& [id,ticket]:tickets) {
            if(!trusted())return;
            std::wstring encoded;
            const auto state=takeDelta(id,ticket,{},[&](const std::string& message){
                encoded=wide(message);
                return true;
            });
            if(state==DeltaStatus::ready)view->PostWebMessageAsString(encoded.c_str());
            if(state==DeltaStatus::retry)host.deferDelta(id,ticket);
        }
    }
    void background() {
        while (true) {
            Job item;
            {
                std::unique_lock<std::mutex> lock(mutex);
                signal.wait(lock,[this]{return exiting || !queue.empty();});
                if (exiting) return;
                item=std::move(queue.front());
                queue.pop_front();
                active.insert(item.id);
            }
            if(item.picked.empty()) {
                post(run(host,item.raw));
            } else {
                try {status(item.id,preparePhoto(item.id,item.picked));}
                catch(const std::exception& e) {
                    status(item.id,nullptr,std::string(e.what())=="image_large"?"image_large":"image");
                }
            }
            {Guard lock(mutex);active.erase(item.id);}
        }
    }
    void endSpeech(const char* error,bool notify=true) {
        if (reading.timer()) KillTimer(window,reading.timer());
        auto id=reading.retire();
        ComPtr<ISpVoice> old;
        old.Swap(speaker);
        if (old && error) old->Speak(nullptr,SPF_PURGEBEFORESPEAK,nullptr);
        if (!notify || id.empty()) return;
        if (error) status(id,nullptr,error);
        else status(id,true);
    }
    static bool recognizedVoice(ISpVoice* voice) {
        ComPtr<ISpObjectToken> token;
        OwnedText name,data;
        BOOL microsoft=FALSE;
        wchar_t systemRoot[MAX_PATH]{};
        const auto len=GetWindowsDirectoryW(systemRoot,MAX_PATH);
        return len>0 && len<MAX_PATH && SUCCEEDED(voice->GetVoice(token.GetAddressOf())) && token &&
               SUCCEEDED(token->GetId(&name.value)) && name.value &&
               SUCCEEDED(token->MatchesAttributes(L"Vendor=Microsoft",&microsoft)) && microsoft &&
               SUCCEEDED(token->GetStringValue(L"VoicePath",&data.value)) && data.value &&
               speech::desktopPack(name.value,true,data.value,systemRoot);
    }
    void startSpeech(const std::string& id,const Json& input) {
        endSpeech("cancelled");
        if (!trusted() || IsIconic(window) || GetForegroundWindow()!=window || recognizer.joinable() || recordings.busy()) {
            status(id,nullptr,"cancelled");return;
        }
        ComPtr<ISpVoice> voice;
        checked(CoCreateInstance(CLSID_SpVoice,nullptr,CLSCTX_INPROC_SERVER,IID_ISpVoice,
            reinterpret_cast<void**>(voice.GetAddressOf())));
        const bool automatic=input.value("automatic",false),temporary=input.value("temporary",false);
        if ((automatic || temporary) && !speech::permitted(automatic,temporary,recognizedVoice(voice.Get()))) {
            status(id,nullptr,"speech_unverified");return;
        }
        auto text=wide(input.value("text",""));
        if (text.empty() || text.find(L'\0')!=std::wstring::npos) {
            status(id,nullptr,"speech_failed");return;
        }
        // Poll completion on the owning STA only while speaking. A unique
        // timer ID prevents an already posted tick ending a newer utterance.
        const UINT_PTR token=reading.start(id);
        if (!SetTimer(window,token,180,nullptr)) {
            endSpeech("speech_failed");return;
        }
        speaker=voice;
        if (FAILED(voice->Speak(text.c_str(),SPF_ASYNC|SPF_PURGEBEFORESPEAK|SPF_IS_NOT_XML,nullptr)) &&
            reading.owns(token)) endSpeech("speech_failed");
    }
    void pollSpeech(UINT_PTR timer) {
        if (!speaker || !reading.owns(timer)) return;
        ComPtr<ISpVoice> current=speaker;
        const HRESULT result=current->WaitUntilDone(0);
        if (result==S_FALSE || !reading.owns(timer)) return;
        SPVOICESTATUS progress{};
        const bool failed=result!=S_OK || FAILED(current->GetStatus(&progress,nullptr)) ||
                          FAILED(progress.hrLastResult);
        if (reading.owns(timer)) endSpeech(failed?"speech_failed":nullptr);
    }
    void dictate(const std::string& id,const std::string& locale) {
        if (!trusted() || IsIconic(window) || GetForegroundWindow()!=window) {
            status(id,nullptr,"cancelled");return;
        }
        endSpeech("cancelled");
        if (recognizer.joinable() || recordings.busy()) {status(id,nullptr,"busy");return;}
        stopMic=0;
        microphoneId=id;
        recognizer=std::thread([this,id,locale]{
            auto hr=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
            try {
                checked(hr);
                auto result=transcribe(stopMic,locale,[this,&id](const char* name,Json value){
                    if (stopMic.load()!=2)
                        post(Json{{"id",id},{"event",name},{"value",std::move(value)}}.dump());
                });
                if (stopMic.load()==2) status(id,nullptr,"cancelled");
                else status(id,result);
            } catch (VoiceFailure failure) {status(id,nullptr,stopMic.load()==2?"cancelled":failure.code);}
            catch (...) {status(id,nullptr,stopMic.load()==2?"cancelled":"dictation_service");}
            if (SUCCEEDED(hr)) CoUninitialize();
            PostMessageW(window,microphone,0,0);
        });
    }
    void receive(const std::string& raw) {
        if (raw.size()>12*1024*1024) return;
        auto input=Json::parse(raw,nullptr,false);
        if (!input.is_object()) return;
        auto id=input.value("id","");
        if (id.empty() || id.size()>64) return;
        auto op=input.value("op","");
        try {
            if (op=="ready") {
                wchar_t locale[LOCALE_NAME_MAX_LENGTH]{};
                GetUserDefaultLocaleName(locale,LOCALE_NAME_MAX_LENGTH);
                status(id,{{"platform","windows"},{"locale",utf8(locale)},{"dictation",true},{"speech",true},
                           {"recordings",true},{"archiveDictation",1}});
                return;
            }
            if (op=="web.withdrawFinish") {
                // Only a non-blocking revocation may bypass the work queue.
                post(run(host,Json{{"id",id},{"op","web.withdrawFinish"}}.dump()));
                return;
            }
            if (op=="cancel") {
                auto target=input.value("target","");
                bool queued=false;
                {
                    Guard lock(mutex);
                    for (auto it=queue.begin();it!=queue.end();++it) if (it->id==target) {
                        queue.erase(it);
                        queued=true;
                        break;
                    }
                }
                if (queued) status(target,nullptr,"cancelled");
                else cancel(target);
            } else if (op=="answer") {
                answer(input.at("target"),input.at("challenge"),input.at("allow"));
            } else if (op=="bars") {
                BOOL dark=input.value("dark",false);
                DwmSetWindowAttribute(window,20,&dark,sizeof(dark));
            } else if (op=="copy") {
                clipboard(window,input.at("text"));
            } else if (op=="open" || op=="export" || op=="share" ||
                       op=="transfer.open" || op=="transfer.save") {
                const bool encrypted=op=="transfer.open" || op=="transfer.save";
                const bool writing=op!="open" && op!="transfer.open";
                auto value=selectFile(window,writing,input.value("text",""),encrypted);
                status(id,value);
                return;
            } else if (op=="recordings" || (op=="listen" && input.contains("archive"))) {
                const bool foreground=trusted() && !IsIconic(window) && GetForegroundWindow()==window;
                if (foreground && (op=="listen" || input.value("action","")=="open")) endSpeech("cancelled");
                if (recordings.submit(id,input,foreground,recognizer.joinable())) return;
            } else if (op=="listen") {
                dictate(id,input.value("locale",""));
                return;
            } else if (op=="finishListening") {
                const auto target=input.value("target","");
                const bool cancel=input.value("cancel",false);
                if (recognizer.joinable() && microphoneId==target && stopMic.load()!=2)
                    stopMic=cancel?2:1;
                else if (recordings.finishListening(id,target,cancel,input.value("discard",false))) return;
            } else if (op=="speak") {
                startSpeech(id,input);
                return;
            } else if (op=="stopSpeaking") {
                if (reading.matches(input.value("target",""))) endSpeech("cancelled");
            } else {
                // Paths always originate in the native picker, never in web messages.
                auto picked=op=="image"?selectPhoto(window):fs::path{};
                {
                    Guard lock(mutex);
                    if (queue.size()<32 && !exiting) {
                        queue.push_back({id,raw,std::move(picked)});
                        signal.notify_one();
                        return;
                    }
                }
                status(id,nullptr,"busy");
                return;
            }
            status(id,true);
        } catch (recording::Error error) {
            status(id,nullptr,error.code);
        } catch (const std::exception& ex) {
            std::string error=ex.what();
            if (error!="cancelled" && error!="large" && error!="file" &&
                error!="transferInvalid" && error!="transferLarge" && error!="transferWrongPicker")
                error=op=="speak"?"speech":"platform";
            status(id,nullptr,error);
        }
    }

    void resize() {
        if (!controller || IsIconic(window)) return;
        RECT bounds{};
        GetClientRect(window,&bounds);
        controller->put_Bounds(bounds);
    }
    HRESULT configure(ICoreWebView2Controller* given) {
        controller=given;
        checked(controller->get_CoreWebView2(view.GetAddressOf()));
        ComPtr<ICoreWebView2Settings> settings;
        checked(view->get_Settings(settings.GetAddressOf()));
        checked(settings->put_AreHostObjectsAllowed(FALSE));
        checked(settings->put_AreDevToolsEnabled(FALSE));
        checked(settings->put_AreDefaultScriptDialogsEnabled(FALSE));
        checked(settings->put_IsStatusBarEnabled(FALSE));
        checked(settings->put_IsWebMessageEnabled(TRUE));
        checked(settings->put_AreDefaultContextMenusEnabled(FALSE));
        ComPtr<ICoreWebView2Settings4> safe;
        checked(settings->QueryInterface(IID_ICoreWebView2Settings4,reinterpret_cast<void**>(safe.GetAddressOf())));
        checked(safe->put_AreBrowserAcceleratorKeysEnabled(FALSE));
        checked(safe->put_IsGeneralAutofillEnabled(FALSE));
        checked(safe->put_IsPasswordAutosaveEnabled(FALSE));
        ComPtr<ICoreWebView2_3> virtualHost;
        checked(view->QueryInterface(IID_ICoreWebView2_3,reinterpret_cast<void**>(virtualHost.GetAddressOf())));
        checked(virtualHost->SetVirtualHostNameToFolderMapping(L"vey.invalid",(executableDir()/L"ui").c_str(),
                                                            COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_DENY));
        EventRegistrationToken token{};
        auto navigate=handler<ICoreWebView2NavigationStartingEventHandler,ICoreWebView2*,ICoreWebView2NavigationStartingEventArgs*>(
            IID_ICoreWebView2NavigationStartingEventHandler,[this](auto*,auto* args){
                stopMic=2;
                recordings.hide();
                endSpeech("cancelled");
                OwnedText url;
                bool trusted=SUCCEEDED(args->get_Uri(&url.value)) && url.value && wcscmp(url.value,startPage)==0;
                return args->put_Cancel(!trusted);
            });
        checked(view->add_NavigationStarting(navigate.Get(),&token));
        auto failed=handler<ICoreWebView2ProcessFailedEventHandler,ICoreWebView2*,ICoreWebView2ProcessFailedEventArgs*>(
            IID_ICoreWebView2ProcessFailedEventHandler,[this](auto*,auto*){
                stopMic=2;
                recordings.hide();
                endSpeech("cancelled");
                return S_OK;
            });
        checked(view->add_ProcessFailed(failed.Get(),&token));
        auto popup=handler<ICoreWebView2NewWindowRequestedEventHandler,ICoreWebView2*,ICoreWebView2NewWindowRequestedEventArgs*>(
            IID_ICoreWebView2NewWindowRequestedEventHandler,[](auto*,auto* args){return args->put_Handled(TRUE);});
        checked(view->add_NewWindowRequested(popup.Get(),&token));
        auto permissions=handler<ICoreWebView2PermissionRequestedEventHandler,ICoreWebView2*,ICoreWebView2PermissionRequestedEventArgs*>(
            IID_ICoreWebView2PermissionRequestedEventHandler,[](auto*,auto* args){
                return args->put_State(COREWEBVIEW2_PERMISSION_STATE_DENY);
            });
        checked(view->add_PermissionRequested(permissions.Get(),&token));
        auto webMessage=handler<ICoreWebView2WebMessageReceivedEventHandler,ICoreWebView2*,ICoreWebView2WebMessageReceivedEventArgs*>(
            IID_ICoreWebView2WebMessageReceivedEventHandler,[this](auto*,auto* args)->HRESULT{
                OwnedText from,raw;
                if (!trusted() || FAILED(args->get_Source(&from.value)) || !from.value || wcscmp(from.value,startPage)!=0)
                    return E_ACCESSDENIED;
                if (FAILED(args->TryGetWebMessageAsString(&raw.value)) || !raw.value) return E_INVALIDARG;
                receive(utf8(raw.value));
                return S_OK;
            });
        checked(view->add_WebMessageReceived(webMessage.Get(),&token));
        resize();
        checked(controller->put_IsVisible(TRUE));
        return view->Navigate(startPage);
    }
    HRESULT createController(ICoreWebView2Environment* environment) {
        auto created=handler<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,HRESULT,ICoreWebView2Controller*>(
            IID_ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,[this](HRESULT status,auto* result)->HRESULT{
                try {
                    if (SUCCEEDED(status) && result && SUCCEEDED(configure(result))) return S_OK;
                } catch (...) {}
                return error();
            });
        return environment->CreateCoreWebView2Controller(window,created.Get());
    }
    HRESULT error() {
        LANGID language=PRIMARYLANGID(GetUserDefaultUILanguage());
        auto text=language==LANG_CHINESE?L"无法启动 Vey。请确认已安装最新版 Microsoft Edge WebView2 运行时。":
              language==LANG_JAPANESE?L"Vey を起動できません。Microsoft Edge WebView2 ランタイムを確認してください。":
              L"Vey could not start. Check that Microsoft Edge WebView2 Runtime is installed and up to date.";
        MessageBoxW(window,text,L"Vey",MB_ICONERROR|MB_OK);
        if (window) PostMessageW(window,WM_CLOSE,0,0);
        return E_FAIL;
    }
    void initialize() {
        recordings.start();
        for (int i=0;i<4;i++) workers.emplace_back([this]{background();});
        loader=LoadLibraryExW((executableDir()/L"WebView2Loader.dll").c_str(),nullptr,
                              LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32);
        if (!loader) {error();return;}
        using Create=decltype(&CreateCoreWebView2EnvironmentWithOptions);
        auto create=reinterpret_cast<Create>(GetProcAddress(loader,"CreateCoreWebView2EnvironmentWithOptions"));
        if (!create) {error();return;}
        auto ready=handler<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler,HRESULT,ICoreWebView2Environment*>(
            IID_ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler,[this](HRESULT status,auto* result)->HRESULT{
                if (SUCCEEDED(status) && result && SUCCEEDED(createController(result))) return S_OK;
                return error();
            });
        if (FAILED(create(nullptr,(directory()/L"WebView2").c_str(),nullptr,ready.Get()))) error();
    }
    static LRESULT CALLBACK procedure(HWND handle,UINT msg,WPARAM wp,LPARAM lp) {
        auto* self=reinterpret_cast<Window*>(GetWindowLongPtrW(handle,GWLP_USERDATA));
        if (msg==WM_NCCREATE) {
            self=static_cast<Window*>(reinterpret_cast<CREATESTRUCTW*>(lp)->lpCreateParams);
            self->window=handle;
            SetWindowLongPtrW(handle,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(self));
        }
        if (!self) return DefWindowProcW(handle,msg,wp,lp);
        try {
            switch(msg) {
                case WM_GETMINMAXINFO: {
                    auto info=reinterpret_cast<MINMAXINFO*>(lp);
                    info->ptMinTrackSize={420,450};
                    return 0;
                }
                case startReplyWake:
                    if(!SetTimer(handle,replyTimer,24,nullptr))self->replyWake.take();
                    return 0;
                case WM_TIMER:
                    if(wp==replyTimer){
                        KillTimer(handle,replyTimer);
                        self->drainReplyWake();
                        return 0;
                    }
                    if (!self->reading.owns(wp)) break;
                    self->pollSpeech(wp);
                    return 0;
                case WM_ACTIVATEAPP:
                    if (!wp && self->view) {
                        self->stopMic=2;
                        self->recordings.hide();
                        self->endSpeech("cancelled");
                        self->post(R"({"event":"speech.hide"})");
                    }
                    break;
                case WM_SIZE:
                    if (wp==SIZE_MINIMIZED && self->view) {
                        self->stopMic=2;
                        self->recordings.hide();
                        self->endSpeech("cancelled");
                        self->post(R"({"event":"transfer.hide"})");
                    }
                    self->resize();
                    return 0;
                case WM_SETFOCUS:
                    if (self->controller) self->controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
                    return 0;
                case WM_DPICHANGED: {
                    auto* frame=reinterpret_cast<RECT*>(lp);
                    SetWindowPos(handle,nullptr,frame->left,frame->top,frame->right-frame->left,
                                 frame->bottom-frame->top,SWP_NOACTIVATE|SWP_NOZORDER);
                    return 0;
                }
                case delivery:self->drain();return 0;
                case microphone:
                    if (self->recognizer.joinable()) self->recognizer.join();
                    self->microphoneId.clear();
                    return 0;
                case WM_DESTROY:
                    self->replyWake.close();
                    KillTimer(handle,replyTimer);
                    self->stopMic=2;
                    self->recordings.hide();
                    self->endSpeech("cancelled",false);
                    PostQuitMessage(0);
                    return 0;
            }
        } catch (...) {return 0;}
        return DefWindowProcW(handle,msg,wp,lp);
    }
    int launch(HINSTANCE instance,int mode) {
        WNDCLASSEXW wc{};
        wc.cbSize=sizeof(wc);
        wc.hInstance=instance;
        wc.lpfnWndProc=procedure;
        wc.lpszClassName=L"Vey.Windows.Host";
        wc.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(101));
        wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);
        wc.hbrBackground=GetSysColorBrush(COLOR_WINDOW);
        if (!RegisterClassExW(&wc)) return 1;
        RECT area{};
        SystemParametersInfoW(SPI_GETWORKAREA,0,&area,0);
        int width=std::min<int>(MulDiv(1200,GetDpiForSystem(),96),area.right-area.left);
        int height=std::min<int>(MulDiv(820,GetDpiForSystem(),96),area.bottom-area.top);
        if (!CreateWindowExW(0,wc.lpszClassName,L"Vey",WS_OVERLAPPEDWINDOW,
            (area.left+area.right-width)/2,(area.top+area.bottom-height)/2,width,height,
            nullptr,nullptr,instance,this)) return 1;
        ShowWindow(window,mode);
        UpdateWindow(window);
        initialize();
        MSG message{};
        while (GetMessageW(&message,nullptr,0,0)>0) {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
        return static_cast<int>(message.wParam);
    }
};
} // namespace
} // namespace vey::windows

int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR,int mode) {
    SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_APPLICATION_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32);
    auto lock=CreateMutexW(nullptr,TRUE,L"Local\\Vey.NativeShell.v1");
    if (!lock) return 1;
    if (GetLastError()==ERROR_ALREADY_EXISTS) {
        HWND other=FindWindowW(L"Vey.Windows.Host",nullptr);
        if (other) {ShowWindow(other,SW_RESTORE);SetForegroundWindow(other);}
        CloseHandle(lock);
        return 0;
    }
    if (FAILED(OleInitialize(nullptr))) return 1;
    int result=1;
    if (curl_global_init(CURL_GLOBAL_DEFAULT)==CURLE_OK) {
        try { vey::windows::Window app; result=app.launch(instance,mode); }
        catch (...) { MessageBoxW(nullptr,L"Vey was unable to start.",L"Vey",MB_ICONERROR); }
        curl_global_cleanup();
    }
    OleUninitialize();
    ReleaseMutex(lock);
    CloseHandle(lock);
    return result;
}
