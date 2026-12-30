#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Exercise production Android recording code with synthetic APIs, no device or microphone."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess

base=Path(__file__).resolve().parent
src=base.parent/"src/app/wxen/vey"
stubs={
    "android/content/Context.java":"""package android.content;
public final class Context {
    public java.io.File getNoBackupFilesDir(){return new java.io.File(System.getProperty("java.io.tmpdir"));}
    public <T> T getSystemService(Class<T> type) {return type.cast(new android.media.AudioManager());}
    public static BroadcastReceiver noisy;
    public Intent registerReceiver(BroadcastReceiver receiver,IntentFilter filter) {
        if(noisy!=null)throw new AssertionError();noisy=receiver;return null;
    }
    public void unregisterReceiver(BroadcastReceiver receiver) {
        if(noisy!=receiver)throw new AssertionError();noisy=null;
    }
}
""",
    "android/content/BroadcastReceiver.java":"""package android.content;
public abstract class BroadcastReceiver {public abstract void onReceive(Context app,Intent intent);}
""",
    "android/content/Intent.java":"""package android.content;
public final class Intent {public String getAction(){return android.media.AudioManager.ACTION_AUDIO_BECOMING_NOISY;}}
""",
    "android/content/IntentFilter.java":"""package android.content;
public final class IntentFilter {public IntentFilter(String action) {}}
""",
    "android/os/Build.java":"""package android.os;
public final class Build {public static final class VERSION {public static int SDK_INT=36;}}
""",
    "android/os/SystemClock.java":"""package android.os;
public final class SystemClock {
    public static long time;
    public static long elapsedRealtime() {return time;}
    public static void sleep(long millis) {time+=millis;}
}
""",
    "android/os/Handler.java":"""package android.os;
import java.util.*;
public final class Handler {
    public final Deque<Runnable> calls=new ArrayDeque<>();
    public final Map<Runnable,Long> timers=new HashMap<>();
    public boolean post(Runnable r){calls.addLast(r);return true;}
    public boolean postDelayed(Runnable r,long delay){timers.put(r,delay);return true;}
    public void removeCallbacks(Runnable r){timers.remove(r);}
    public void fire() {for(Runnable r:new ArrayList<>(timers.keySet())){timers.remove(r);r.run();}}
}
""",
    "org/json/JSONObject.java":"""package org.json;
import java.util.*;
public final class JSONObject {
    private final Map<String,Object> fields=new HashMap<>();
    public Object opt(String k){return fields.get(k);}
    public String optString(String k){return fields.containsKey(k)?String.valueOf(fields.get(k)):"";}
    public JSONObject put(String k,Object v){fields.put(k,v);return this;}
    public Set<String> keys(){return fields.keySet();}
}
""",
    "org/json/JSONArray.java":"""package org.json;
import java.util.*;
public final class JSONArray {
    final java.util.List<JSONObject> values=new ArrayList<>();
    public JSONArray put(JSONObject value){values.add(value);return this;}
    public int length(){return values.size();}
    public JSONObject get(int i){return values.get(i);}
}
""",
    "android/media/AudioFormat.java":"""package android.media;
public final class AudioFormat {
    public static final int ENCODING_PCM_16BIT=2,CHANNEL_IN_MONO=16,CHANNEL_OUT_MONO=4;
    public static final class Builder {
        public Builder setSampleRate(int n){if(n!=16000)throw new AssertionError();return this;}
        public Builder setChannelMask(int n){if(n!=4)throw new AssertionError();return this;}
        public Builder setEncoding(int n){if(n!=2)throw new AssertionError();return this;}
        public AudioFormat build(){return new AudioFormat();}
    }
}
""",
    "android/media/MediaRecorder.java":"""package android.media;
public final class MediaRecorder {public static final class AudioSource {public static final int MIC=1;}}
""",
    "android/media/AudioRecordingConfiguration.java":"""package android.media;
public final class AudioRecordingConfiguration {public boolean isClientSilenced(){return AudioRecord.muted;}}
""",
    "android/media/AudioRecord.java":"""package android.media;
public final class AudioRecord {
    public static final int READ_NON_BLOCKING=1,STATE_INITIALIZED=1,RECORDSTATE_RECORDING=3;
    public static int created,started,released,reads,limit=1600,buffer=512,rate=16000;
    public static boolean muted,zero,stall,denied;
    public static Runnable afterRead;
    public static short[] used;
    public static int getMinBufferSize(int r,int c,int f){return buffer;}
    public AudioRecord(int source,int r,int c,int f,int n) {
        if(source!=1||r!=16000||c!=16||f!=2||n<buffer||created!=released)throw new AssertionError();
        created++;
    }
    public int getState(){return STATE_INITIALIZED;}
    public int getSampleRate(){return rate;}
    public int getChannelCount(){return 1;}
    public int getAudioFormat(){return 2;}
    public void startRecording(){if(denied)throw new SecurityException();started++;}
    public void stop(){}
    public void release(){released++;}
    public int getRecordingState(){return RECORDSTATE_RECORDING;}
    public AudioRecordingConfiguration getActiveRecordingConfiguration(){return new AudioRecordingConfiguration();}
    public int read(short[] pcm,int at,int count,int mode) {
        if(mode!=READ_NON_BLOCKING||count<1||at+count>pcm.length)throw new AssertionError();
        reads++;
        if(stall)return 0;
        if(at>=limit)return -6;
        int n=Math.min(count,limit-at);
        used=pcm;
        for(int i=0;i<n;i++)pcm[at+i]=zero?0:(short)((at+i)%777-388);
        if(afterRead!=null){Runnable r=afterRead;afterRead=null;r.run();}
        return n;
    }
}
""",
    "android/media/AudioAttributes.java":"""package android.media;
public final class AudioAttributes {
    public static final int USAGE_MEDIA=1,CONTENT_TYPE_SPEECH=2;
    public static final class Builder {
        public Builder setUsage(int u){if(u!=USAGE_MEDIA)throw new AssertionError();return this;}
        public Builder setContentType(int t){if(t!=CONTENT_TYPE_SPEECH)throw new AssertionError();return this;}
        public AudioAttributes build(){return new AudioAttributes();}
    }
}
""",
    "android/media/AudioFocusRequest.java":"""package android.media;
public final class AudioFocusRequest {
    public static final class Builder {
        public Builder(int gain){if(gain!=AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)throw new AssertionError();}
        public Builder setAudioAttributes(AudioAttributes a){return this;}
        public Builder setWillPauseWhenDucked(boolean b){if(!b)throw new AssertionError();return this;}
        public Builder setOnAudioFocusChangeListener(java.util.function.IntConsumer c){AudioManager.focus=c;return this;}
        public AudioFocusRequest build(){return new AudioFocusRequest();}
    }
}
""",
    "android/media/AudioManager.java":"""package android.media;
public final class AudioManager {
    public static final int AUDIOFOCUS_GAIN_TRANSIENT=2,AUDIOFOCUS_REQUEST_GRANTED=1;
    public static final String ACTION_AUDIO_BECOMING_NOISY="noisy";
    public static java.util.function.IntConsumer focus;
    public static boolean denied;
    public static int requests,releases;
    public int requestAudioFocus(AudioFocusRequest req){if(denied)return 0;requests++;return 1;}
    public int abandonAudioFocusRequest(AudioFocusRequest req){releases++;return 1;}
}
""",
    "android/media/AudioTrack.java":"""package android.media;
public final class AudioTrack {
    public static final int MODE_STATIC=0;
    public static int plays,released;
    public static short[] played;
    public static boolean fail,stall,loseFocus,noisy;
    public static final class Builder {
        public Builder setAudioAttributes(AudioAttributes a){return this;}
        public Builder setAudioFormat(AudioFormat f){return this;}
        public Builder setTransferMode(int m){if(m!=MODE_STATIC)throw new AssertionError();return this;}
        public Builder setBufferSizeInBytes(int n){if(n<=0)throw new AssertionError();return this;}
        public AudioTrack build(){return new AudioTrack();}
    }
    public int write(short[] pcm,int offset,int n){played=pcm;return fail?-1:n;}
    public void play(){plays++;if(loseFocus)AudioManager.focus.accept(-1);
        if(noisy)android.content.Context.noisy.onReceive(null,new android.content.Intent());
    }
    public void pause(){}
    public void release(){released++;}
    public int getPlaybackHeadPosition(){return stall?0:played.length;}
}
""",
    "app/wxen/vey/Vault.java":"""package app.wxen.vey;
import java.util.*;
import java.io.IOException;
final class Vault {
    final Map<String,byte[]> records=new HashMap<>();
    boolean fail,drop,blocked,refuseMove,corrupt;
    int writes,reads,scans;
    Runnable afterPublish;
    private Vault pending;
    Vault staging(){
        if(pending==null)pending=new Vault();
        pending.fail=fail;pending.drop=drop;pending.corrupt=corrupt;
        return pending;
    }
    void clearPending(){if(pending!=null)pending.records.clear();}
    void publish(String key)throws IOException {
        if(refuseMove||records.containsKey(key)||!pending.records.containsKey(key))throw new IOException();
        records.put(key,pending.records.remove(key));writes++;
        if(afterPublish!=null){Runnable r=afterPublish;afterPublish=null;r.run();}
    }
    static Vault recordings(android.content.Context app){return new Vault();}
    String[] names(){scans++;return records.keySet().toArray(new String[0]);}
    void write(String key,byte[] value)throws IOException{
        if(fail)throw new IOException();
        if(!drop)records.put(key,value.clone());
        if(corrupt)records.get(key)[0]^=1;
        writes++;Arrays.fill(value,(byte)0);
    }
    static final class Receipt {
        String key;
        byte[] value;
        void clear(){if(value!=null)Arrays.fill(value,(byte)0);value=null;}
    }
    byte[] read(String key){return read(key,null);}
    byte[] read(String key,Receipt receipt){
        reads++;
        byte[] value=records.getOrDefault(key,new byte[0]).clone();
        if(receipt!=null){receipt.key=key;receipt.value=value.clone();}
        return value;
    }
    void confirm(String key,Receipt receipt)throws IOException{
        if(!key.equals(receipt.key)||!Arrays.equals(records.get(key),receipt.value))throw new IOException();
    }
    void removeChecked(String key)throws IOException{if(blocked)throw new IOException();records.remove(key);}
}
"""
}
with TemporaryDirectory(prefix="vey-recordings-") as tmp:
    root=Path(tmp)
    for path,value in stubs.items():
        p=root/path
        p.parent.mkdir(exist_ok=True,parents=True)
        p.write_text(value,encoding="utf-8")
    files=[src/(name+".java") for name in ("RecordingLibrary","RecordingAudio","Recordings","Microphone","RecordingDecoder")]
    subprocess.run(["javac","--release","8","-encoding","UTF-8","-Xlint:all","-Werror","-d",root,
                    *files,base/"RecordingChecks.java",base/"ArchiveChecks.java",*sorted(root.rglob("*.java"))],check=True,timeout=90)
    subprocess.run(["java","-Xmx96m","-cp",root,"app.wxen.vey.RecordingChecks"],check=True,timeout=45)

    # Second pass with production Vault and a process-local test provider.
    # The old controller fixture above deliberately uses a map-backed fake.
    # Observe array references and count attempts in a disposable source
    # copy. The original JCE operations, key access and file I/O all run.
    vault=(src/"Vault.java").read_text(encoding="utf-8")
    for old,new in [
        ("cipher.doFinal(bytes);","cipher.doFinal(HostProvider.encrypt(name,bytes));"),
        ("cipher.doFinal(bytes, 13, bytes.length - 13)",
         "HostProvider.opened(name,cipher.doFinal(HostProvider.decrypt(name,bytes), 13, bytes.length - 13))"),
    ]:
        if vault.count(old)!=1:
            raise AssertionError("Review Vault observation points")
        vault=vault.replace(old,new)
    (root/"app/wxen/vey/Vault.java").write_text(vault,encoding="utf-8")
    classes=root/"file-checks"
    classes.mkdir()
    subprocess.run(["javac","--release","8","-encoding","UTF-8","-Xlint:all","-Werror","-d",classes,
                    *files,*sorted(root.rglob("*.java")),
                    *sorted((base/"recording-vault").glob("*.java"))],check=True,timeout=90)
    subprocess.run(["java","-Xmx96m","-Dobserve.vault=true",f"-Djava.io.tmpdir={root}","-cp",classes,
                    "app.wxen.vey.HandoffChecks"],check=True,timeout=45)

    # Compile again from untouched production sources. Use a fresh case
    # directory so the second pass cannot see records from the first.
    (root/"app/wxen/vey/Vault.java").unlink()
    plain=root/"pristine"
    plain.mkdir()
    subprocess.run(["javac","--release","8","-encoding","UTF-8","-Xlint:all","-Werror","-d",plain,
                    *files,src/"Vault.java",*sorted(root.rglob("*.java")),
                    *sorted((base/"recording-vault").glob("*.java")),base/"PublicationChecks.java"],check=True,timeout=90)
    for name in ("HandoffChecks","PublicationChecks"):
        subprocess.run(["java","-Xmx96m",f"-Djava.io.tmpdir={plain}","-cp",plain,
                        "app.wxen.vey."+name],check=True,timeout=45)
