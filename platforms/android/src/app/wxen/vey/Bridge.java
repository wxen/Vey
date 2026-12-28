// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import java.nio.charset.StandardCharsets;
import java.util.Set;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.RejectedExecutionException;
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

    private final Vault vault;
    private final Transport transport = new Transport();
    private final Consumer<String> notify;
    private final Set<String> running = ConcurrentHashMap.newKeySet();
    private final Set<String> cancelled = ConcurrentHashMap.newKeySet();
    private final ThreadPoolExecutor workers = new ThreadPoolExecutor(4, 4, 15,
            TimeUnit.SECONDS, new ArrayBlockingQueue<>(32));
    private volatile boolean closed;

    Bridge(Context context, Consumer<String> callback) {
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
            @Override public boolean cancelled() {return closed || cancelled.contains(id) || stopped(handle);}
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
        if (running.contains(id)) cancelled.add(id);
        cancel(utf8(id));
        transport.cancel(id);
    }

    void decide(String id, String challenge, boolean allowed) {
        answer(utf8(id),utf8(challenge),allowed);
    }

    void submit(String id, String command) {
        if (closed || !running.add(id)) return;
        try {
            workers.execute(() -> {
                try {
                    if (closed) return;
                    if (cancelled.contains(id)) {
                        notify.accept("{\"id\":"+JSONObject.quote(id)+",\"ok\":false,\"error\":\"cancelled\"}");
                        return;
                    }
                    byte[] reply = run(utf8(command));
                    if (reply != null) emit(reply);
                    else fail(id);
                } catch (RuntimeException ex) {
                    fail(id);
                } finally {
                    running.remove(id);
                    cancelled.remove(id);
                }
            });
        } catch (RejectedExecutionException ex) {
            running.remove(id);
            fail(id);
        }
    }

    private void fail(String id) {
        if (!closed) notify.accept("{\"id\":"+JSONObject.quote(id)+",\"ok\":false,\"error\":\"internal\"}");
    }

    @Override public synchronized void close() {
        closed = true;
        discardPhoto();
        for (String id : running) stop(id);
        workers.shutdownNow();
        transport.close();
    }
}
