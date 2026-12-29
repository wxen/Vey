// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.SystemClock;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.view.HapticFeedbackConstants;
import android.view.View;
import java.util.ArrayList;

/** One main-thread recognizer per request. Never retain microphone buffers. */
final class DeviceDictation implements RecognitionListener {
    interface Event {void post(String id,String event,Object value);}
    interface Result {void post(String id,String value,String error);}

    final String id;
    private final Handler main;
    private final View surface;
    private final Event event;
    private final Result result;
    private SpeechRecognizer recognizer;
    private boolean ready,heard,ended,closed,responded;
    private long nextLevel,nextText;
    private String pending;
    private final Runnable timeout=()->finish(null,"dictation_service");
    private final Runnable flush=this::emitPartial;

    DeviceDictation(String id,Handler main,View surface,Event event,Result result) {
        this.id=id;
        this.main=main;
        this.surface=surface;
        this.event=event;
        this.result=result;
    }

    void start(String locale) {
        if (!"en-US".equals(locale)&&!"zh-CN".equals(locale)&&!"ja-JP".equals(locale)) {
            finish(null,"dictation_language");
            return;
        }
        try {
            recognizer=SpeechRecognizer.createOnDeviceSpeechRecognizer(surface.getContext());
            recognizer.setRecognitionListener(this);
            watch(10000);
            recognizer.startListening(new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE,locale)
                    .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS,true)
                    .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE,true));
        } catch (SecurityException ex) {finish(null,"permission");}
        catch (RuntimeException ex) {finish(null,"dictation_service");}
    }

    void stop(boolean cancel) {
        if (closed) return;
        if (cancel) {finish(null,"cancelled");return;}
        if (ended) return;
        try {
            recognizer.stopListening();
            onEndOfSpeech();
        } catch (RuntimeException ex) {finish(null,"dictation_service");}
    }

    private void watch(long duration) {
        main.removeCallbacks(timeout);
        main.postDelayed(timeout,duration);
    }

    private void receivedInput() {
        if (responded || ended) return;
        responded=true;
        watch(60000);
    }

    private void haptic(int feedback) {
        if (surface.isShown()&&surface.hasWindowFocus()) surface.performHapticFeedback(feedback);
    }

    @Override public void onReadyForSpeech(Bundle params) {
        if (closed||ended||ready) return;
        receivedInput();
        ready=true;
        haptic(HapticFeedbackConstants.GESTURE_START);
        event.post(id,"voiceReady",true);
    }

    @Override public void onBeginningOfSpeech() {
        if (closed||ended||heard) return;
        receivedInput();
        heard=true;
        event.post(id,"voiceSpeech",true);
    }

    @Override public void onRmsChanged(float rmsdB) {
        if (closed||ended||!Float.isFinite(rmsdB)) return;
        receivedInput();
        long now=SystemClock.uptimeMillis();
        if (now<nextLevel) return;
        nextLevel=now+125;
        event.post(id,"voiceLevel",rmsdB);
    }

    @Override public void onEndOfSpeech() {
        if (closed||ended) return;
        ended=true;
        if (ready) haptic(HapticFeedbackConstants.GESTURE_END);
        event.post(id,"voiceEnd",true);
        watch(8000);
    }

    @Override public void onError(int error) {
        if (closed) return;
        String reason;
        switch (error) {
            case SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS: reason="permission";break;
            case SpeechRecognizer.ERROR_AUDIO: reason="dictation_audio";break;
            case SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED:
            case SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE: reason="dictation_language";break;
            case SpeechRecognizer.ERROR_SPEECH_TIMEOUT:
                reason=heard?"dictation_unmatched":"dictation_silent";break;
            case SpeechRecognizer.ERROR_NO_MATCH: reason="dictation_unmatched";break;
            case SpeechRecognizer.ERROR_RECOGNIZER_BUSY: reason="busy";break;
            default: reason="dictation_service";
        }
        finish(null,reason);
    }

    private static String first(Bundle bundle) {
        if (bundle==null) return null;
        ArrayList<String> words=bundle.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
        String text=words==null||words.isEmpty()?null:words.get(0);
        return text==null||text.trim().isEmpty()?null:text;
    }

    @Override public void onResults(Bundle bundle) {
        if (closed) return;
        String text=first(bundle);
        finish(text,text==null?"dictation_unmatched":null);
    }

    @Override public void onPartialResults(Bundle bundle) {
        if (closed) return;
        String text=first(bundle);
        if (text==null||text.length()>16384) return;
        receivedInput();
        heard=true;
        pending=text;
        main.removeCallbacks(flush);
        long wait=nextText-SystemClock.uptimeMillis();
        if (wait>0) main.postDelayed(flush,wait);
        else emitPartial();
    }

    private void emitPartial() {
        if (pending==null) return;
        event.post(id,"dictating",pending);
        pending=null;
        nextText=SystemClock.uptimeMillis()+125;
    }

    private void finish(String text,String error) {
        if (closed) return;
        closed=true;
        main.removeCallbacks(timeout);
        main.removeCallbacks(flush);
        if (error!=null&&!"cancelled".equals(error)) emitPartial();
        pending=null;
        if (ready&&!ended) haptic(HapticFeedbackConstants.GESTURE_END);
        if (recognizer!=null) {
            if (error!=null) try {recognizer.cancel();} catch (RuntimeException ignored) {}
            try {recognizer.destroy();} catch (RuntimeException ignored) {}
            recognizer=null;
        }
        result.post(id,text,error);
    }

    @Override public void onBufferReceived(byte[] buffer) {}
    @Override public void onEvent(int type,Bundle params) {}
}
