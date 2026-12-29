// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.os.Handler;
import java.util.Arrays;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.SynchronousQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.function.BooleanSupplier;
import java.util.function.Predicate;
import org.json.JSONArray;
import org.json.JSONObject;

/** Main-thread controller. Only metadata and an explicitly requested final text can cross the port. */
final class Recordings {
    interface Reply {void post(String id,Object value,String error);}
    interface Event {void post(String id,String name,Object value);}
    /** For a verified in-process PCM decoder only. Never substitute a microphone recognizer. */
    interface Decoder {
        boolean available(String locale);
        String transcribe(short[] pcm,int rate,String locale,BooleanSupplier cancelled) throws Exception;
    }
    private static final Executor SERIAL=Executors.newSingleThreadExecutor();
    // No queue of decrypted recordings. Keep expiry maintenance independent of inference.
    private static final Executor DECODE=new ThreadPoolExecutor(0,1,30,TimeUnit.SECONDS,new SynchronousQueue<>());
    private final Handler main;
    private final Executor recognition;
    private final Executor io;
    private final RecordingLibrary library;
    private final RecordingAudio audio;
    private final Decoder decoder;
    private final Reply reply;
    private final Event event;
    private final Runnable changed;
    private final Runnable maintenance=this::maintain;
    private String view,locale;
    private Operation active;
    private boolean foreground;

    private static final class Operation {
        final String id,action;
        volatile boolean stop;
        boolean finishing;
        RecordingAudio.Take take;
        String error;
        Operation(String id,String action) {this.id=id;this.action=action;}
    }

    Recordings(Context app,Handler main,Reply reply,Event event,Runnable changed) {
        this(main,SERIAL,new RecordingLibrary(Vault.recordings(app)),new RecordingAudio(app),RecordingDecoder.create(app),DECODE,
            reply,event,changed);
    }

    Recordings(Handler main,Executor io,RecordingLibrary library,RecordingAudio audio,Decoder decoder,Executor recognition,
            Reply reply,Event event,Runnable changed) {
        this.main=main;this.io=io;this.library=library;this.audio=audio;this.decoder=decoder;
        this.recognition=recognition;this.reply=reply;this.event=event;this.changed=changed;
    }

    boolean open() {return view!=null;}

    void foreground(boolean visible) {
        foreground=visible;
        main.removeCallbacks(maintenance);
        if (visible) maintain(); else close();
    }

    void close() {
        view=locale=null;
        Operation job=active;
        if (job==null) return;
        active=null;
        job.stop=true;
        // A Stop and save accepted before closing is already committed by the user.
        // Otherwise no worker has permission to publish this take.
        io.execute(()->{if (job.take!=null) job.take.clear();});
        reply.post(job.id,null,"cancelled");
    }

    private void maintain() {
        if (!foreground) return;
        io.execute(()->{
            try {
                RecordingLibrary.Page page=library.refresh(System.currentTimeMillis(),false);
                main.post(()->{
                    schedule(page.next);
                    if (foreground && open() && page.removed && active==null) changed.run();
                });
            } catch (Exception e) {main.post(()->schedule(System.currentTimeMillis()+60000));}
        });
    }

    private void schedule(long next) {
        main.removeCallbacks(maintenance);
        if (foreground && next!=Long.MAX_VALUE)
            main.postDelayed(maintenance,Math.max(1000,Math.min(86400000,next-System.currentTimeMillis())));
    }

    private static long number(Object value) {
        if (!(value instanceof Integer || value instanceof Long)) throw new IllegalArgumentException();
        return ((Number)value).longValue();
    }

    void submit(String id,JSONObject request,Predicate<String> permission) {
        String action=request.optString("action"),token=request.optString("view");
        if ("close".equals(action)) {
            if (token.equals(view)) close();
            reply.post(id,true,null);
            return;
        }
        if (!foreground || !token.matches("[a-f0-9]{24}") || !Boolean.FALSE.equals(request.opt("temporary")) ||
                !Boolean.FALSE.equals(request.opt("private")) || !Boolean.FALSE.equals(request.opt("localOnly"))) {
            reply.post(id,null,"cancelled");return;
        }
        if ("open".equals(action)) {
            String language=request.optString("locale");
            if (open()) {reply.post(id,null,"busy");return;}
            if (!"zh-CN".equals(language) && !"en-US".equals(language) && !"ja-JP".equals(language)) {
                reply.post(id,null,"invalid");return;
            }
            view=token;locale=language;
        } else if (!token.equals(view)) {reply.post(id,null,"cancelled");return;}
        if ("end".equals(action)) {
            Operation job=active;
            if (job==null || job.finishing || !job.id.equals(request.optString("target")) ||
                    !(request.opt("cancel") instanceof Boolean) ||
                    !("record".equals(job.action)||"play".equals(job.action)||"retry".equals(job.action))) {
                reply.post(id,null,"cancelled");return;
            }
            job.finishing=true;
            job.stop=true;
            if ("record".equals(job.action)) {
                boolean discard=Boolean.TRUE.equals(request.opt("cancel"));
                io.execute(()->finishRecording(job,discard));
            }
            reply.post(id,true,null);
            return;
        }
        if (active!=null) {reply.post(id,null,"busy");return;}
        if ("record".equals(action) && !permission.test(id)) return;
        Operation job=active=new Operation(id,action);
        String language=locale;
        if ("record".equals(action)) io.execute(()->capture(job));
        else io.execute(()->run(job,request,language));
    }

