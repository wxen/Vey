#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run OfflineReader with a silent Java fixture. No device, microphone or installed TTS engine."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess

source = Path(__file__).resolve().parents[1]/"src/app/wxen/vey/OfflineReader.java"
stubs = {
    "android/content/Context.java": """package android.content;
public class Context {}
""",
    "android/os/Handler.java": """package android.os;
import java.util.ArrayDeque;
public final class Handler {
    private final ArrayDeque<Runnable> queue = new ArrayDeque<>();
    public Runnable watchdog;
    public boolean post(Runnable work) {queue.add(work);return true;}
    public boolean postDelayed(Runnable work,long millis) {
        if (millis<=0 || watchdog!=null) throw new AssertionError();
        watchdog=work;
        return true;
    }
    public void removeCallbacks(Runnable work) {if (watchdog==work) watchdog=null;}
    public void drain() {while(!queue.isEmpty()) queue.remove().run();}
}
""",
    "android/speech/tts/UtteranceProgressListener.java": """package android.speech.tts;
public abstract class UtteranceProgressListener {
    public abstract void onStart(String id);
    public abstract void onDone(String id);
    public void onStop(String id,boolean interrupted) {}
    @Deprecated public abstract void onError(String id);
    public void onError(String id,int code) {}
}
""",
    "android/speech/tts/Voice.java": """package android.speech.tts;
import java.util.Collections;
import java.util.Locale;
import java.util.Set;
public final class Voice {
    private final Locale locale;
    private final boolean network,missing;
    private final int quality;
    public Voice(String tag,boolean remote,boolean notInstalled,int score) {
        locale=Locale.forLanguageTag(tag);
        network=remote;missing=notInstalled;quality=score;
    }
    public Locale getLocale(){return locale;}
    public int getQuality(){return quality;}
    public boolean isNetworkConnectionRequired(){return network;}
    public Set<String> getFeatures(){
        return missing?Collections.singleton(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED):Collections.emptySet();
    }
}
""",
    "android/speech/tts/TextToSpeech.java": """package android.speech.tts;
import android.content.Context;
import java.util.*;
public final class TextToSpeech {
    public static final int SUCCESS=0,ERROR=-1,QUEUE_ADD=1;
    public static final class Engine {public static final String KEY_FEATURE_NOT_INSTALLED="missing";}
    public interface OnInitListener {void onInit(int status);}
    public static TextToSpeech last;
    public static int getMaxSpeechInputLength(){return 10;}
    public final OnInitListener init;
    public final Set<Voice> voices=new LinkedHashSet<>();
    public final StringBuilder queued=new StringBuilder();
    public UtteranceProgressListener progress;
    public Voice selected,unexpected;
    public String current;
    public boolean fail;
    public int chunks,stopped,closed;
    public TextToSpeech(Context context,OnInitListener listener){last=this;init=listener;}
    public Set<Voice> getVoices(){return voices;}
    public Voice getVoice(){return unexpected==null?selected:unexpected;}
    public int setVoice(Voice v){selected=v;return SUCCESS;}
    public int setOnUtteranceProgressListener(UtteranceProgressListener v){progress=v;return SUCCESS;}
    public int speak(CharSequence value,int flags,Object unused,String token) {
        if(current!=null || flags!=QUEUE_ADD || closed!=0 || value.length()==0 ||
           value.length()>=getMaxSpeechInputLength() || Character.isLowSurrogate(value.charAt(0)) ||
           Character.isHighSurrogate(value.charAt(value.length()-1)) || getVoice().isNetworkConnectionRequired() ||
           !getVoice().getFeatures().isEmpty()) throw new AssertionError("unexpected engine dispatch");
        if (fail) return ERROR;
        queued.append(value);
        current=token;chunks++;
        progress.onStart(token);
        return SUCCESS;
    }
    public void done() {String key=current;current=null;progress.onDone(key);}
    public void stop(){stopped++;if(progress!=null)progress.onStop(current,true);}
    public void shutdown(){closed++;}
}
""",
    "app/wxen/vey/ReaderChecks.java": """package app.wxen.vey;
import android.os.Handler;
import android.content.Context;
import android.speech.tts.*;
import java.util.*;
public final class ReaderChecks {
    private static final Handler queue=new Handler();
    private static final Voice remote=new Voice("en-US",true,false,1000);
    private static final Voice missing=new Voice("en-US",false,true,1000);
    private static final Voice local=new Voice("en-US",false,false,1);
    private static final List<String> events=new ArrayList<>();
    private static final OfflineReader reader=new OfflineReader(new Context(),queue,(id,error)->events.add(id+"-"+error));
    private static int checks;
    private static void check(boolean passes){checks++;if(!passes)throw new AssertionError("check "+checks);}
    private static void ended(String outcome) {
        queue.drain();
        check(events.equals(Collections.singletonList(outcome)));
        check(queue.watchdog==null);
        events.clear();
    }
    private static TextToSpeech begin(String id,String input,String language) {
        reader.speak(id,input,language);
        return TextToSpeech.last;
    }
    private static void initialize(TextToSpeech t,Voice... voices) {
        t.voices.addAll(Arrays.asList(voices));
        t.init.onInit(TextToSpeech.SUCCESS);
        queue.drain();
    }
    public static void main(String[] args) {
        TextToSpeech old=begin("a","first","en-US");
        Runnable timeout=queue.watchdog;
        TextToSpeech fresh=begin("b","second","en-US");
        check(events.remove(0).equals("a-cancelled"));
        initialize(old,local);timeout.run();reader.stop("a");
        check(old.chunks==0&&old.closed==1&&fresh.closed==0&&events.isEmpty());
        initialize(fresh,remote,missing,new Voice("en-GB",false,false,600),local);
        check(fresh.selected==local&&fresh.chunks==1&&events.isEmpty());
        initialize(fresh,local);
        check(fresh.chunks==1&&events.isEmpty());
        fresh.done();
        ended("b-null");
        check(fresh.closed==1&&fresh.stopped==0);
        for(String tag:new String[]{"en-US","zh-CN","ja-JP"}) {
            String input="abcdefgh🚲 海边。春の夕焼け。City lights. The last line.";
            TextToSpeech engine=begin("long",input,tag);
            initialize(engine,new Voice(tag,false,false,100));
            check(engine.chunks==1&&events.isEmpty());
            while(engine.current!=null){
                String token=engine.current;
                check(events.isEmpty());
                engine.done();
                engine.progress.onDone(token);
                engine.progress.onError(token,1);
                queue.drain();
            }
            check(engine.queued.toString().equals(input)&&engine.chunks>2&&engine.closed==1);
            ended("long-null");
        }
        TextToSpeech unavailable=begin("c","test","en-US");
        initialize(unavailable,remote,missing,new Voice("fr-FR",false,false,10));
        check(unavailable.chunks==0);
        ended("c-speech");
        TextToSpeech replaced=begin("d","test","en-US");
        replaced.unexpected=remote;
        initialize(replaced,local);
        check(replaced.chunks==0);
        ended("d-speech");
        TextToSpeech midstream=begin("e","123456789 followed by text","en-US");
        initialize(midstream,local);
        midstream.unexpected=remote;
        midstream.done();
        ended("e-speech");
        check(midstream.chunks==1);
        TextToSpeech fail=begin("f","test","en-US");
        fail.fail=true;initialize(fail,local);
        ended("f-speech_failed");
        TextToSpeech pending=begin("g","init","en-US");
        reader.cancel();
        initialize(pending,local);
        ended("g-cancelled");check(pending.chunks==0&&pending.closed==1);
        TextToSpeech timed=begin("h","init","en-US");
        queue.watchdog.run();
        initialize(timed,local);
        ended("h-speech_failed");check(timed.chunks==0&&timed.closed==1);
        TextToSpeech interrupted=begin("i","hello","en-US");
        initialize(interrupted,local);
        String key=interrupted.current;
        interrupted.progress.onStop(key,true);
        interrupted.progress.onDone(key);
        ended("i-cancelled");
        TextToSpeech error=begin("j","hello","en-US");
        initialize(error,local);
        error.progress.onError(error.current,2);
        ended("j-speech_failed");
        TextToSpeech active=begin("k","test","en-US");
        initialize(active,local);
        TextToSpeech second=begin("l","new","en-US");
        check(events.remove(0).equals("k-cancelled"));
        initialize(second,local);
        active.done();
        active.progress.onError("k-0",3);
        reader.stop("k");
        queue.drain();
        check(events.isEmpty()&&second.closed==0);
        reader.stop("l");reader.cancel();
        ended("l-cancelled");check(second.closed==1);
        TextToSpeech stalled=begin("m","active","en-US");
        initialize(stalled,local);
        queue.watchdog.run();
        ended("m-speech_failed");
        System.out.println("Silent offline voice lifecycle passed "+checks+" assertions.");
    }
}
"""
}

with TemporaryDirectory(prefix="vey-reader-") as tmp:
    folder = Path(tmp)
    for filename, text in stubs.items():
        target = folder/filename
        target.parent.mkdir(exist_ok=True, parents=True)
        target.write_text(text, encoding="utf-8")
    subprocess.run(["javac","--release","8","-encoding","UTF-8","-Xlint:all","-Werror","-d",folder,
                    source,*sorted(folder.rglob("*.java"))], check=True)
    subprocess.run(["java","-cp",folder,"app.wxen.vey.ReaderChecks"],check=True,timeout=20)
