// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.media.AudioRecord;
import android.media.AudioTrack;
import android.os.Handler;
import android.util.AtomicFile;
import java.io.*;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.RejectedExecutionException;
import java.util.function.BooleanSupplier;
import org.json.JSONObject;

/** File-backed synthetic controller checks. Runs against both sides of the change. */
public final class HandoffChecks implements Recordings.Decoder {
    private static final boolean OBSERVE=Boolean.getBoolean("observe.vault");
    private static final Path ROOT=Paths.get(System.getProperty("java.io.tmpdir"));
    private static int checks,cases;
    private final Path directory;
    private final Vault vault;
    private final Recordings controller;
    private final Handler main=new Handler();
    private final Deque<Runnable> io=new ArrayDeque<>(),recognition=new ArrayDeque<>();
    private final Map<String,Object> replies=new HashMap<>();
    private final Map<String,String> errors=new HashMap<>();
    private RecordingLibrary.Clip clip;
    private int stored,failures,calls,length;
    private boolean reject,unavailable,decoderError;
    private Runnable admission,duringDecode;
    private short[] decoded;

    private static void check(boolean ok) {if (!ok) throw new AssertionError("check "+checks);checks++;}
    private static boolean zero(byte[] data) {for (byte b:data) if (b!=0) return false;return true;}
    private static boolean zero(short[] data) {for (short b:data) if (b!=0) return false;return true;}

    private HandoffChecks() {
        AtomicFile.beforeRead=AtomicFile.afterWrite=AtomicFile.afterRead=null;
        AtomicFile.staged=AtomicFile.archive=HostProvider.encryptions=HostProvider.decryptions=0;
        HostProvider.lastPlaintext=HostProvider.lastEncoded=null;
        Path area=ROOT.resolve("case"+(++cases));
        System.setProperty("java.io.tmpdir",area.toString());
        directory=area.resolve("dictation");
        Context context=new Context();
        vault=Vault.recordings(context);
        RecordingLibrary library=new RecordingLibrary(vault);
        controller=new Recordings(main,io::addLast,library,new RecordingAudio(context),this,
            task->{if (reject) throw new RejectedExecutionException();recognition.addLast(task);},
            (id,value,error)->{
                check(!replies.containsKey(id));
                replies.put(id,value);
                if (error!=null) errors.put(id,error);
            },(id,name,value)->{
                if ("voiceStored".equals(name)) {
                    stored++;
                    clip=new RecordingLibrary.Clip(((JSONObject)value).optString("clip"));
                }
                if ("voiceSaveFailed".equals(name)) failures++;
            },()->{});
        controller.foreground(true);
        drain();
    }

    private void drain() {
        while (!io.isEmpty()||!main.calls.isEmpty()||!recognition.isEmpty()) {
            if (!io.isEmpty()) io.removeFirst().run();
            else if (!recognition.isEmpty()) recognition.removeFirst().run();
            else main.calls.removeFirst().run();
        }
    }

    private JSONObject request() {
        return new JSONObject().put("view","a12345678901234567890123").put("locale","zh-CN")
                .put("temporary",false).put("private",false).put("localOnly",false);
    }
    private void submit(String action) {
        JSONObject command=request().put("action",action).put("offset",0);
        if (clip!=null) command.put("clip",clip.key);
        controller.submit(action,command,id->{throw new AssertionError();});
        drain();
    }
    private void finish(String id,boolean discard) {
        controller.finishListening(id,new JSONObject().put("target","auto").put("cancel",discard).put("discard",discard));
    }
    private void begin(int count) {
        length=AudioRecord.limit=count;
        AudioRecord.afterRead=count==RecordingLibrary.SAMPLES?null:()->finish("end",false);
        controller.listen("auto",request().put("archive",true).put("held",false),id->true);
    }

    @Override public boolean available(String locale) {
        check("zh-CN".equals(locale)&&zero(AudioRecord.used));
        if (admission!=null) {Runnable once=admission;admission=null;once.run();}
        return !unavailable;
    }
    @Override public String transcribe(short[] pcm,int rate,String locale,BooleanSupplier stop) {
        check("zh-CN".equals(locale)&&rate==16000&&!stop.getAsBoolean());
        check(AudioRecord.created==AudioRecord.released&&zero(AudioRecord.used));
        if (OBSERVE) check(zero(HostProvider.lastEncoded)&&zero(HostProvider.lastPlaintext));
        check(pcm.length==length&&pcm!=AudioRecord.used);
        for (int i=0;i<length;i++) if (pcm[i]!=(short)(i%777-388)) throw new AssertionError("PCM mismatch");
        calls++;decoded=pcm;
        if (duringDecode!=null) duringDecode.run();
        if (decoderError) throw new IllegalStateException();
        return "ok";
    }

