// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.AudioRecordingConfiguration;
import android.media.AudioTrack;
import android.media.MediaRecorder;
import android.os.Build;
import android.os.SystemClock;
import java.io.IOException;
import java.util.Arrays;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.BooleanSupplier;
import java.util.function.IntConsumer;

/** Native-only PCM. AudioRecord owns the mic exclusively for this explicit operation. */
final class RecordingAudio {
    private static final int RATE=RecordingLibrary.RATE, FORMAT=AudioFormat.ENCODING_PCM_16BIT;
    private final Context context;

    RecordingAudio(Context context) {this.context=context;}

    static final class Take {
        final short[] pcm=new short[RecordingLibrary.SAMPLES];
        int count;
        boolean partial;
        boolean signal() {
            for (int i=0;i<count;i++) if (pcm[i]!=0) return true;
            return false;
        }
        void clear() {Arrays.fill(pcm,(short)0);count=0;}
    }

    void record(Take take,BooleanSupplier stopping,IntConsumer progress) throws Exception {
        if (stopping.getAsBoolean()) return;
        int channel=AudioFormat.CHANNEL_IN_MONO;
        int min=AudioRecord.getMinBufferSize(RATE,channel,FORMAT);
        if (min<=0) throw new IOException();
        AudioRecord mic=new AudioRecord(MediaRecorder.AudioSource.MIC,RATE,channel,FORMAT,Math.max(min,RATE));
        try {
            if (mic.getState()!=AudioRecord.STATE_INITIALIZED || mic.getSampleRate()!=RATE ||
                    mic.getChannelCount()!=1 || mic.getAudioFormat()!=FORMAT) throw new IOException();
            if (stopping.getAsBoolean()) return;
            mic.startRecording();
            if (mic.getRecordingState()!=AudioRecord.RECORDSTATE_RECORDING) throw new IOException();
            long start=SystemClock.elapsedRealtime(),last=start,nextCheck=start;
            int tick=0;
            while (!stopping.getAsBoolean() && take.count<take.pcm.length) {
                long now=SystemClock.elapsedRealtime();
                if (now-last>=3000 || now-start>=61000) throw new IOException();
                if (Build.VERSION.SDK_INT>=29 && now>=nextCheck) {
                    if (silenced(mic)) throw new IOException();
                    nextCheck=now+200;
                }
                int got=mic.read(take.pcm,take.count,Math.min(1600,take.pcm.length-take.count),AudioRecord.READ_NON_BLOCKING);
                if (got<0) throw new IOException();
                if (got==0) {SystemClock.sleep(8);continue;}
                last=now;
                take.count+=got;
                if (take.count>=tick) {
                    tick=take.count+RATE/4;
                    progress.accept(take.count);
                }
            }
        } finally {
            try {mic.stop();} catch (RuntimeException ignored) {}
            mic.release();
        }
    }

    private static boolean silenced(AudioRecord mic) {
        AudioRecordingConfiguration config=mic.getActiveRecordingConfiguration();
        return config!=null && config.isClientSilenced();
    }

    void play(short[] pcm,BooleanSupplier stopping) throws IOException {
        if (stopping.getAsBoolean()) return;
        AudioManager manager=context.getSystemService(AudioManager.class);
        AudioAttributes attributes=new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build();
        AtomicBoolean lost=new AtomicBoolean();
        AudioFocusRequest request=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes).setWillPauseWhenDucked(true)
                .setOnAudioFocusChangeListener(change->{if (change<0) lost.set(true);}).build();
        BroadcastReceiver noisy=new BroadcastReceiver() {
            @Override public void onReceive(Context app,Intent intent) {
                if (AudioManager.ACTION_AUDIO_BECOMING_NOISY.equals(intent.getAction())) lost.set(true);
            }
        };
        if (manager==null || manager.requestAudioFocus(request)!=AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
            throw new IOException();
        boolean registered=false;
        try {
            context.registerReceiver(noisy,new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY));
            registered=true;
            AudioFormat format=new AudioFormat.Builder().setSampleRate(RATE)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).setEncoding(FORMAT).build();
            AudioTrack track=new AudioTrack.Builder().setAudioAttributes(attributes).setAudioFormat(format)
                    .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(2*pcm.length).build();
            try {
                if (track.write(pcm,0,pcm.length)!=pcm.length) throw new IOException();
                if (stopping.getAsBoolean() || lost.get()) return;
                track.play();
                long deadline=SystemClock.elapsedRealtime()+5000L+1000L*pcm.length/RATE;
                while (!stopping.getAsBoolean() && !lost.get() && track.getPlaybackHeadPosition()<pcm.length) {
                    if (SystemClock.elapsedRealtime()>deadline) throw new IOException();
                    SystemClock.sleep(16);
                }
            } finally {
                try {track.pause();} catch (RuntimeException ignored) {}
                track.release();
            }
        } finally {
            try {if (registered) context.unregisterReceiver(noisy);}
            finally {manager.abandonAudioFocusRequest(request);}
        }
    }
}
