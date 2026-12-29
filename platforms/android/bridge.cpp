// SPDX-License-Identifier: MIT
#include "../shared/native/engine.h"
#include "../shared/native/public-page.h"
#include <jni.h>
#include <stdexcept>

namespace {
using namespace vey::client;

void check(JNIEnv* env) {
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        throw std::runtime_error("platform");
    }
}

Bytes readBytes(JNIEnv* env, jbyteArray input, jsize limit = -1) {
    if (!input) throw std::runtime_error("null");
    jsize n = env->GetArrayLength(input);
    if (limit > n) throw std::runtime_error("bound");
    if (limit >= 0) n = limit;
    Bytes data(static_cast<size_t>(n),'\0');
    env->GetByteArrayRegion(input,0,n,reinterpret_cast<jbyte*>(data.data()));
    check(env);
    return data;
}

jbyteArray makeBytes(JNIEnv* env, std::string_view value) {
    auto n = static_cast<jsize>(value.size());
    auto result = env->NewByteArray(n);
    check(env);
    if (!result) throw std::bad_alloc();
    env->SetByteArrayRegion(result,0,n,reinterpret_cast<const jbyte*>(value.data()));
    check(env);
    return result;
}

struct Slice {
    const Sink& receive;
    const std::atomic_bool& cancelled;
};

struct Frame {
    JNIEnv* env;
    explicit Frame(JNIEnv* e) : env(e) {
        if (env->PushLocalFrame(12) != 0) throw std::bad_alloc();
    }
    ~Frame() {env->PopLocalFrame(nullptr);}
};

class AndroidHost final : public Host {
    JNIEnv* env;
    jobject bridge;
    jmethodID method(const char* name, const char* signature) {
        // A synchronous receive() re-enters JNI below exchange(). CheckJNI
        // on JDK 17 expects the class reference in this native invocation.
        auto type = env->GetObjectClass(bridge);
        check(env);
        auto result = env->GetMethodID(type,name,signature);
        check(env);
        env->DeleteLocalRef(type);
        if (!result) throw std::runtime_error("method");
        return result;
    }
public:
    AndroidHost(JNIEnv* e, jobject o) : env(e),bridge(o) {
        deferDelta=[this](const std::string& id,uint64_t ticket) {
            Frame frame(env);
            const auto scheduled=env->CallBooleanMethod(bridge,method("deferDelta","([BJ)Z"),
                                                        makeBytes(env,id),static_cast<jlong>(ticket));
            check(env);
            return scheduled==JNI_TRUE;
        };
        restricted=[this](std::string_view text) {
            Frame frame(env);
            auto blocked=env->CallBooleanMethod(bridge,method("restricted","([B)Z"),makeBytes(env,text));
            check(env);
            return blocked==JNI_TRUE;
        };
    }
    Bytes read(const std::string& name) override {
        Frame frame(env);
        auto value = env->CallObjectMethod(bridge,method("read","(Ljava/lang/String;)[B"),
                                           env->NewStringUTF(name.c_str()));
        check(env);
        return readBytes(env,static_cast<jbyteArray>(value));
    }
    void write(const std::string& name, const Bytes& value) override {
        Frame frame(env);
        env->CallVoidMethod(bridge,method("write","(Ljava/lang/String;[B)V"),
                            env->NewStringUTF(name.c_str()),makeBytes(env,value));
        check(env);
    }
    void erase(const std::string& name) override {
        Frame frame(env);
        env->CallVoidMethod(bridge,method("erase","(Ljava/lang/String;)V"),env->NewStringUTF(name.c_str()));
        check(env);
    }
    void emit(const Json& value) override {
        Frame frame(env);
        env->CallVoidMethod(bridge,method("emit","([B)V"),makeBytes(env,value.dump()));
        check(env);
    }
    bool offlineDemo() const override {return true;}
    bool offlineCalculator() const override {return true;}
    Response request(const Request& r, const Sink& receive, const std::atomic_bool& cancelled) override {
        if (r.publicPage && !page::permitted(r)) return {0,0,"page_destination",{}};
        Frame frame(env);
        Json req{{"id",r.id},{"method",r.method},{"url",r.url},{"headers",r.headers},
                 {"body",r.body},{"proxy",r.proxy},{"localChat",r.localChat},{"modelRequest",r.modelRequest},
                 {"modelDiscovery",r.modelDiscovery}};
        if(r.timeoutMillis>0)req["timeoutMillis"]=r.timeoutMillis;
        if(r.publicPage)req["publicPage"]=true;
        page::Payload pageData;
        const Sink buffer=[&](std::string_view chunk){return !cancelled&&pageData.append(chunk);};
        Slice stream{r.publicPage ? buffer : receive,cancelled};
        auto reply = env->CallObjectMethod(bridge,method("exchange","([BJ)[B"),
                                           makeBytes(env,req.dump()),reinterpret_cast<jlong>(&stream));
        check(env);
        auto result = Json::parse(readBytes(env,static_cast<jbyteArray>(reply)));
        if (r.publicPage) {
            auto type=page::format(result.value("pageMime",""),"");
            type.ascii=result.value("pageASCII",false);
            return pageData.deliver(result.value("status",0),result.value("error",""),type,receive,cancelled);
        }
        return {result.value("status",0),result.value("proxyStatus",0),
                result.value("error",""),result.value("session",""),result.value("modelError","")};
    }
};
} // namespace

