// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.app.ActivityManager;
import android.content.Context;
import android.content.res.AssetFileDescriptor;
import android.os.SystemClock;
import java.io.FileInputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.function.BooleanSupplier;

/** Optional APK only. One immutable read-only model mapping, no persistent decoder state. */
final class RecordingDecoder implements Recordings.Decoder {
    private static final String ASSET="voice/ggml-tiny-q5_1.bin";
    private static final int SIZE=32152673;
    private static final String HASH="818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7";
    private static final long HEADROOM=256L*1024*1024;
    private static final long LIMIT_MS=90000;
    private static ByteBuffer verified;
    private static volatile boolean disabled;
    private final Context app;

    private RecordingDecoder(Context app) {this.app=app;}
    static Recordings.Decoder create(Context app) {return new RecordingDecoder(app);}

    private static int language(String tag) {
        return "en-US".equals(tag)?0:"zh-CN".equals(tag)?1:"ja-JP".equals(tag)?2:-1;
    }

    private boolean enoughMemory() {
        ActivityManager manager=app.getSystemService(ActivityManager.class);
        if (manager==null || manager.isLowRamDevice()) return false;
        ActivityManager.MemoryInfo info=new ActivityManager.MemoryInfo();
        manager.getMemoryInfo(info);
        return !info.lowMemory && info.availMem-info.threshold>=HEADROOM;
    }

    // The descriptor belongs to the signed APK. It includes a nonzero offset.
    // Verify the exact bytes JNI will see once, off the UI thread.
    private static synchronized ByteBuffer model(Context app) throws Exception {
        if (verified!=null || disabled) return verified;
        System.loadLibrary("vey_whisper");
        try (AssetFileDescriptor file=app.getAssets().openFd(ASSET);
             FileInputStream input=new FileInputStream(file.getFileDescriptor())) {
            long offset=file.getStartOffset();
            FileChannel channel=input.getChannel();
            if (file.getLength()!=SIZE || offset<0 || offset>channel.size()-SIZE) throw new IOException();
            ByteBuffer bytes=channel.map(FileChannel.MapMode.READ_ONLY,offset,SIZE);
            MessageDigest digest=MessageDigest.getInstance("SHA-256");
            digest.update(bytes.duplicate());
            StringBuilder hash=new StringBuilder();
            for (byte b:digest.digest()) hash.append(Integer.toHexString((b&255)|256).substring(1));
            if (!HASH.contentEquals(hash)) throw new IOException();
            verified=bytes;
        }
        return verified;
    }

    @Override public boolean available(String locale) {
        if (disabled || language(locale)<0) return false;
        try {return enoughMemory() && model(app)!=null;}
        catch (Exception | LinkageError | OutOfMemoryError e) {disabled=true;return false;}
    }

    @Override public String transcribe(short[] pcm,int rate,String locale,BooleanSupplier cancelled) throws Exception {
        if (pcm==null || pcm.length<rate/5 || pcm.length>RecordingLibrary.SAMPLES ||
                rate!=RecordingLibrary.RATE || cancelled.getAsBoolean() || !available(locale)) return null;
        long start=SystemClock.elapsedRealtime();
        BooleanSupplier stop=()->cancelled.getAsBoolean() || SystemClock.elapsedRealtime()-start>=LIMIT_MS;
        byte[] utf8=null;
        try {
            utf8=decode(model(app),pcm,rate,language(locale),stop);
            if (stop.getAsBoolean() || utf8==null || utf8.length==0 || utf8.length>65536) return null;
            String text=StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(utf8)).toString().trim();
            return text.isEmpty() || text.length()>16384 || text.indexOf('\0')>=0?null:text;
        } catch (LinkageError | OutOfMemoryError e) {
            disabled=true;
            return null;
        } finally {if (utf8!=null) Arrays.fill(utf8,(byte)0);}
    }

    private static native byte[] decode(ByteBuffer model,short[] pcm,int rate,int language,BooleanSupplier stop);
}
