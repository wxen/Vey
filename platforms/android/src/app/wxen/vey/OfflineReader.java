// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.os.Handler;
import android.speech.tts.TextToSpeech;
import android.speech.tts.UtteranceProgressListener;
import android.speech.tts.Voice;
import java.util.Locale;
import java.util.Set;
import java.util.function.BiConsumer;

/** One foreground reading per activity. A speak RPC remains pending until
 * the last audible chunk finishes. All state transitions run on main. */
final class OfflineReader {
    private final Context context;
    private final Handler main;
    private final BiConsumer<String,String> completion;
    private Reading active;

    OfflineReader(Context context, Handler main, BiConsumer<String,String> completion) {
        this.context = context;
        this.main = main;
        this.completion = completion;
    }

    void speak(String id, String text, String language) {
        cancel();
        if (text.isEmpty() || text.indexOf(0) >= 0) {
            completion.accept(id,"speech_failed");
            return;
        }
        Reading job = new Reading(id,text,Locale.forLanguageTag(language));
        active = job;
        job.watch(15000);
        try {
            job.engine = new TextToSpeech(context, status -> main.post(() -> job.initialize(status)));
        } catch (RuntimeException e) {job.finish("speech");}
    }

    void stop(String target) {
        if (active != null && active.id.equals(target)) cancel();
    }

    void cancel() {
        if (active != null) active.finish("cancelled");
    }

    private static boolean installed(Voice voice, Locale wanted) {
        if (voice == null || voice.isNetworkConnectionRequired() || wanted.getLanguage().isEmpty()
                || !wanted.getLanguage().equals(voice.getLocale().getLanguage())) return false;
        Set<String> features = voice.getFeatures();
        return features != null && !features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED);
    }

    private static int boundary(String text, int start, int limit) {
        int end = start + Math.min(text.length()-start,limit);
        if (end == text.length()) return end;
        if (Character.isHighSurrogate(text.charAt(end-1))) --end;
        for (int i=end;i>start+limit/2;i--) {
            char c=text.charAt(i-1);
            if (Character.isWhitespace(c) || ".!?。？！".indexOf(c)>=0) return i;
        }
        return end;
    }

    private final class Reading extends UtteranceProgressListener {
        final String id;
        final Locale wanted;
        final Runnable timeout = () -> finish("speech_failed");
        TextToSpeech engine;
        String text;
        String utterance;
        int position;

        Reading(String id, String text, Locale wanted) {
            this.id=id;
            this.text=text;
            this.wanted=wanted;
        }

        void watch(long ms) {
            main.removeCallbacks(timeout);
            main.postDelayed(timeout,ms);
        }

        void initialize(int status) {
            if (active != this || utterance != null) return;
            if (status != TextToSpeech.SUCCESS || engine == null) {finish("speech");return;}
            try {
                Voice best=null;
                for (Voice voice : engine.getVoices()) {
                    if (!installed(voice,wanted)) continue;
                    boolean exact=voice.getLocale().equals(wanted);
                    if (best == null || (exact && !best.getLocale().equals(wanted))
                            || (exact == best.getLocale().equals(wanted) && voice.getQuality()>best.getQuality()))
                        best=voice;
                }
                if (best == null || engine.setVoice(best) != TextToSpeech.SUCCESS) {finish("speech");return;}
                if (engine.setOnUtteranceProgressListener(this) != TextToSpeech.SUCCESS) {finish("speech_failed");return;}
                next();
            } catch (RuntimeException e) {finish("speech");}
        }

        // Queue at most one bounded chunk, and recheck the selected voice
        // before every handoff. A successful enqueue is not audible completion.
        void next() {
            if (position == text.length()) {finish(null);return;}
            try {
                if (!installed(engine.getVoice(),wanted)) {finish("speech");return;}
                int limit=Math.min(768,TextToSpeech.getMaxSpeechInputLength()-1);
                if (limit<2) {finish("speech_failed");return;}
                int end=boundary(text,position,limit);
                utterance=id+"-"+position;
                String part=text.substring(position,end);
                position=end;
                watch(30000);
                if (engine.speak(part,TextToSpeech.QUEUE_ADD,null,utterance) != TextToSpeech.SUCCESS)
                    finish("speech_failed");
            } catch (RuntimeException e) {finish("speech_failed");}
        }

        void finish(String error) {
            if (active != this) return;
            active=null;
            main.removeCallbacks(timeout);
            TextToSpeech previous=engine;
            engine=null;
            text=null;
            utterance=null;
            if (previous != null) {
                if (error != null) try {previous.stop();} catch (RuntimeException ignored) {}
                try {previous.shutdown();} catch (RuntimeException ignored) {}
            }
            completion.accept(id,error);
        }

        private boolean current(String part) {
            return active == this && part != null && part.equals(utterance);
        }
        @Override public void onStart(String part) {
            main.post(() -> {if (current(part)) watch(600000);});
        }
        @Override public void onDone(String part) {
            main.post(() -> {if (current(part)) next();});
        }
        @Override public void onStop(String part, boolean interrupted) {
            main.post(() -> {if (current(part)) finish("cancelled");});
        }
        @SuppressWarnings("deprecation")
        @Override public void onError(String part) {
            main.post(() -> {if (current(part)) finish("speech_failed");});
        }
        @Override public void onError(String part, int code) {onError(part);}
    }
}
