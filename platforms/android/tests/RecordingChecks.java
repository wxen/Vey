// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.AudioTrack;
import android.os.Build;
import android.os.Handler;
import java.util.*;
import org.json.*;

public final class RecordingChecks {
    static int checks;
    static void check(boolean b) {if(!b)throw new AssertionError("failed #"+checks);checks++;}
    interface Attempt {void run() throws Exception;}
    static void rejected(Attempt a) {
        try {a.run();throw new AssertionError("accepted #"+checks);}
        catch (Exception expected) {checks++;}
    }
    static boolean empty(short[] pcm) {for (short v:pcm)if(v!=0)return false;return true;}
    static void archive() throws Exception {
        Vault v=new Vault();
        RecordingLibrary library=new RecordingLibrary(v);
        long now=1700000000000L;
        short[] input={-32768,-240,-1,0,1,240,32767};
        check(library.period()==0&&library.refresh(now,false).next==Long.MAX_VALUE&&v.scans==0);
        rejected(()->library.save(input,0,false,now));
        rejected(()->library.save(input,8,false,now));
        rejected(()->library.save(input,3,false,-2));
        rejected(()->library.configure(-1,0,true));
        rejected(()->library.configure(Long.MAX_VALUE,0,true));
        rejected(()->library.configure(10,0,false));
        rejected(()->library.configure(10,45,true));
        RecordingLibrary.Clip a=library.save(input,7,false,now);
        RecordingLibrary.Clip b=library.save(input,6,true,now+61000);
        check(Arrays.equals(v.records.get(a.key),new byte[]{0,-128,16,-1,-1,-1,0,0,1,0,-16,0,-1,127}));
        check(Arrays.equals(input,library.read(a,now+1000000000L)));
        check(!a.key.equals(b.key)&&a.samples==7&&!a.partial&&b.partial);
        RecordingLibrary restored=new RecordingLibrary(v);
        RecordingLibrary.Page page=restored.refresh(now+365000000000L,true);
        check(page.clips.size()==2&&page.clips.get(0).key.equals(b.key)&&page.clips.get(1).key.equals(a.key));
        v.records.put("foreign",new byte[]{1});
        v.records.put("take_3_8_0_invalid",new byte[]{1});
        check(restored.refresh(now,true).clips.size()==2);
        for(String key:new String[]{"../"+a.key,a.key+"/x","take_0_8_1_bad","retention_minutes_v1",a.key+".new",
                a.key.replace("_7_","_960001_"),a.key.replace("_7_","_0_")})
            rejected(()->new RecordingLibrary.Clip(key));
        restored.configure(1,0,true);
        check(library.period()==1);
        check(library.refresh(now+59999,true).clips.size()==2);
        v.blocked=true;rejected(()->library.refresh(now+60000,true));v.blocked=false;
        page=library.refresh(now+60000,true);
        check(page.removed&&page.clips.size()==1&&page.next==now+121000&&!v.records.containsKey(a.key));
        check(v.records.containsKey("foreign")&&v.records.containsKey("take_3_8_0_invalid"));
        rejected(()->library.read(a,now));
        rejected(()->library.read(b,now+121000));
        check(!v.records.containsKey(b.key));
        restored.configure(120,1,false);
        rejected(()->restored.configure(119,120,false));
        restored.configure(60,120,true);
        restored.configure(0,60,false);
        check(library.period()==0);
        v.drop=true;rejected(()->library.save(input,7,false,now));rejected(()->library.configure(1,0,true));v.drop=false;
        v.fail=true;rejected(()->library.save(input,7,false,now));v.fail=false;
        v.refuseMove=true;rejected(()->library.save(input,7,false,now));v.refuseMove=false;
        v.corrupt=true;rejected(()->library.save(input,7,false,now));v.corrupt=false;
        check(v.staging().records.isEmpty()&&library.refresh(now,true).clips.isEmpty());
        v.staging().records.put(a.key,new byte[]{1});
        library.refresh(now,false);
        check(v.staging().records.isEmpty()&&library.refresh(now,true).clips.isEmpty());
        RecordingLibrary.Clip c=library.save(input,7,false,now);
        v.records.put(c.key,new byte[]{1,2,3});
        rejected(()->library.read(c,now));
        library.delete(c);check(!v.records.containsKey(c.key));
        v.records.put("retention_minutes_v1",new byte[]{1,2,3});
        rejected(()->library.refresh(now,true));
        check(v.records.containsKey("foreign"));
    }