// The app loads this library before constructing its Transport. Share the
// exact destination and media rules with the Windows implementation.
extern "C" JNIEXPORT jboolean JNICALL Java_app_wxen_vey_Transport_publicAddress(
        JNIEnv* env, jclass, jbyteArray raw) {
    try {
        const auto value = readBytes(env, raw);
        return page::publicAddress(reinterpret_cast<const unsigned char*>(value.data()),value.size());
    } catch (...) {return false;}
}

extern "C" JNIEXPORT jstring JNICALL Java_app_wxen_vey_Transport_publicFormat(
        JNIEnv* env, jclass, jbyteArray mime, jbyteArray encoding) {
    try {
        const auto type = page::format(readBytes(env,mime), readBytes(env,encoding));
        if (type.mime.empty()) return nullptr;
        const auto result=std::string(type.mime)+(type.ascii ? ";ascii" : "");
        return env->NewStringUTF(result.c_str());
    } catch (...) {return nullptr;}
}

extern "C" JNIEXPORT jbyteArray JNICALL Java_app_wxen_vey_Bridge_run(
        JNIEnv* env, jobject owner, jbyteArray payload) {
    try {
        AndroidHost host(env,owner);
        return makeBytes(env,vey::client::run(host,readBytes(env,payload)));
    } catch (...) {return nullptr;}
}

// Construct the checker on the callback's own thread. No worker environment,
// response pointer or decoder survives into this independent JNI entry.
extern "C" JNIEXPORT jbyteArray JNICALL Java_app_wxen_vey_Bridge_takeDelta(
        JNIEnv* env,jobject owner,jbyteArray key,jlong ticket,jboolean stage) {
    try {
        AndroidHost local(env,owner);
        jbyteArray encoded=nullptr;
        const auto state=vey::client::takeDelta(readBytes(env,key),static_cast<uint64_t>(ticket),
            local.restricted,[&](const std::string& text){
                encoded=makeBytes(env,text);
                return encoded!=nullptr;
            },stage?vey::client::DeltaPass::stage:vey::client::DeltaPass::main);
        if(state==vey::client::DeltaStatus::retry)return env->NewByteArray(0);
        if(state==vey::client::DeltaStatus::background)return env->NewByteArray(1);
        if(state==vey::client::DeltaStatus::ready||state==vey::client::DeltaStatus::staged)return encoded;
    } catch(...) {}
    return nullptr;
}

extern "C" JNIEXPORT jboolean JNICALL Java_app_wxen_vey_Bridge_claimDelta(
        JNIEnv* env,jobject,jbyteArray key,jlong ticket) {
    try {
        using namespace vey::client;
        return takeDelta(readBytes(env,key),static_cast<uint64_t>(ticket),{},{},DeltaPass::commit)==DeltaStatus::ready;
    } catch(...) {return JNI_FALSE;}
}

extern "C" JNIEXPORT void JNICALL Java_app_wxen_vey_Bridge_cancel(
        JNIEnv* env, jclass, jbyteArray payload) {
    try {vey::client::cancel(readBytes(env,payload));} catch (...) {}
}

extern "C" JNIEXPORT void JNICALL Java_app_wxen_vey_Bridge_answer(
        JNIEnv* env, jclass, jbyteArray payload, jbyteArray challenge, jboolean approve) {
    try {vey::client::answer(readBytes(env,payload),readBytes(env,challenge),approve);} catch (...) {}
}

extern "C" JNIEXPORT jboolean JNICALL Java_app_wxen_vey_Bridge_receive(
        JNIEnv* env, jclass, jlong handle, jbyteArray bytes, jint count) {
    try {
        auto* stream = reinterpret_cast<Slice*>(handle);
        return count >= 0 && stream && stream->receive(readBytes(env,bytes,count));
    } catch (...) {return false;}
}

extern "C" JNIEXPORT jboolean JNICALL Java_app_wxen_vey_Bridge_stopped(
        JNIEnv*, jclass, jlong handle) {
    auto* stream = reinterpret_cast<Slice*>(handle);
    return !stream || stream->cancelled.load();
}

#include "../shared/native/photo.h"
extern "C" JNIEXPORT jbyteArray JNICALL Java_app_wxen_vey_Bridge_stagePhoto(
        JNIEnv* env, jclass, jbyteArray token, jbyteArray pixels, jbyteArray preview) {
    try {
        return makeBytes(env,vey::client::photo::stage(readBytes(env,token),
            readBytes(env,pixels),readBytes(env,preview)).dump());
    } catch (...) {return nullptr;}
}
extern "C" JNIEXPORT void JNICALL Java_app_wxen_vey_Bridge_discardPhoto(JNIEnv*,jclass) {
    vey::client::photo::discard();
}