    private void cleared() {
        check(AudioRecord.created==AudioRecord.released&&zero(AudioRecord.used));
        if (OBSERVE) check(zero(HostProvider.lastEncoded));
        if (OBSERVE) check(HostProvider.lastPlaintext==null||zero(HostProvider.lastPlaintext));
        check(decoded==null||zero(decoded));
        check(io.isEmpty()&&recognition.isEmpty()&&main.calls.isEmpty());
    }

    private static int normal(int count) {
        HandoffChecks f=new HandoffChecks();
        AtomicFile.afterRead=file->{
            if ("pending".equals(file.getParentFile().getName())) {
                while (!f.main.calls.isEmpty()) f.main.calls.removeFirst().run();
                check(!Files.exists(f.directory.resolve(file.getName()))&&f.stored==0&&f.calls==0);
            }
        };
        f.admission=()->{
            check(f.onlyTake().isFile()&&f.stored==0&&f.calls==0);
            check(AtomicFile.staged==1);
            if (OBSERVE) check(HostProvider.decryptions==1);
        };
        f.begin(count);f.drain();
        check(f.stored==1&&f.failures==0&&f.calls==1&&"ok".equals(f.replies.get("auto")));
        check(f.clip.samples==count&&!f.clip.partial&&f.onlyTake().length()==2L*count+29);
        check(AtomicFile.staged==1&&AtomicFile.archive==1);
        if (OBSERVE) check(HostProvider.encryptions==1);
        int automatic=HostProvider.decryptions;
        f.cleared();
        f.submit("open");f.submit("list");
        check(HostProvider.decryptions==automatic&&AtomicFile.archive==1);
        f.submit("retry");
        check(f.calls==2&&"ok".equals(f.replies.get("retry"))&&AtomicFile.archive==2);
        if (OBSERVE) check(HostProvider.decryptions==automatic+1);
        f.submit("play");
        check(Boolean.TRUE.equals(f.replies.get("play"))&&zero(AudioTrack.played)&&AudioTrack.played.length==count);
        check(AtomicFile.archive==3);
        f.cleared();
        if (!OBSERVE) return automatic;
        check(HostProvider.decryptions==automatic+2&&HostProvider.encryptions==1);
        System.out.println("samples="+count+" encrypt=1 staged_read=1 published_read=1 auto_decrypt="+automatic+
                " list_decrypt=0 retry_decrypt=1 play_decrypt=1");
        return automatic;
    }

    private File onlyTake() {
        File[] files=directory.toFile().listFiles(file->file.getName().startsWith("take_"));
        check(files!=null&&files.length==1);
        return files[0];
    }
    private static void flip(File file,int position) throws IOException {
        byte[] bytes=Files.readAllBytes(file.toPath());
        bytes[position<0?bytes.length-1:position]^=1;
        Files.write(file.toPath(),bytes);
    }

    private static void preCommit(String fault) throws Exception {
        HandoffChecks f=new HandoffChecks();
        AtomicFile.afterWrite=file->{
            if ("tag".equals(fault)) flip(file,-1);
            else if ("mismatch".equals(fault)) {
                AtomicFile.afterWrite=null;
                try {f.vault.staging().write(file.getName(),new byte[2*f.length]);}
                catch (Exception failure) {throw new IOException(failure);}
            } else Files.createDirectory(f.directory.resolve(file.getName()));
        };
        f.begin(1599);f.drain();
        check(f.failures==1&&f.stored==0&&f.calls==0&&!f.replies.containsKey("auto"));
        check(!zero(AudioRecord.used));
        if (OBSERVE) check(zero(HostProvider.lastEncoded));
        if (OBSERVE) check(HostProvider.lastPlaintext==null||zero(HostProvider.lastPlaintext));
        check(f.directory.resolve("pending").toFile().list().length==0);
        if ("collision".equals(fault)) Files.delete(f.onlyTake().toPath());
        AtomicFile.afterWrite=null;
        int captures=AudioRecord.started;
        f.finish("again",false);f.drain();
        check(f.stored==1&&f.calls==1&&AudioRecord.started==captures&&"ok".equals(f.replies.get("auto")));
        f.cleared();
    }

