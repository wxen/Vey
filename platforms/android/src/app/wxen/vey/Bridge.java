// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.os.Handler;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.Semaphore;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.function.Consumer;
import org.json.JSONObject;

final class Bridge implements AutoCloseable {
    static { System.loadLibrary("vey"); }

    private native byte[] run(byte[] command);
    private static native byte[] stagePhoto(byte[] token,byte[] pixels,byte[] preview);
    private static native void discardPhoto();
    synchronized JSONObject stage(String id,byte[][] photo) throws Exception {
        if (closed) throw new IllegalStateException();
        byte[] result=stagePhoto(utf8(id),photo[0],photo[1]);
        if(result==null)throw new IllegalArgumentException();
        return new JSONObject(string(result));
    }
    private static native void cancel(byte[] id);
    private static native void answer(byte[] id, byte[] challenge, boolean allow);
    private static native boolean receive(long handle, byte[] bytes, int count);
    private static native boolean stopped(long handle);

    // Only values cross threads. Fold new tickets into one callback per
    // request so a fast producer cannot keep scanning the main queue.
    // Null is stale, an empty array retries, and one byte requests a
    // background check. Only longer arrays contain encoded events.
    private native byte[] takeDelta(byte[] id,long ticket,boolean stage);
    private native boolean claimDelta(byte[] id,long ticket);
    private final Handler main;
    private final Consumer<String> deliverNow;
    private final Map<String,Wake> wakes=new HashMap<>();

    private final class Wake implements Runnable {
        final byte[] key;
        final String id;
        long ticket; // guarded by wakes until this callback takes ownership
        String checked;
        boolean replaced;
        Wake(String id,byte[] key,long ticket){this.id=id;this.key=key;this.ticket=ticket;}
        boolean live(){return !closed&&Boolean.FALSE.equals(stops.get(id));}
        @Override public void run(){
            final String text;
            final long generation;
            synchronized(wakes){
                if(wakes.get(id)!=this)return;
                wakes.remove(id);
                if(replaced){
                    // The old wake may precede replies already queued for the
                    // previous ticket. Join the tail before claiming this one.
                    replaced=false;
                    if(live()&&main.post(this))wakes.put(id,this);
                    return;
                }
                generation=ticket;
                text=checked;
                checked=null;
            }
            if(!live())return;
            if(text!=null){
                // Check the same immutable span again before inline delivery.
                if(claimDelta(key,generation)&&!closed)deliverNow.accept(text);
                return;
            }
            byte[] data=takeDelta(key,generation,false);
            if(data==null)return;
            if(data.length==0){
                synchronized(wakes){
                    if(!wakes.containsKey(id))arm(this);
                }
            }else if(data.length==1){
                // Leave busy request workers alone. The ordinary sender owns
                // every byte until a successful main-thread claim.
                if(!canCheck())return;
                synchronized(wakes){
                    if(!live()||wakes.containsKey(id)||!screenSlots.tryAcquire())return;
                    wakes.put(id,this);
                }
                try {
                    workers.execute(new Job(null,()->prepare(generation)));
                } catch(RejectedExecutionException ignored){
                    screenSlots.release();
                    finish(generation,null,false);
                }
            }else if(!closed)deliverNow.accept(string(data));
        }
        private void prepare(long generation){
            String text=null;
            boolean retry=false;
            try {
                if(!live())return;
                byte[] data=takeDelta(key,generation,true);
                if(data!=null){
                    retry=data.length==0;
                    if(data.length>1)text=string(data);
                }
            }finally{finish(generation,text,retry);}
        }
        private void finish(long generation,String text,boolean retry){
            synchronized(wakes){
                if(wakes.get(id)!=this)return;
                wakes.remove(id);
                if(!live())return;
                if(ticket!=generation||retry){arm(this);return;}
                if(text!=null&&main.post(this)){
                    checked=text;
                    wakes.put(id,this);
                }
            }
        }
    }
    private boolean canCheck(){
        // A first check may still be waiting for an idle worker when a
        // second timer fires. Never queue behind an ordinary command.
        int active=workers.getActiveCount(),capacity=workers.getMaximumPoolSize();
        if(active>=capacity)return false;
        if(workers.getQueue().isEmpty())return true;
        Object[] waiting=workers.getQueue().toArray();
        if(active+waiting.length>=capacity)return false;
        for(Object task:waiting)
            if(!(task instanceof Job)||((Job)task).id!=null)return false;
        return true;
    }
    private boolean arm(Wake next) {
        if(!next.live())return false;
        next.replaced=false;
        if(!main.postDelayed(next,24))return false;
        wakes.put(next.id,next);
        return true;
    }
    private boolean deferDelta(byte[] key,long ticket){
        String id=string(key);
        synchronized(wakes){
            Wake previous=wakes.get(id);
            if(previous==null)return arm(new Wake(id,key,ticket));
            previous.checked=null;
            previous.ticket=ticket;
            previous.replaced=true;
            return true;
        }
    }
    private void removeWake(String id){
        Wake pending;
        synchronized(wakes){
            pending=wakes.remove(id);
            if(pending!=null)pending.checked=null;
        }
        if(pending!=null)main.removeCallbacks(pending);
    }

