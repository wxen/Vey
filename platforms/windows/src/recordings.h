// SPDX-License-Identifier: MIT
#pragma once
#include "recording-library.h"
#include <atomic>
#include <condition_variable>
#include <functional>
#include <memory>
#include <mutex>
#include <thread>

namespace vey::windows::recording {
using Check=std::function<bool()>;
using Progress=std::function<void(const char*,Json)>;
using Reply=std::function<void(const std::string&,Json,const char*)>;
using Event=std::function<void(const std::string&,const char*,Json)>;

// This worker owns every recording operation. No microphone operations queue
// behind one another. View leases and cancellation targets are independent.
template<class Device> class Recordings {
    enum Stop {listening,finish,interrupt,discard};
    struct Job {
        std::string id,action,locale,ack;
        Json input;
        std::atomic<Stop> stop{listening};
        std::optional<Clip> saved;
        Job(std::string id,std::string action,std::string locale,Json input):
            id(std::move(id)),action(std::move(action)),locale(std::move(locale)),input(std::move(input)) {}
    };
    Device& device;
    Library<Device> library;
    Reply reply;
    Event emit;
    std::mutex mutex;
    std::condition_variable changed;
    std::shared_ptr<Job> active;
    std::string view,language;
    // Covers Escape between the worker returning and the renderer receiving
    // the result. Only the id of the just-finished dictation can revoke it.
    std::string completed;
    std::optional<Clip> latest;
    bool closing=false;
    std::thread worker;
    Time due=0; // worker only
    std::optional<Clip> shortcut; // worker only, never a transcript or chat id

    void schedule(const Page& page) {
        due=page.minutes?std::min<Time>(page.next,now()+60000):forever;
        if (page.removed) {
            const bool expired=shortcut && shortcut->expires(page.minutes)<=now();
            if (expired) shortcut.reset();
            emit("","recordings.changed",{{"lastExpired",expired}});
        }
    }
    void maintain() {
        try {
            auto page=library.refresh(now(),false);
            schedule(page);
        } catch (...) {due=now()+60000;}
    }
    Json decode(Job& job,const Take& take,const Check& cancelled) {
        if (cancelled()) throw Error{"cancelled"};
        try {
            auto text=device.transcribe(take,job.locale,cancelled);
            require(!cancelled(),"cancelled");
            require(text.size()<=65536 && text.find_first_not_of(" \r\n\t")!=std::string::npos,
                    "dictation_unmatched");
            return text;
        } catch (Error&) {throw;}
        catch (...) {throw Error{"dictation_service"};}
    }
    Json dictate(Job& job) {
        Take take;
        auto stop=[&]{return job.stop.load()!=listening;};
        if (stop()) throw Error{"cancelled"};
        try {
            device.record(take,stop,[&](const char* name,Json value) {
                if (!stop()) emit(job.id,name,std::move(value));
            });
        } catch (...) {
            if (!take.valid()) throw;
            take.partial=true;
        }
        if (job.stop==discard) throw Error{"cancelled"};
        require(take.valid(),"dictation_audio");
        if (job.stop==listening && job.input.at("held")==true) {
            // A held take at the limit remains cancellable until release.
            emit(job.id,"voiceLimit",take.partial);
            std::unique_lock<std::mutex> lock(mutex);
            // The input endpoint has already closed. A renderer failure,
            // loss of foreground or window shutdown also wakes this wait.
            changed.wait(lock,stop);
        }
        if (job.stop==discard) throw Error{"cancelled"};
        if (job.stop==interrupt) take.partial=true;
        if (job.stop<interrupt) emit(job.id,"voiceEnd",true);
        try {
            job.saved=library.save(take,now());
            due=0;
        } catch (...) {
            if (job.stop<interrupt) emit(job.id,"voiceUnsaved",true);
        }
        if (job.stop>=interrupt) throw Error{"cancelled"};
        if (job.saved) emit(job.id,"voiceStored",{{"clip",job.saved->key},{"partial",take.partial}});
        // A gap can remove a negation or the end of a sentence. Offer only an
        // explicit review from the library for interrupted captures.
        if (take.partial) throw Error{job.saved?"dictation_audio":"recording_io"};
        if (take.bytes.find_first_not_of('\0')==std::string::npos) throw Error{"dictation_silent"};
        const auto expires=job.saved?job.saved->expires(library.period()):forever;
        return decode(job,take,[&]{return job.stop>=interrupt || now()>=expires;});
    }
    Json execute(Job& job) {
        const auto& action=job.action;
        const auto& input=job.input;
        if (action=="revoke") {library.remove(*job.saved);return true;}
        if (action=="listen") return dictate(job);
        if (job.stop!=listening) throw Error{"cancelled"};
        if (action=="open" || action=="list") {
            auto offset=action=="open"?0:number(input.at("offset"));
            auto page=library.refresh(now(),true);
            schedule(page);
            return page.rows(offset,device.supported(job.locale));
        }
        if (action=="period") {
            library.setPeriod(number(input.at("minutes")),number(input.at("previous")),input.at("confirm")==true);
            due=0;
            auto page=library.refresh(now(),false);
            schedule(page);
            return true;
        }
        auto clip=Clip::parse(input.at("clip").template get<std::string>());
        require(clip.has_value());
        if (action=="delete") {
            require(input.at("confirm")==true);
            library.remove(*clip);
            return true;
        }
        Take take;
        auto expires=library.read(*clip,take,now());
        auto cancelled=[&]{return job.stop!=listening || now()>=expires;};
        if (cancelled()) throw Error{"cancelled"};
        if (action=="retry") {
            require(device.supported(job.locale),"recording_unsupported");
            return decode(job,take,cancelled);
        }
        require(action=="play");
        try {device.play(take,cancelled);}
        catch (...) {throw Error{"recording_play"};}
        require(!cancelled(),"cancelled");
        return true;
    }
    void run() {
        const bool initialized=device.initialize();
        try {device.clearPending();} catch (...) {}
        for (;;) {
            std::unique_lock<std::mutex> lock(mutex);
            if (!active && closing) break;
            if (!active && due<=now()) {
                lock.unlock();
                maintain();
                continue;
            }
            if (!active) {
                if (due==forever) changed.wait(lock);
                else changed.wait_for(lock,std::chrono::milliseconds(std::max<Time>(1,due-now())));
                continue;
            }
            auto job=active;
            lock.unlock();
            Json result;
            const char* error="";
            try {
                if (!initialized) throw Error{"dictation_service"};
                result=execute(*job);
            } catch (Error e) {error=e.code;}
            catch (const Json::exception&) {error="invalid";}
            catch (...) {error="recording_io";}
            lock.lock();
            const auto* revokeError="";
            if (job->action=="listen" && job->saved) {
                if (job->stop==discard) {
                    lock.unlock();
                    try {library.remove(*job->saved);}
                    catch (...) {revokeError="recording_io";}
                    lock.lock();
                } else {
                    if (job->stop<interrupt) shortcut=job->saved;
                    completed=job->id;
                    latest=std::move(job->saved);
                }
            }
            if (job->stop>=interrupt && job->action!="revoke") {error="cancelled";result=nullptr;}
            active.reset();
            lock.unlock();
            if (!job->ack.empty()) reply(job->ack,true,revokeError);
            reply(job->id,std::move(result),error);
        }
        if (initialized) device.uninitialize();
    }
    void stop(bool leaving) {
        if (active && active->action!="revoke" && (leaving || active->action!="listen") &&
            active->stop<interrupt) active->stop=interrupt;
        view.clear();
        language.clear();
        changed.notify_all();
    }
public:
    Recordings(Device& device,Reply callback,Event event):
        device(device),library(device),reply(std::move(callback)),emit(std::move(event)) {}
    Recordings(const Recordings&)=delete;
    ~Recordings() {shutdown();}
    void start() {worker=std::thread([this]{run();});}
    void shutdown() {
        {
            std::lock_guard<std::mutex> lock(mutex);
            closing=true;
            stop(true);
        }
        if (worker.joinable()) worker.join();
    }
    void hide() {
        std::lock_guard<std::mutex> lock(mutex);
        stop(true);
    }
    bool busy() {
        std::lock_guard<std::mutex> lock(mutex);
        return active || !view.empty();
    }
    // Return true when the terminal reply will arrive asynchronously.
    bool submit(const std::string& id,const Json& input,bool foreground,bool blocked) {
        std::lock_guard<std::mutex> lock(mutex);
        const bool listen=input.at("op")=="listen";
        const std::string action=listen?"listen":input.value("action","");
        const std::string lease=input.value("view","");
        if (action=="close") {
            if (!view.empty() && lease==view) stop(false);
            return false;
        }
        require(!closing && foreground && ordinary(input),"cancelled");
        require(!blocked,"busy");
        if (!listen) require(token(lease,24));
        std::string locale=language;
        if (listen || action=="open") {
            require(view.empty() && !active,"busy");
            locale=input.value("locale","");
            require(locale=="en-US" || locale=="zh-CN" || locale=="ja-JP","dictation_language");
            if (listen) require(input.at("archive")==true && input.at("held").is_boolean());
        } else {
            require(lease==view,"cancelled");
            if (action=="end") {
                require(active && active->id==input.at("target") && input.at("cancel")==true &&
                        (active->action=="retry" || active->action=="play"),"cancelled");
                active->stop=interrupt;
                return false;
            }
            require(action=="list" || action=="delete" || action=="period" ||
                    action=="play" || action=="retry");
            require(!active,"busy");
        }
        active=std::make_shared<Job>(id,action,locale,input);
        completed.clear();
        latest.reset();
        if (action=="open") {view=lease;language=locale;}
        changed.notify_all();
        return true;
    }
    bool finishListening(const std::string& id,const std::string& target,bool cancel,bool erase) {
        std::lock_guard<std::mutex> lock(mutex);
        if (active && active->action=="listen" && active->id==target) {
            const auto next=cancel?(erase?discard:interrupt):finish;
            if (active->stop>=next) return false;
            active->stop=next;
            if (next==discard) active->ack=id;
            changed.notify_all();
            return next==discard;
        }
        if (!active && latest && target==completed && cancel && erase) {
            active=std::make_shared<Job>(id,"revoke","",nullptr);
            active->saved=std::move(latest);
            latest.reset();
            completed.clear();
            changed.notify_all();
            return true;
        }
        return false;
    }
};
} // namespace vey::windows::recording
