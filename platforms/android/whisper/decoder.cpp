// SPDX-License-Identifier: MIT
#include <jni.h>
#include <whisper.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {
constexpr jlong model_bytes = 32152673;
constexpr int sample_rate = WHISPER_SAMPLE_RATE;
constexpr int frame = sample_rate / 50;
constexpr size_t max_bytes = 65536;
std::mutex inference;

struct Cancel {
    JavaVM * vm;
    JNIEnv * owner;
    jobject supplier;
    jmethodID poll;

    static bool stopped(void * data) {
        auto & c = *static_cast<Cancel *>(data);
        // The pinned engine polls on its calling thread. Fail closed if that
        // changes. Local JNI references cannot be used on worker threads.
        JNIEnv * env = nullptr;
        if (c.vm->GetEnv(reinterpret_cast<void **>(&env), JNI_VERSION_1_6) != JNI_OK ||
            env != c.owner || env->ExceptionCheck()) return true;
        bool stop = env->CallBooleanMethod(c.supplier, c.poll);
        return env->ExceptionCheck() || stop;
    }
};

struct Samples {
    std::array<jshort, frame> chunk{};
    std::vector<float> audio;
    explicit Samples(int n) : audio(n) {}
    ~Samples() {
        volatile float * out = audio.data();
        for (size_t i = 0; i < audio.size(); ++i) out[i] = 0;
        volatile jshort * tmp = chunk.data();
        for (size_t i = 0; i < chunk.size(); ++i) tmp[i] = 0;
    }

    // A conservative prefilter, not a speech detector. Require sustained,
    // changing energy in full 20 ms frames. Reject sparse clicks, stationary
    // tones and noise before the model can turn them into plausible words.
    bool read(JNIEnv * env, jshortArray source, int n) {
        double quietest = 1e30, loudest = 0;
        int accepted = 0, run = 0, longest = 0;
        for (int pos = 0; pos < n; pos += frame) {
            const int count = std::min(frame, n - pos);
            env->GetShortArrayRegion(source, pos, count, chunk.data());
            if (env->ExceptionCheck()) return false;
            double sum = 0, power = 0, change = 0, curvature = 0, previous = 0;
            for (int i = 0; i < count; ++i) {
                const double s = chunk[i];
                audio[pos + i] = static_cast<float>(s / 32768.0);
                sum += s;
                power += s * s;
                if (i > 0) {
                    const double step = s - chunk[i - 1];
                    change += step * step;
                    if (i > 1) curvature += (step - previous) * (step - previous);
                    previous = step;
                }
            }
            const double energy = power - sum * sum / count;
            // White noise has change near twice the energy. For a pure tone,
            // change squared approaches energy times second-difference power.
            if (count == frame && energy >= frame * 64.0 * 64.0 &&
                change > 0.001 * energy && change < energy &&
                change * change < 0.85 * energy * curvature) {
                quietest = std::min(quietest, energy);
                loudest = std::max(loudest, energy);
                ++accepted;
                longest = std::max(longest, ++run);
            } else run = 0;
        }
        return accepted >= 5 && longest >= 4 && loudest > 2.25 * quietest;
    }
};
}

extern "C" JNIEXPORT jbyteArray JNICALL
Java_app_wxen_vey_RecordingDecoder_decode(JNIEnv * env, jclass, jobject model, jshortArray pcm,
                                         jint rate, jint language, jobject stop) {
    try {
        const char * locales[] = {"en", "zh", "ja"};
        if (!model || !pcm || !stop || rate != sample_rate || language < 0 || language >= 3 ||
            env->GetDirectBufferCapacity(model) != model_bytes) return nullptr;
        void * buffer = env->GetDirectBufferAddress(model);
        const int n = env->GetArrayLength(pcm);
        if (!buffer || n < sample_rate / 5 || n > sample_rate * 60) return nullptr;
        std::unique_lock<std::mutex> lock(inference, std::try_to_lock);
        if (!lock.owns_lock()) return nullptr;
        jclass type = env->FindClass("java/util/function/BooleanSupplier");
        if (!type) return nullptr;
        Cancel cancel{nullptr, env, stop, env->GetMethodID(type, "getAsBoolean", "()Z")};
        if (!cancel.poll || env->GetJavaVM(&cancel.vm) != JNI_OK || Cancel::stopped(&cancel)) return nullptr;

        Samples samples(n);
        if (!samples.read(env, pcm, n) || Cancel::stopped(&cancel)) return nullptr;
        whisper_log_set([](ggml_log_level, const char *, void *) {}, nullptr);
        auto settings = whisper_context_default_params();
        settings.use_gpu = false;
        std::unique_ptr<whisper_context, decltype(&whisper_free)> context(
            whisper_init_from_buffer_with_params(buffer, model_bytes, settings), whisper_free);
        if (!context || Cancel::stopped(&cancel)) return nullptr;
        auto p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
        p.language = locales[language];
        p.translate = p.detect_language = false;
        p.no_context = p.suppress_blank = p.suppress_nst = true;
        p.debug_mode = p.print_special = p.print_progress = p.print_realtime = p.print_timestamps = false;
        p.n_threads = 2;
        p.greedy.best_of = 1;
        p.temperature_inc = 0;
        p.abort_callback = Cancel::stopped;
        p.abort_callback_user_data = &cancel;
        auto * ctx = context.get();
        if (whisper_full(ctx, p, samples.audio.data(), n) != 0 || Cancel::stopped(&cancel)) return nullptr;

        std::string text;
        const int count = whisper_full_n_segments(ctx);
        for (int i = 0; i < count; ++i) {
            float silence = whisper_full_get_segment_no_speech_prob(ctx, i);
            if (!std::isfinite(silence) || silence > p.no_speech_thold) continue;
            const char * segment = whisper_full_get_segment_text(ctx, i);
            if (!segment) return nullptr;
            text += segment;
            if (text.size() > max_bytes) return nullptr;
        }
        if (text.empty() || Cancel::stopped(&cancel)) return nullptr;
        // Whisper emits UTF-8, not JNI's modified UTF-8. Validate it in Java.
        jbyteArray result = env->NewByteArray(static_cast<jsize>(text.size()));
        if (result) env->SetByteArrayRegion(result, 0, static_cast<jsize>(text.size()),
                                           reinterpret_cast<const jbyte *>(text.data()));
        return result;
    } catch (...) {
        return nullptr;
    }
}