    static final class Fixture {
        final Handler main=new Handler();
        final Deque<Runnable> worker=new ArrayDeque<>(),recognition=new ArrayDeque<>();
        boolean reject;
        final Vault vault=new Vault();
        final RecordingLibrary library=new RecordingLibrary(vault);
        final Map<String,Object> output=new HashMap<>();
        final Map<String,String> errors=new HashMap<>();
        final List<String> events=new ArrayList<>();
        final Map<String,Object> values=new HashMap<>();
        final Recordings controller;
        int number,permissions,changes;
        boolean granted=true;
        final String view="a12345678901234567890123";
        Fixture(Recordings.Decoder decoder) {
            controller=new Recordings(main,worker::addLast,library,new RecordingAudio(new Context()),decoder,
                task->{
                    if(reject)throw new java.util.concurrent.RejectedExecutionException();
                    recognition.addLast(task);
                },
                (id,value,e)->{
                    check(!output.containsKey(id));
                    output.put(id,value);
                    if(e!=null)errors.put(id,e);
                },(id,name,v)->{
                    events.add(id+"-"+name+"-"+v);
                    values.put(id+"-"+name,v);
                },()->changes++);
            controller.foreground(true);drain();
        }
        void drain() {
            for(int count=0;!worker.isEmpty()||!main.calls.isEmpty()||!recognition.isEmpty();count++) {
                if(count>10000)throw new AssertionError("runaway queue");
                if(!worker.isEmpty())worker.removeFirst().run();
                else if(!recognition.isEmpty())recognition.removeFirst().run();
                else main.calls.removeFirst().run();
            }
        }
        JSONObject command(String action) {
            return new JSONObject().put("view",view).put("action",action).put("temporary",false)
                .put("private",false).put("localOnly",false).put("locale","zh-CN");
        }
        String run(JSONObject q) {
            String id="r"+(++number);
            controller.submit(id,q,k->{permissions++;return granted;});
            return id;
        }
        String send(String action) {return run(command(action));}
        String finish(String target,boolean cancel) {
            return run(command("end").put("target",target).put("cancel",cancel));
        }
        JSONObject page(String id) {
            drain();check(output.get(id) instanceof JSONObject);return (JSONObject)output.get(id);
        }
        JSONArray list() {return (JSONArray)page(run(command("list").put("offset",0))).opt("rows");}
        void error(String id,String code) {
            drain();if(!code.equals(errors.get(id)))throw new AssertionError("Expected "+id+" "+code+" got "+errors);
            checks++;
        }
        void ok(String id) {drain();check(Boolean.TRUE.equals(output.get(id))&&!errors.containsKey(id));}
    }

