// SPDX-License-Identifier: MIT
package app.wxen.vey;

import static app.wxen.vey.RecordingChecks.*;
import android.media.AudioRecord;
import android.media.AudioTrack;
import android.os.Build;
import java.util.Arrays;
import java.util.HashSet;
import java.util.function.BooleanSupplier;
import org.json.JSONObject;

/** Deterministic capture, save, inference and UI interleavings. No Android service. */
final class ArchiveChecks {
    private static final class Decoder implements Recordings.Decoder {
        Fixture f;
        int calls;
        boolean available=true,fail;
        short[] decoded;
        String text="result";
        public boolean available(String locale) {
            check("zh-CN".equals(locale));
            return available;
        }
        public String transcribe(short[] pcm,int rate,String locale,BooleanSupplier stop) {
            check(!stop.getAsBoolean()&&"zh-CN".equals(locale)&&rate==16000);
            check(empty(AudioRecord.used)&&AudioRecord.created==AudioRecord.released);
            check(f.vault.writes>0&&f.vault.staging().records.isEmpty());
            check(pcm.length>0&&pcm.length<=RecordingLibrary.SAMPLES);
            check(pcm[0]==(AudioRecord.zero?0:-388));
            decoded=pcm;calls++;
            if(fail)throw new IllegalStateException();
            return text;
        }
    }

    private static JSONObject request(boolean held) {
        return new JSONObject().put("archive",true).put("held",held).put("locale","zh-CN")
            .put("localOnly",false).put("private",false).put("temporary",false);
    }

    private static String begin(Fixture f,JSONObject request) {
        String id="l"+(++f.number);
        f.controller.listen(id,request,k->{f.permissions++;return f.granted;});
        return id;
    }

    private static String finish(Fixture f,String target,boolean cancel,boolean discard) {
        String id="f"+(++f.number);
        f.controller.finishListening(id,new JSONObject().put("target",target).put("cancel",cancel).put("discard",discard));
        return id;
    }

    private static RecordingLibrary.Clip clip(Fixture f,String id) {
        JSONObject value=(JSONObject)f.values.get(id+"-voiceStored");
        check(value!=null&&value.keys().equals(new HashSet<>(Arrays.asList("clip","partial"))));
        RecordingLibrary.Clip clip=new RecordingLibrary.Clip(value.optString("clip"));
        check(f.vault.records.containsKey(clip.key)&&Boolean.valueOf(clip.partial).equals(value.opt("partial")));
        return clip;
    }

    private static void scopes() {
        int mics=AudioRecord.started;
        Fixture plain=new Fixture(null);
        check(!plain.controller.archiveDictation());
        plain.error(begin(plain,request(false)),"recording_unsupported");
        check(plain.permissions==0&&plain.vault.writes==0);
        Decoder decoder=new Decoder();
        Fixture f=decoder.f=new Fixture(decoder);
        check(f.controller.archiveDictation());
        for(String flag:new String[]{"temporary","private","localOnly"}) {
            for(Object value:new Object[]{true,"false",0,null})
                f.error(begin(f,request(false).put(flag,value)),"cancelled");
        }
        for(Object value:new Object[]{"true",false,1,null})
            f.error(begin(f,request(false).put("archive",value)),"cancelled");
        f.error(begin(f,request(false).put("held","true")),"cancelled");
        f.error(begin(f,request(false).put("locale","fr")),"dictation_language");
        f.controller.foreground(false);
        f.error(begin(f,request(false)),"cancelled");
        f.controller.foreground(true);
        f.page(f.send("open"));
        f.error(begin(f,request(false)),"busy");
        f.ok(f.send("close"));
        check(f.permissions==0);
        f.granted=false;
        String permission=begin(f,request(true));
        f.granted=true;f.drain();
        check(!f.output.containsKey(permission)&&!f.controller.open());
        f.error(finish(f,permission,false,false),"cancelled");
        String early=begin(f,request(true));
        f.ok(finish(f,early,false,false));f.error(early,"dictation_silent");
        String cancel=begin(f,request(false));
        f.ok(finish(f,cancel,true,true));f.error(cancel,"cancelled");
        Object lease=new Object();check(Microphone.claim(lease));
        f.error(begin(f,request(false)),"busy");Microphone.release(lease);
        check(AudioRecord.started==mics&&f.vault.writes==0&&decoder.calls==0);
        AudioRecord.denied=true;f.error(begin(f,request(false)),"permission");AudioRecord.denied=false;
        AudioRecord.stall=true;f.error(begin(f,request(false)),"dictation_audio");AudioRecord.stall=false;
        check(!f.controller.open()&&f.vault.writes==0&&decoder.calls==0);
    }

