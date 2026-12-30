// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.util.AtomicFile;
import java.io.IOException;
import java.nio.file.*;
import java.util.Arrays;
import javax.crypto.AEADBadTagException;

/** One-use and expiry boundaries, with the unmodified Vault and an ephemeral key. */
public final class PublicationChecks {
    private static int checks;
    private static final long NOW=1700000000000L;
    private static final short[] SAMPLES={Short.MIN_VALUE,-1,0,1,Short.MAX_VALUE};
    private static void check(boolean ok) {if (!ok) throw new AssertionError("check "+checks);checks++;}
    private static void rejected(RecordingLibrary library,RecordingLibrary.Publication publication,
            RecordingLibrary.Clip clip,long now) throws Exception {
        try {library.consume(clip,now,publication);throw new AssertionError("accepted");}
        catch (IOException expected) {checks++;}
    }

    public static void main(String[] args) throws Exception {
        HostProvider.install();
        Path directory=Paths.get(System.getProperty("java.io.tmpdir"),"dictation");
        Vault vault=Vault.recordings(new Context());
        RecordingLibrary library=new RecordingLibrary(vault);
        short[] input=SAMPLES.clone();
        int length=input.length;
        RecordingLibrary.Publication first=library.publish(input,length,false,NOW,true);
        Arrays.fill(input,(short)0);
        short[] actual=library.consume(first.clip,NOW,first);
        check(Arrays.equals(actual,SAMPLES));
        Arrays.fill(actual,(short)0);
        rejected(library,first,first.clip,NOW);
        first.close();
        check(AtomicFile.archive==1);

        RecordingLibrary.Publication wrong=library.publish(SAMPLES,length,false,NOW,true);
        rejected(library,wrong,new RecordingLibrary.Clip(wrong.clip.key),NOW);
        rejected(library,wrong,wrong.clip,NOW);
        RecordingLibrary.Publication skipped=library.publish(SAMPLES,length,false,NOW,true);
        skipped.close();
        rejected(library,skipped,skipped.clip,NOW);
        RecordingLibrary.Publication interrupted=library.publish(SAMPLES,length,true,NOW,true);
        rejected(library,interrupted,interrupted.clip,NOW);
        RecordingLibrary.Publication detached=library.publish(SAMPLES,length,false,NOW,false);
        rejected(library,detached,detached.clip,NOW);
        check(AtomicFile.archive==1);

        RecordingLibrary.Publication expired=library.publish(SAMPLES,length,false,NOW,true);
        library.configure(1,0,true);
        rejected(library,expired,expired.clip,NOW+60000);
        check(!Files.exists(directory.resolve(expired.clip.key))&&AtomicFile.archive==1);
        rejected(library,expired,expired.clip,NOW);
        RecordingLibrary.Publication live=library.publish(SAMPLES,length,false,NOW,true);
        actual=library.consume(live.clip,NOW+59999,live);
        check(Arrays.equals(actual,SAMPLES));
        Arrays.fill(actual,(short)0);

        // An identical envelope at another path is insufficient. A normal
        // read must still authenticate the entire name as associated data.
        RecordingLibrary.Publication moved=library.publish(SAMPLES,length,false,NOW,true);
        Path other=directory.getParent().resolve("other");
        System.setProperty("java.io.tmpdir",other.toString());
        Files.createDirectories(other.resolve("dictation"));
        Files.copy(directory.resolve(moved.clip.key),other.resolve("dictation").resolve(moved.clip.key));
        RecordingLibrary foreign=new RecordingLibrary(Vault.recordings(new Context()));
        rejected(foreign,moved,moved.clip,NOW);
        rejected(library,moved,moved.clip,NOW);
        Files.copy(directory.resolve(first.clip.key),directory.resolve(wrong.clip.key),StandardCopyOption.REPLACE_EXISTING);
        try {library.read(wrong.clip,NOW);throw new AssertionError("accepted another name");}
        catch (AEADBadTagException expected) {checks++;}
        actual=library.read(first.clip,NOW);
        check(Arrays.equals(actual,SAMPLES));
        Arrays.fill(actual,(short)0);
        check(library.refresh(NOW+60000,true).clips.isEmpty());
        System.out.println("Unmodified publication boundaries passed "+checks+" assertions.");
    }
}