    private static void changed(String fault) {
        HandoffChecks f=new HandoffChecks();
        f.admission=()->{
            File file=f.onlyTake();
            try {
                switch (fault) {
                    case "missing": Files.delete(file.toPath());break;
                    case "truncated": Files.write(file.toPath(),new byte[12]);break;
                    case "version": flip(file,0);break;
                    case "iv": flip(file,1);break;
                    case "body": flip(file,13);break;
                    case "tag": flip(file,-1);break;
                    case "append": Files.write(file.toPath(),new byte[1],StandardOpenOption.APPEND);break;
                    case "oversize":
                        try (RandomAccessFile out=new RandomAccessFile(file,"rw")) {out.setLength(12*1024*1024+1);}
                        break;
                    case "io": AtomicFile.beforeRead=ignored->{throw new IOException();};break;
                    case "period": Files.write(f.directory.resolve("retention_minutes_v1"),new byte[2]);break;
                    case "valid replacement": f.vault.write(file.getName(),new byte[2*f.length]);break;
                    case "re-encrypted":
                        java.nio.ByteBuffer bytes=java.nio.ByteBuffer.allocate(2*f.length).order(java.nio.ByteOrder.LITTLE_ENDIAN);
                        for (int i=0;i<f.length;i++) bytes.putShort((short)(i%777-388));
                        f.vault.write(file.getName(),bytes.array());
                        break;
                    default: throw new AssertionError();
                }
            } catch (Exception failure) {throw new AssertionError(failure);}
        };
        f.begin(1600);f.drain();
        check(f.stored==1&&f.failures==0&&f.calls==0&&"recording_io".equals(f.errors.get("auto")));
        check(f.recognition.isEmpty());
        if (OBSERVE) check(HostProvider.decryptions==1);
        check(Files.exists(f.directory.resolve(f.clip.key))!=fault.equals("missing"));
        f.cleared();
        if ("tag".equals(fault)) {
            f.submit("open");f.submit("retry");f.submit("play");
            check("recording_io".equals(f.errors.get("retry"))&&"recording_io".equals(f.errors.get("play")));
            check(f.calls==0);
            if (OBSERVE) check(HostProvider.decryptions==3);
        }
    }

    private static void interrupted(String fault) {
        HandoffChecks f=new HandoffChecks();
        switch (fault) {
            case "unavailable": f.unavailable=true;break;
            case "rejected": f.reject=true;break;
            case "decoder": f.decoderError=true;break;
            case "background": f.admission=()->f.controller.foreground(false);break;
            case "discard": f.admission=()->f.finish("discard",true);break;
            case "reading": f.admission=()->AtomicFile.afterRead=file->f.controller.foreground(false);break;
            case "queued": break;
            case "running": f.duringDecode=()->f.finish("discard",true);break;
            default: throw new AssertionError();
        }
        f.begin(1600);
        if ("queued".equals(fault)) {
            f.io.removeFirst().run();f.io.removeFirst().run();
            check(f.recognition.size()==1&&f.calls==0);
            if (OBSERVE) check(zero(HostProvider.lastPlaintext));
            f.finish("discard",true);
        }
        f.drain();
        boolean discard=Arrays.asList("discard","queued","running").contains(fault);
        check(f.failures==0&&f.stored==(discard?0:1));
        check(f.calls==(("decoder".equals(fault)||"running".equals(fault))?1:0));
        String expected=f.unavailable?"recording_unsupported":f.reject?"busy":f.decoderError?"dictation_unmatched":"cancelled";
        check(expected.equals(f.errors.get("auto")));
        if (discard) {
            check(Boolean.TRUE.equals(f.replies.get("discard")));
            check(f.directory.toFile().listFiles(file->file.getName().startsWith("take_")).length==0);
        } else check(f.onlyTake().isFile());
        f.cleared();
    }

    public static void main(String[] args) throws Exception {
        HostProvider.install();
        int minute=normal(RecordingLibrary.SAMPLES),shortTake=normal(1599);
        if (OBSERVE && (minute!=1 || shortTake!=1))
            throw new AssertionError("automatic decryptions="+minute+"/"+shortTake+", expected 1/1");
        preCommit("tag");preCommit("mismatch");preCommit("collision");
        for (String fault:new String[]{"missing","truncated","version","iv","body","tag","append",
                "oversize","io","period","valid replacement","re-encrypted"}) changed(fault);
        for (String fault:new String[]{"unavailable","rejected","decoder","background","discard","reading","queued","running"})
            interrupted(fault);
        System.out.println((OBSERVE?"Observed":"Unmodified")+" file-backed handoff passed "+checks+
                " assertions in "+cases+" synthetic scenarios.");
    }
}
