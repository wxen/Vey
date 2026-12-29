// SPDX-License-Identifier: MIT
package app.wxen.vey;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Run on one serial worker. No transcript, conversation ID or destination is stored. */
final class RecordingLibrary {
    static final int RATE=16000, SAMPLES=60*RATE;
    static final long MAX_MINUTES=Integer.MAX_VALUE;
    private static final String PERIOD="retention_minutes_v1";
    // The name is authenticated as AAD by Vault. It discloses only save time,
    // length, interruption flag and a random identifier inside no-backup storage.
    private static final Pattern NAME=Pattern.compile(
        "take_([1-9][0-9]{0,15})_([1-9][0-9]{0,5})_([01])_([0-9a-f]{32})");
    private final Vault store;

    RecordingLibrary(Vault store) {this.store=store;}

    static final class Clip {
        final String key;
        final long saved;
        final int samples;
        final boolean partial;
        Clip(String key) {
            Matcher match=NAME.matcher(key);
            if (!match.matches()) throw new IllegalArgumentException();
            this.key=key;
            saved=Long.parseLong(match.group(1));
            samples=Integer.parseInt(match.group(2));
            if (samples>SAMPLES || saved>8640000000000000L) throw new IllegalArgumentException();
            partial="1".equals(match.group(3));
        }

        long expires(int minutes) {
            return minutes==0?Long.MAX_VALUE:saved+minutes*60000L;
        }
    }

    static final class Page {
        final List<Clip> clips=new ArrayList<>();
        final int minutes;
        long next=Long.MAX_VALUE;
        boolean removed;
        Page(int minutes) {this.minutes=minutes;}
    }

    int period() throws Exception {
        byte[] data=store.read(PERIOD);
        if (data.length==0) return 0;
        if (data.length!=4) throw new IOException();
        int minutes=ByteBuffer.wrap(data).getInt();
        if (minutes<0) throw new IOException();
        return minutes;
    }

    void configure(long minutes,long previous,boolean confirmed) throws Exception {
        if (minutes<0 || minutes>MAX_MINUTES || previous!=period() ||
                (minutes>0 && (previous==0 || minutes<previous) && !confirmed))
            throw new IllegalArgumentException();
        if (previous==minutes) return;
        store.write(PERIOD,ByteBuffer.allocate(4).putInt((int)minutes).array());
        if (period()!=minutes) throw new IOException();
    }

    // No hidden size limit on the number of takes. If storage fails, surface
    // the failure and preserve all prior recordings.
    Clip save(short[] pcm,int count,boolean partial,long now) throws Exception {
        if (count<=0 || count>SAMPLES || count>pcm.length) throw new IllegalArgumentException();
        String key="take_"+now+"_"+count+"_"+(partial?"1":"0")+"_"+UUID.randomUUID().toString().replace("-","");
        Clip clip=new Clip(key);
        byte[] encoded=new byte[2*count];
        ByteBuffer.wrap(encoded).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().put(pcm,0,count);
        boolean published=false;
        try {
            Vault pending=store.staging();
            pending.write(key,encoded);
            // Authenticate and compare every sample before exposing the immutable
            // take. The final name (the AAD) is identical on both sides of the move.
            byte[] bytes=pending.read(key);
            try {
                if (bytes.length!=2*count) throw new IOException();
                ByteBuffer check=ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
                for (int i=0;i<count;i++) if (pcm[i]!=check.getShort()) throw new IOException();
            } finally {Arrays.fill(bytes,(byte)0);}
            store.publish(key);
            published=true;
            return clip;
        } finally {
            Arrays.fill(encoded,(byte)0);
            if (!published) store.clearPending();
        }
    }

    short[] read(Clip clip,long now) throws Exception {
        if (clip.expires(period())<=now) {
            store.removeChecked(clip.key);
            throw new IOException();
        }
        byte[] encoded=store.read(clip.key);
        try {
            if (encoded.length!=2*clip.samples) throw new IOException();
            short[] pcm=new short[clip.samples];
            ByteBuffer.wrap(encoded).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(pcm);
            return pcm;
        } finally {Arrays.fill(encoded,(byte)0);}
    }

    void delete(Clip clip) throws Exception {store.removeChecked(clip.key);}

    Page refresh(long now,boolean visible) throws Exception {
        // Recovery cannot expose an incomplete write, even with expiry disabled.
        store.clearPending();
        int minutes=period();
        Page page=new Page(minutes);
        if (!visible && minutes==0) return page;
        boolean failed=false;
        for (String key:store.names()) {
            if (!NAME.matcher(key).matches()) continue;
            Clip clip=new Clip(key);
            long expires=clip.expires(minutes);
            if (expires<=now) {
                try {delete(clip);page.removed=true;} catch (IOException e) {failed=true;}
            } else {
                page.next=Math.min(page.next,expires);
                if (visible) page.clips.add(clip);
            }
        }
        if (failed) throw new IOException();
        if (visible) page.clips.sort((a,b)->a.saved==b.saved?b.key.compareTo(a.key):Long.compare(b.saved,a.saved));
        return page;
    }
}