    private final Vault vault;
    private final Transport transport = new Transport();
    private final Consumer<String> notify;
    // One entry per admitted or waiting ID. Stop may only replace an
    // existing value. A late stop cannot recreate a finished request.
    private final ConcurrentHashMap<String,Boolean> stops=new ConcurrentHashMap<>();
    // Optional checks share existing workers. Reserve their waiting space
    // separately and preserve the original 4 + 32 ordinary admission limit.
    private static final int WORKERS=4, WAITING=32, CHECKS=2;
    private final Semaphore requestSlots=new Semaphore(WORKERS+WAITING);
    private final Semaphore screenSlots=new Semaphore(CHECKS);
    private final ThreadPoolExecutor workers = new ThreadPoolExecutor(WORKERS, WORKERS, 15,
            TimeUnit.SECONDS, new ArrayBlockingQueue<>(WAITING+CHECKS));
    private volatile boolean closed;

    Bridge(Context context, Consumer<String> callback, Handler main, Consumer<String> deliverNow) {
        this.main=main;
        this.deliverNow=deliverNow;
        vault = new Vault(context);
        notify = callback;
        workers.allowCoreThreadTimeOut(true);
    }

    private static byte[] utf8(String s) {return s.getBytes(StandardCharsets.UTF_8);}
    private static String string(byte[] bytes) {return new String(bytes,StandardCharsets.UTF_8);}
    private boolean restricted(byte[] text) {return ContentCheck.restricted(string(text));}
    private byte[] read(String name) throws Exception {return vault.read(name);}
    private void write(String name, byte[] value) throws Exception {vault.write(name,value);}
    private void erase(String name) {vault.erase(name);}
    private void emit(byte[] reply) {if (!closed) notify.accept(string(reply));}
    private byte[] exchange(byte[] spec, long handle) throws Exception {
        // The native stream pointer is valid only during this synchronous exchange.
        JSONObject message = new JSONObject(string(spec));
        String id = message.getString("id");
        return transport.perform(message,new Transport.Stream() {
            @Override public boolean receive(byte[] bytes, int count) {
                return !closed && Bridge.receive(handle,bytes,count);
            }
            @Override public boolean cancelled() {return closed || Boolean.TRUE.equals(stops.get(id)) || stopped(handle);}
        });
    }

    void withdrawFinish(String id) {
        if (closed) return;
        // Construct only this non-blocking operation on the caller's thread.
        byte[] reply = run(utf8("{\"op\":\"web.withdrawFinish\",\"id\":" + JSONObject.quote(id) + "}"));
        if (reply != null) emit(reply);
        else fail(id);
    }

    void stop(String id) {
        stops.replace(id,true);
        removeWake(id);
        cancel(utf8(id));
        transport.cancel(id);
    }

    void decide(String id, String challenge, boolean allowed) {
        answer(utf8(id),utf8(challenge),allowed);
    }

    // shutdownNow returns jobs that never started. Run their cleanup only,
    // without invoking a request or content checker on the closing thread.
    private final class Job implements Runnable {
        final String id; // null for a background check
        final Runnable action;
        Job(String id,Runnable action){this.id=id;this.action=action;}
        @Override public void run(){
            try {action.run();}
            finally {release();}
        }
        void release(){
            if(id==null){screenSlots.release();return;}
            removeWake(id);
            stops.remove(id);
            requestSlots.release();
        }
    }

    void submit(String id, String command) {
        if (closed || stops.putIfAbsent(id,false)!=null) return;
        if (!requestSlots.tryAcquire()) {
            stops.remove(id);
            fail(id);
            return;
        }
        try {
            workers.execute(new Job(id,() -> {
                try {
                    if (closed) return;
                    if (Boolean.TRUE.equals(stops.get(id))) {
                        notify.accept("{\"id\":"+JSONObject.quote(id)+",\"ok\":false,\"error\":\"cancelled\"}");
                        return;
                    }
                    byte[] reply = run(utf8(command));
                    if (reply != null) emit(reply);
                    else fail(id);
                } catch (RuntimeException ex) {
                    fail(id);
                }
            }));
        } catch (RejectedExecutionException ex) {
            requestSlots.release();
            stops.remove(id);
            fail(id);
        }
    }

    private void fail(String id) {
        if (!closed) notify.accept("{\"id\":"+JSONObject.quote(id)+",\"ok\":false,\"error\":\"internal\"}");
    }

    @Override public synchronized void close() {
        closed = true;
        discardPhoto();
        for (String id : stops.keySet()) stop(id);
        for(Runnable job:workers.shutdownNow())
            if(job instanceof Job)((Job)job).release();
        transport.close();
    }
}