    private static void gesture(int api) {
        Build.VERSION.SDK_INT=api;
        Decoder decoder=new Decoder();
        Fixture f=decoder.f=new Fixture(decoder);
        int mics=AudioRecord.started;
        AudioRecord.limit=RecordingLibrary.SAMPLES;
        String held=begin(f,request(true));f.drain();
        check(f.controller.open()&&f.events.contains(held+"-voiceLimit-false"));
        check(f.events.contains(held+"-voiceReady-true")&&f.events.contains(held+"-voiceLevel-1"));
        check(f.events.contains(held+"-voiceSamples-960000")&&f.vault.writes==0&&decoder.calls==0);
        f.error(begin(f,request(false)),"busy");
        f.error(f.send("open"),"busy");
        f.error(finish(f,"wrong",true,true),"cancelled");
        f.controller.finishListening("bad",new JSONObject().put("target",held).put("cancel",true));
        f.error("bad","cancelled");
        f.ok(finish(f,held,true,true));f.error(held,"cancelled");
        check(empty(AudioRecord.used)&&f.vault.writes==0);
        String tap=begin(f,request(false));f.drain();
        check(f.events.contains(tap+"-voiceEnd-960000"));
        check("result".equals(f.output.get(tap))&&decoder.calls==1&&empty(decoder.decoded));
        RecordingLibrary.Clip first=clip(f,tap);
        check(!first.partial&&first.samples==960000&&AudioRecord.started==mics+2);
        AudioRecord.limit=3200;
        String brief=begin(f,request(true));
        AudioRecord.afterRead=()->{
            finish(f,brief,false,false);
            finish(f,brief,false,false);
        };
        f.drain();
        check("result".equals(f.output.get(brief))&&clip(f,brief).samples==1600&&f.vault.writes==2);
        check(f.events.contains(brief+"-voiceEnd-1600")&&empty(decoder.decoded));
        f.error(finish(f,tap,true,true),"cancelled");
        check(f.vault.records.containsKey(first.key));
        String cut=begin(f,request(false));f.error(cut,"dictation_audio");
        check(clip(f,cut).partial&&clip(f,cut).samples==3200&&decoder.calls==2);
        String interrupted=begin(f,request(true));f.drain();
        check(f.events.contains(interrupted+"-voiceLimit-true")&&!f.output.containsKey(interrupted));
        f.ok(finish(f,interrupted,false,false));f.error(interrupted,"dictation_audio");
        check(clip(f,interrupted).partial&&f.vault.writes==4&&decoder.calls==2);
        check(AudioRecord.started==mics+5&&AudioRecord.created==AudioRecord.released);
    }

    private static String take(Fixture f) {
        AudioRecord.limit=4800;
        String id=begin(f,request(false));
        AudioRecord.afterRead=()->finish(f,id,false,false);
        return id;
    }

    private static void failure() {
        Decoder decoder=new Decoder();
        Fixture f=decoder.f=new Fixture(decoder);
        int mics=AudioRecord.started;
        f.vault.refuseMove=true;
        String save=take(f);f.drain();
        check(f.events.contains(save+"-voiceSaveFailed-1600")&&!f.output.containsKey(save));
        check(f.vault.writes==0&&!empty(AudioRecord.used)&&f.vault.staging().records.isEmpty()&&decoder.calls==0);
        f.vault.refuseMove=false;f.vault.corrupt=true;
        f.ok(finish(f,save,false,false));
        check(f.vault.writes==0&&!empty(AudioRecord.used)&&f.vault.staging().records.isEmpty());
        f.vault.corrupt=false;
        f.ok(finish(f,save,false,false));
        check("result".equals(f.output.get(save))&&f.vault.writes==1&&decoder.calls==1);
        check(AudioRecord.started==mics+1&&empty(AudioRecord.used));
        f.vault.drop=true;
        String abandon=take(f);f.drain();
        f.ok(finish(f,abandon,true,true));f.error(abandon,"cancelled");
        check(empty(AudioRecord.used)&&decoder.calls==1&&f.vault.writes==1);
        f.vault.drop=false;
        decoder.available=false;
        String absent=take(f);f.error(absent,"recording_unsupported");clip(f,absent);
        check(decoder.calls==1&&f.vault.writes==2&&empty(AudioRecord.used));
        decoder.available=true;
        f.reject=true;
        String busy=take(f);f.error(busy,"busy");clip(f,busy);
        f.reject=false;
        decoder.fail=true;
        String failed=take(f);f.error(failed,"dictation_unmatched");clip(f,failed);
        decoder.fail=false;
        for(String bad:new String[]{"",null,"  ",new String(new char[16385]).replace((char)0,'x')}) {
            decoder.text=bad;
            String invalid=take(f);f.error(invalid,"dictation_unmatched");clip(f,invalid);
            check(empty(decoder.decoded));
        }
        AudioRecord.zero=true;
        decoder.text=null;
        String silent=take(f);f.error(silent,"dictation_unmatched");
        String key=clip(f,silent).key;
        check(f.vault.records.get(key).length==3200);
        AudioRecord.zero=false;
        check(f.vault.writes==9&&AudioRecord.started==mics+10);
        mics=AudioRecord.started;
        int plays=AudioTrack.plays,writes=f.vault.writes;
        decoder.text="reviewed";
        String saved=clip(f,failed).key;
        f.page(f.send("open"));
        f.ok(f.run(f.command("play").put("clip",saved)));
        String retry=f.run(f.command("retry").put("clip",saved));f.drain();
        check(AudioTrack.plays==plays+1&&"reviewed".equals(f.output.get(retry)));
        check(f.vault.writes==writes&&AudioRecord.started==mics&&empty(decoder.decoded));
        f.error(finish(f,silent,true,true),"cancelled");
        f.ok(f.send("close"));
    }

