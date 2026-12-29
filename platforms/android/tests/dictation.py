#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run the production listener against synthetic Android callbacks, without a microphone."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess

source = Path(__file__).resolve().parents[1]/"src/app/wxen/vey/DeviceDictation.java"
stubs = {
    "android/content/Context.java": "package android.content; public class Context {}",
    "android/content/Intent.java": """package android.content;
public final class Intent {
    public final java.util.Map<String,Object> fields=new java.util.HashMap<>();
    public Intent(String action) {if (!action.equals("listen"))throw new AssertionError();}
    public Intent putExtra(String key,Object value){fields.put(key,value);return this;}
}
""",
    "android/os/Handler.java": """package android.os;
public final class Handler {
    public final java.util.Map<Runnable,Long> queue=new java.util.HashMap<>();
    public void removeCallbacks(Runnable call){queue.remove(call);}
    public boolean postDelayed(Runnable call,long ms){queue.put(call,ms);return true;}
    public void run(long ms) {
        for (Runnable call:new java.util.ArrayList<>(queue.keySet()))
            if (queue.get(call)==ms) {queue.remove(call);call.run();}
    }
}
""",
    "android/os/SystemClock.java": """package android.os;
public final class SystemClock {public static long now;public static long uptimeMillis(){return now;}}
""",
    "android/os/Bundle.java": """package android.os;
public final class Bundle {
    private final java.util.ArrayList<String> words=new java.util.ArrayList<>();
    public Bundle(String s){words.add(s);}
    public java.util.ArrayList<String> getStringArrayList(String key){return words;}
}
""",
    "android/view/HapticFeedbackConstants.java": """package android.view;
public final class HapticFeedbackConstants {public static final int GESTURE_START=1,GESTURE_END=2;}
""",
    "android/view/View.java": """package android.view;
public final class View {
    public String haptics="";
    public boolean focused=true;
    public boolean isShown(){return true;}
    public boolean hasWindowFocus(){return focused;}
    public boolean performHapticFeedback(int action){haptics+=action;return true;}
    public android.content.Context getContext(){return new android.content.Context();}
}
""",
    "android/speech/RecognizerIntent.java": """package android.speech;
public final class RecognizerIntent {
    public static final String ACTION_RECOGNIZE_SPEECH="listen",EXTRA_LANGUAGE="lang",
        EXTRA_LANGUAGE_MODEL="model",LANGUAGE_MODEL_FREE_FORM="free",EXTRA_PARTIAL_RESULTS="partial",
        EXTRA_PREFER_OFFLINE="offline";
}
""",
    "android/speech/RecognitionListener.java": """package android.speech;
import android.os.Bundle;
public interface RecognitionListener {
    void onReadyForSpeech(Bundle b);void onBeginningOfSpeech();void onRmsChanged(float rms);
    void onEndOfSpeech();void onError(int error);void onResults(Bundle b);
    void onPartialResults(Bundle b);void onBufferReceived(byte[] bytes);void onEvent(int e,Bundle b);
}
""",
    "android/speech/SpeechRecognizer.java": """package android.speech;
import android.content.*;
public final class SpeechRecognizer {
    public static final String RESULTS_RECOGNITION="words";
    public static final int ERROR_INSUFFICIENT_PERMISSIONS=1,ERROR_AUDIO=2,ERROR_SPEECH_TIMEOUT=3,
        ERROR_NO_MATCH=4,ERROR_LANGUAGE_UNAVAILABLE=5,ERROR_LANGUAGE_NOT_SUPPORTED=6,ERROR_RECOGNIZER_BUSY=7;
    public static SpeechRecognizer last;
    public RecognitionListener listener;
    public int stops,cancels,destroys;
    public Intent intent;
    public static SpeechRecognizer createOnDeviceSpeechRecognizer(Context context){return last=new SpeechRecognizer();}
    public void setRecognitionListener(RecognitionListener value){listener=value;}
    public void startListening(Intent request){intent=request;}
    public void stopListening(){stops++;}
    public void cancel(){cancels++;listener.onError(ERROR_NO_MATCH);}
    public void destroy(){destroys++;listener.onResults(new android.os.Bundle("late"));}
}
""",
    "app/wxen/vey/DictationChecks.java": """package app.wxen.vey;
import android.os.*;
import android.speech.SpeechRecognizer;
import android.view.View;
import java.util.*;

public final class DictationChecks {
    static final Handler handler=new Handler();
    static final View view=new View();
    static final List<String> events=new ArrayList<>();
    static int checks;
    static void check(boolean ok){checks++;if(!ok)throw new AssertionError(checks+" "+events);}
    static DeviceDictation start(String language) {
        check(handler.queue.isEmpty());
        events.clear();view.haptics="";
        DeviceDictation d=new DeviceDictation("A",handler,view,
            (id,event,value)->events.add(id+"/"+event+"/"+value),
            (id,text,error)->events.add(id+"/result/"+(error==null?text:error)));
        d.start(language);
        return d;
    }
    static void finished(String value) {
        check(events.get(events.size()-1).equals("A/result/"+value));
        check(events.stream().filter(e->e.startsWith("A/result/")).count()==1);
        check(handler.queue.isEmpty());
        check(SpeechRecognizer.last.destroys==1);
    }
    public static void main(String[] args) {
        for (String locale:new String[]{"en-US","zh-CN","ja-JP"}) {
            DeviceDictation d=start(locale);
            SpeechRecognizer recognizer=SpeechRecognizer.last;
            check(recognizer.listener==d&&events.isEmpty());
            Map<String,Object> options=recognizer.intent.fields;
            check(options.get("lang").equals(locale)&&options.get("partial")==Boolean.TRUE&&
                options.get("offline")==Boolean.TRUE&&options.size()==4);
            d.onReadyForSpeech(null);d.onReadyForSpeech(null);
            d.onBeginningOfSpeech();d.onBeginningOfSpeech();
            check(events.equals(Arrays.asList("A/voiceReady/true","A/voiceSpeech/true")));
            check(view.haptics.equals("1"));
            d.onRmsChanged(Float.NaN);d.onRmsChanged(Float.POSITIVE_INFINITY);
            for (int i=0;i<1000;i++){d.onRmsChanged(5);SystemClock.now++;}
            check(Collections.frequency(events,"A/voiceLevel/5.0")==8);
            d.onPartialResults(new Bundle("early"));d.onPartialResults(new Bundle("latest"));
            check(events.size()==11&&events.get(10).equals("A/dictating/early"));
            handler.run(125);check(events.get(11).equals("A/dictating/latest"));
            d.stop(false);d.stop(false);d.onEndOfSpeech();d.onRmsChanged(35);
            check(recognizer.stops==1&&events.get(12).equals("A/voiceEnd/true")&&events.size()==13);
            d.onResults(new Bundle("final"));finished("final");
            check(recognizer.cancels==0&&view.haptics.equals("12"));
            d.onPartialResults(new Bundle("stale"));d.onError(99);d.onReadyForSpeech(null);d.stop(true);
            check(events.size()==14&&view.haptics.equals("12"));
            DeviceDictation cancelled=start(locale);
            cancelled.onPartialResults(new Bundle("one"));cancelled.onPartialResults(new Bundle("two"));
            cancelled.stop(true);finished("cancelled");
            check(SpeechRecognizer.last.cancels==1&&events.size()==2&&view.haptics.isEmpty());
            DeviceDictation failed=start(locale);
            failed.onPartialResults(new Bundle("one"));failed.onPartialResults(new Bundle("two"));
            failed.onError(3);finished("dictation_unmatched");check(events.get(1).equals("A/dictating/two"));
            DeviceDictation empty=start(locale);empty.onResults(new Bundle("  "));finished("dictation_unmatched");
            DeviceDictation late=start(locale);view.focused=false;
            late.onReadyForSpeech(null);late.onEndOfSpeech();handler.run(8000);finished("dictation_service");
            check(view.haptics.isEmpty());view.focused=true;
            start(locale);handler.run(10000);finished("dictation_service");
            start(locale).onReadyForSpeech(null);handler.run(60000);finished("dictation_service");
        }
        String[] errors={"dictation_service","permission","dictation_audio","dictation_silent",
            "dictation_unmatched","dictation_language","dictation_language","busy"};
        for(int i=0;i<errors.length;i++){start("en-US").onError(i);finished(errors[i]);}
        SpeechRecognizer previous=SpeechRecognizer.last;
        start("unsupported");check(previous==SpeechRecognizer.last&&events.equals(Collections.singletonList("A/result/dictation_language")));
        System.out.println("Silent on-device dictation passed "+checks+" assertions.");
    }
}
"""
}
with TemporaryDirectory(prefix="vey-dictation-") as tmp:
    root=Path(tmp)
    for path,text in stubs.items():
        target=root/path
        target.parent.mkdir(exist_ok=True,parents=True)
        target.write_text(text,encoding="utf-8")
    subprocess.run(["javac","--release","8","-encoding","UTF-8","-Xlint:all","-Werror","-d",root,
                    source,*sorted(root.rglob("*.java"))],check=True)
    subprocess.run(["java","-cp",root,"app.wxen.vey.DictationChecks"],check=True,timeout=20)