    static void lifecycle(int api) throws Exception {
        Build.VERSION.SDK_INT=api;
        Fixture f=new Fixture(null);
        for(String flag:new String[]{"temporary","private","localOnly"}) {
            f.error(f.run(f.command("open").put(flag,true)),"cancelled");
            f.error(f.run(f.command("open").put(flag,"false")),"cancelled");
        }
        f.error(f.run(f.command("open").put("locale","bad")),"invalid");
        f.error(f.send("record"),"cancelled");
        check(f.permissions==0);
        JSONObject opened=f.page(f.send("open"));
        check(opened.opt("retry")==Boolean.FALSE&&((JSONArray)opened.opt("rows")).length()==0);
        f.error(f.send("open"),"busy");
        f.error(f.run(f.command("record").put("view","b12345678901234567890123")),"cancelled");
        f.error(f.run(f.command("delete").put("confirm",true).put("clip","../../other")),"invalid");
        f.error(f.run(f.command("period").put("minutes","1").put("previous",0).put("confirm",true)),"invalid");
        f.error(f.run(f.command("period").put("minutes",1).put("previous",0).put("confirm",false)),"invalid");
        f.granted=false;int started=AudioRecord.started;
        String permission=f.send("record");f.drain();f.granted=true;
        check(f.permissions==1&&!f.output.containsKey(permission)&&AudioRecord.started==started);
        Object legacy=new Object();
        check(Microphone.claim(legacy));Microphone.release(new Object());
        f.error(f.send("record"),"busy");Microphone.release(legacy);
        check(AudioRecord.started==started);
        String never=f.send("record");f.ok(f.finish(never,true));f.error(never,"cancelled");
        check(AudioRecord.started==started&&f.vault.writes==0);
        AudioRecord.denied=true;f.error(f.send("record"),"permission");AudioRecord.denied=false;
        AudioRecord.buffer=-1;f.error(f.send("record"),"dictation_audio");AudioRecord.buffer=512;
        AudioRecord.rate=44100;f.error(f.send("record"),"dictation_audio");AudioRecord.rate=16000;
        AudioRecord.zero=true;f.error(f.send("record"),"dictation_audio");AudioRecord.zero=false;
        AudioRecord.stall=true;f.error(f.send("record"),"dictation_audio");AudioRecord.stall=false;
        if(api>=29){AudioRecord.muted=true;f.error(f.send("record"),"dictation_audio");AudioRecord.muted=false;}
        AudioRecord.limit=1600;
        String aborted=f.send("record");f.drain();
        check(f.events.contains(aborted+"-interrupted-1600")&&!empty(AudioRecord.used)&&f.vault.writes==0);
        f.error(f.send("record"),"busy");
        f.error(f.finish("wrong",true),"cancelled");
        f.ok(f.finish(aborted,true));f.error(aborted,"cancelled");
        check(empty(AudioRecord.used)&&f.list().length()==0);
        String interrupted=f.send("record");f.drain();
        f.controller.foreground(false);f.drain();
        check(empty(AudioRecord.used)&&!f.controller.open()&&f.vault.writes==0);
        f.error(interrupted,"cancelled");f.error(f.send("open"),"cancelled");
        f.controller.foreground(true);f.page(f.send("open"));
        String failedSave=f.send("record");f.drain();
        f.vault.refuseMove=true;f.ok(f.finish(failedSave,false));
        f.vault.refuseMove=false;f.ok(f.finish(failedSave,true));f.error(failedSave,"cancelled");
        check(f.vault.staging().records.isEmpty()&&f.list().length()==0&&empty(AudioRecord.used));
        String partial=f.send("record");f.drain();
        f.vault.fail=true;f.ok(f.finish(partial,false));
        check(f.events.contains(partial+"-saveFailed-1600")&&!empty(AudioRecord.used));
        f.vault.fail=false;f.ok(f.finish(partial,false));f.ok(partial);
        check(empty(AudioRecord.used)&&f.vault.writes==1&&f.list().length()==1);
        JSONObject row=f.list().get(0);
        String key=row.optString("clip");
        check(row.opt("partial")==Boolean.TRUE&&row.keys().equals(new HashSet<>(Arrays.asList("clip","samples","saved","partial"))));
        started=AudioRecord.started;
        int plays=AudioTrack.plays;
        f.ok(f.run(f.command("play").put("clip",key)));
        check(AudioTrack.plays==plays+1&&empty(AudioTrack.played)&&AudioRecord.started==started);
        AudioTrack.fail=true;f.error(f.run(f.command("play").put("clip",key)),"recording_play");AudioTrack.fail=false;
        AudioTrack.stall=true;f.error(f.run(f.command("play").put("clip",key)),"recording_play");AudioTrack.stall=false;
        AudioManager.denied=true;f.error(f.run(f.command("play").put("clip",key)),"recording_play");AudioManager.denied=false;
        AudioTrack.loseFocus=true;AudioTrack.stall=true;
        f.ok(f.run(f.command("play").put("clip",key)));AudioTrack.loseFocus=false;
        AudioTrack.noisy=true;f.ok(f.run(f.command("play").put("clip",key)));
        AudioTrack.stall=AudioTrack.noisy=false;
        check(AudioManager.requests==AudioManager.releases&&Context.noisy==null);
        String queued=f.run(f.command("play").put("clip",key));
        f.ok(f.finish(queued,true));f.error(queued,"cancelled");
        f.error(f.run(f.command("retry").put("clip",key)),"recording_unsupported");
        check(AudioRecord.started==started&&f.vault.writes==1);
        f.error(f.run(f.command("delete").put("clip",key)),"invalid");
        check(f.list().length()==1);
        f.ok(f.run(f.command("delete").put("clip",key).put("confirm",true)));
        check(f.list().length()==0);
        f.error(f.run(f.command("play").put("clip",key)),"recording_io");
        AudioRecord.limit=RecordingLibrary.SAMPLES;AudioRecord.zero=true;
        f.error(f.send("record"),"dictation_silent");AudioRecord.zero=false;
        String limit=f.send("record");f.drain();
        check(f.events.contains(limit+"-limit-960000")&&f.vault.writes==1);
        f.ok(f.finish(limit,false));f.ok(limit);
        check(f.list().length()==1&&f.list().get(0).opt("partial")==Boolean.FALSE);
        String max=f.list().get(0).optString("clip");
        check(f.vault.records.get(max).length==1920000);
        AudioRecord.limit=3200;
        final String stop=f.send("record");AudioRecord.afterRead=()->f.finish(stop,false);
        f.ok(stop);
        check(f.list().length()==2&&empty(AudioRecord.used));
        f.library.save(new short[]{1,2,3},3,false,System.currentTimeMillis()-60001);
        f.ok(f.run(f.command("period").put("previous",0).put("minutes",1).put("confirm",true)));
        check(f.library.period()==1&&f.list().length()==2&&f.main.timers.size()==1);
        f.library.save(new short[]{4},1,false,System.currentTimeMillis()-60001);
        int before=f.changes;
        f.main.fire();f.drain();
        check(f.changes==before+1&&f.list().length()==2);
        f.ok(f.run(f.command("period").put("previous",1).put("minutes",0).put("confirm",false)));
        check(f.main.timers.isEmpty()&&f.library.period()==0);
        AudioRecord.limit=1600;
        String late=f.send("record");f.drain();f.finish(late,false);
        f.controller.close();f.drain();
        check(empty(AudioRecord.used));
        f.page(f.send("open"));check(f.list().length()==3);
        f.ok(f.send("close"));
        check(AudioRecord.created==AudioRecord.released);
    }