    private static void races() {
        Decoder decoder=new Decoder();
        Fixture f=decoder.f=new Fixture(decoder);
        String capture=begin(f,request(true));
        AudioRecord.afterRead=()->f.controller.foreground(false);
        f.error(capture,"cancelled");
        check(clip(f,capture).partial&&decoder.calls==0&&f.vault.writes==1&&empty(AudioRecord.used));
        f.controller.foreground(true);f.drain();
        String pause=take(f);
        f.vault.afterPublish=()->f.controller.foreground(false);
        f.error(pause,"cancelled");
        check(!clip(f,pause).partial&&decoder.calls==0&&f.vault.writes==2&&empty(AudioRecord.used));
        f.controller.foreground(true);f.drain();
        String discard=take(f);
        f.vault.afterPublish=()->finish(f,discard,true,true);
        f.error(discard,"cancelled");
        check(!f.values.containsKey(discard+"-voiceStored")&&f.vault.records.size()==2&&decoder.calls==0);
        String cancelled=take(f);
        f.worker.removeFirst().run();f.worker.removeFirst().run();
        check(f.recognition.size()==1&&f.vault.records.size()==3);
        f.ok(finish(f,cancelled,true,true));
        f.error(cancelled,"cancelled");
        check(f.vault.records.size()==2&&decoder.calls==0);
        String queued=take(f);
        f.worker.removeFirst().run();f.worker.removeFirst().run();
        f.recognition.removeFirst().run();
        check(!f.output.containsKey(queued)&&decoder.calls==1);
        f.controller.foreground(false);f.error(queued,"cancelled");
        check(!clip(f,queued).partial&&f.vault.records.size()==3&&empty(decoder.decoded));
        f.controller.foreground(true);f.drain();
        String late=take(f);f.drain();
        check("result".equals(f.output.get(late))&&f.vault.records.size()==4);
        f.ok(finish(f,late,true,true));
        f.error(finish(f,late,true,true),"cancelled");
        check(f.vault.records.size()==3);
        String failedDiscard=take(f);f.drain();
        f.vault.blocked=true;f.error(finish(f,failedDiscard,true,true),"recording_io");f.vault.blocked=false;
        check(f.vault.records.size()==4);
        f.vault.fail=true;
        String failed=take(f);f.drain();
        check(f.values.containsKey(failed+"-voiceSaveFailed"));
        f.controller.foreground(false);f.error(failed,"cancelled");
        check(empty(AudioRecord.used)&&f.vault.records.size()==4&&f.vault.staging().records.isEmpty());
        f.controller.foreground(true);f.drain();
        String transientFailure=take(f);f.drain();
        check(f.values.containsKey(transientFailure+"-voiceSaveFailed"));
        f.vault.fail=false;
        int calls=decoder.calls;
        f.controller.foreground(false);f.error(transientFailure,"cancelled");
        check(!clip(f,transientFailure).partial&&f.vault.records.size()==5&&empty(AudioRecord.used));
        check(decoder.calls==calls);
        f.controller.foreground(true);f.drain();
        String old=take(f);
        f.worker.removeFirst().run();
        f.controller.close();
        String fresh=take(f);f.drain();
        check("cancelled".equals(f.errors.get(old))&&"result".equals(f.output.get(fresh)));
        check(!clip(f,old).key.equals(clip(f,fresh).key));
        check(f.vault.records.size()==7&&AudioRecord.created==AudioRecord.released);
    }

    static void run() {
        int before=checks;
        scopes();
        for(int api:new int[]{26,31,33,36})gesture(api);
        failure();races();
        System.out.println("Optional composer archive passed "+(checks-before)+
            " assertions for admission, delayed decisions, PCM metering, save retry, interruption and revocation.");
    }
}