    private void capture(Operation job) {
        if (job.stop) return;
        if (!Microphone.claim(job)) job.error="busy";
        else try {
            job.take=new RecordingAudio.Take();
            audio.record(job.take,()->job.stop,count->main.post(()->{
                if (active==job && !job.stop) event.post(job.id,"samples",count);
            }));
            if (!job.take.signal()) job.error="dictation_silent";
        } catch (Exception e) {
            if (job.take!=null && job.take.signal()) job.take.partial=true;
            else job.error=e instanceof SecurityException?"permission":"dictation_audio";
        } finally {Microphone.release(job);}
        if (job.error!=null && job.take!=null) job.take.clear();
        main.post(()->{
            if (active!=job || job.finishing) return;
            if (job.error!=null) complete(job,null,job.error);
            else event.post(job.id,job.take.partial?"interrupted":"limit",job.take.count);
        });
    }

    private void finishRecording(Operation job,boolean discard) {
        if (discard || job.error!=null || job.take==null) {
            if (job.take!=null) job.take.clear();
            done(job,null,discard?"cancelled":job.error==null?"dictation_audio":job.error);
            return;
        }
        try {
            library.save(job.take.pcm,job.take.count,job.take.partial,System.currentTimeMillis());
            job.take.clear();
            main.post(this::maintain);
            done(job,true,null);
        } catch (Exception e) {
            // Keep a failed save in memory so the user can retry or discard.
            main.post(()->{
                if (active!=job) return;
                job.finishing=false;
                event.post(job.id,"saveFailed",job.take.count);
            });
        }
    }

    private void run(Operation job,JSONObject request,String language) {
        if (job.stop) {done(job,null,"cancelled");return;}
        try {
            switch (job.action) {
                case "delete":
                    if (!Boolean.TRUE.equals(request.opt("confirm"))) throw new IllegalArgumentException();
                    library.delete(new RecordingLibrary.Clip(request.optString("clip")));
                    break;
                case "period":
                    library.configure(number(request.opt("minutes")),number(request.opt("previous")),
                            Boolean.TRUE.equals(request.opt("confirm")));
                    main.post(this::maintain);
                    break;
                case "play":
                case "retry":
                    read(job,new RecordingLibrary.Clip(request.optString("clip")),language);
                    return;
                case "list":
                case "open":
                    long offset="list".equals(job.action)?number(request.opt("offset")):0;
                    if (offset<0 || offset>Integer.MAX_VALUE) throw new IllegalArgumentException();
                    done(job,page((int)offset,language),null);
                    return;
                default: throw new IllegalArgumentException();
            }
            done(job,true,null);
        } catch (IllegalArgumentException e) {done(job,null,"invalid");}
        catch (Exception e) {done(job,null,"recording_io");}
    }

    private boolean canDecode(String language) {
        try {return decoder!=null && decoder.available(language);}
        catch (RuntimeException e) {return false;}
    }

    private JSONObject page(int offset,String language) throws Exception {
        RecordingLibrary.Page page=library.refresh(System.currentTimeMillis(),true);
        main.post(()->schedule(page.next));
        int size=page.clips.size();
        if (offset>=size) offset=0;
        JSONArray rows=new JSONArray();
        for (int i=offset;i<size && rows.length()<40;i++) {
            RecordingLibrary.Clip clip=page.clips.get(i);
            rows.put(new JSONObject().put("clip",clip.key).put("saved",clip.saved)
                    .put("samples",clip.samples).put("partial",clip.partial));
        }
        return new JSONObject().put("minutes",page.minutes).put("rows",rows)
                .put("offset",offset).put("more",offset+rows.length()<size)
                .put("retry",canDecode(language));
    }

    private void read(Operation job,RecordingLibrary.Clip clip,String language) throws Exception {
        boolean retry="retry".equals(job.action);
        if (retry && !canDecode(language)) {
            done(job,null,"recording_unsupported");return;
        }
        if (job.stop) {done(job,null,"cancelled");return;}
        long expires=clip.expires(library.period());
        BooleanSupplier stop=()->job.stop || System.currentTimeMillis()>=expires;
        short[] pcm=library.read(clip,System.currentTimeMillis());
        boolean handedOff=false;
        try {
            if (stop.getAsBoolean()) {done(job,null,"cancelled");return;}
            if (retry) {
                recognition.execute(()->decode(job,pcm,language,stop));
                handedOff=true;
            } else {
                audio.play(pcm,stop);
                done(job,true,stop.getAsBoolean()?"cancelled":null);
            }
        } catch (RejectedExecutionException e) {done(job,null,"busy");}
        catch (Exception e) {done(job,null,retry?"dictation_unmatched":"recording_play");}
        finally {if (!handedOff) Arrays.fill(pcm,(short)0);}
    }

    private void decode(Operation job,short[] pcm,String language,BooleanSupplier stop) {
        try {
            if (stop.getAsBoolean()) {done(job,null,"cancelled");return;}
            String text=decoder.transcribe(pcm,RecordingLibrary.RATE,language,stop);
            main.post(()->{
                if (stop.getAsBoolean()) complete(job,null,"cancelled");
                else if (text==null || text.trim().isEmpty() || text.length()>16384)
                    complete(job,null,"dictation_unmatched");
                else complete(job,text,null);
            });
        } catch (Exception e) {done(job,null,stop.getAsBoolean()?"cancelled":"dictation_unmatched");}
        finally {Arrays.fill(pcm,(short)0);}
    }

    private void done(Operation job,Object value,String error) {
        main.post(()->complete(job,value,error));
    }

    private void complete(Operation job,Object value,String error) {
        if (active!=job) return;
        active=null;
        if (job.stop && !"record".equals(job.action)) reply.post(job.id,null,"cancelled");
        else reply.post(job.id,value,error);
    }
}