    static final class SyntheticDecoder implements Recordings.Decoder {
        int calls;boolean ready=true,fail;
        short[] captured;
        public boolean available(String tag){return ready&&"zh-CN".equals(tag);}
        public String transcribe(short[] pcm,int rate,String locale,java.util.function.BooleanSupplier stopped) {
            check("zh-CN".equals(locale)&&rate==16000&&!stopped.getAsBoolean());
            check(Arrays.equals(pcm,new short[]{-387,231,68}));
            calls++;captured=pcm;
            if(fail)throw new IllegalStateException();
            return "fixture";
        }
    }

    static void decoder() throws Exception {
        int mics=AudioRecord.started;
        SyntheticDecoder decoder=new SyntheticDecoder();
        Fixture f=new Fixture(decoder);
        long now=System.currentTimeMillis();
        RecordingLibrary.Clip clip=f.library.save(new short[]{-387,231,68},3,false,now);
        check(f.page(f.send("open")).opt("retry")==Boolean.TRUE&&decoder.calls==0);
        JSONObject q=f.command("retry").put("clip",clip.key);
        String good=f.run(q);f.drain();
        check("fixture".equals(f.output.get(good))&&decoder.calls==1&&empty(decoder.captured));
        decoder.fail=true;f.error(f.run(q),"dictation_unmatched");
        check(f.list().length()==1&&empty(decoder.captured));
        decoder.ready=false;f.error(f.run(q),"recording_unsupported");decoder.ready=true;
        String cancel=f.run(q);f.ok(f.finish(cancel,true));f.error(cancel,"cancelled");
        check(decoder.calls==2&&AudioRecord.started==mics);
        decoder.fail=false;
        f.reject=true;f.error(f.run(q),"busy");f.reject=false;
        check(decoder.calls==2&&f.list().length()==1&&f.recognition.isEmpty());
        String queued=f.run(q);f.worker.removeFirst().run();
        check(f.recognition.size()==1&&f.worker.isEmpty());
        f.ok(f.finish(queued,true));f.error(queued,"cancelled");check(decoder.calls==2);
        String late=f.run(q);f.worker.removeFirst().run();f.recognition.removeFirst().run();
        check(!f.output.containsKey(late)&&decoder.calls==3&&empty(decoder.captured));
        f.controller.close();f.drain();
        f.error(late,"cancelled");check(f.output.get(late)==null&&AudioRecord.started==mics);
        for(int i=0;i<83;i++)f.library.save(new short[]{3},1,false,now+i+1);
        JSONObject first=f.page(f.send("open"));
        check(((JSONArray)first.opt("rows")).length()==40&&first.opt("more")==Boolean.TRUE);
        JSONObject last=f.page(f.run(f.command("list").put("offset",80)));
        check(((JSONArray)last.opt("rows")).length()==4&&last.opt("more")==Boolean.FALSE);
        f.error(f.run(f.command("list").put("offset",-1)),"invalid");
    }

    public static void main(String[] args) throws Exception {
        check(RecordingDecoder.create(new Context())==null);
        archive();
        for(int api:new int[]{26,31,33,36})lifecycle(api);
        decoder();
        ArchiveChecks.run();
        System.out.println("Recording library, capture, playback, cancellation, retention and gated decoder passed "+
                checks+" assertions. Synthetic AudioRecord instances created/released = "+AudioRecord.created+"/"+AudioRecord.released+
                ". Audio focus requests/relinquishments = "+AudioManager.requests+"/"+AudioManager.releases+".");
    }
}
