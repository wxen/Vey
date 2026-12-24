// SPDX-License-Identifier: MIT
package app.wxen.vey;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Base64;

/** Exercises the Android file stream boundary without an Android device. */
public final class TransferFileTest {
    private static int checks;
    private static void check(boolean value) {
        ++checks;
        if (!value) throw new AssertionError("Transfer stream check failed at " + checks);
    }
    private static String fill(int length) {
        char[] chars = new char[length];
        Arrays.fill(chars, 'A');
        return new String(chars);
    }
    private static void rejectRead(InputStream input, boolean oversized) {
        try {
            TransferFile.read(input);
            check(false);
        } catch (IOException failure) {
            check((failure instanceof TransferFile.TooLarge) == oversized);
        }
    }
    private static ByteArrayInputStream data(String text) {
        return new ByteArrayInputStream(text.getBytes(StandardCharsets.UTF_8));
    }

    public static void main(String[] args) throws IOException {
        String header = "{\"alg\":\"dir\",\"enc\":\"A256GCM\",\"typ\":\"vey-transfer+jwe\"}";
        String prefix = Base64.getUrlEncoder().withoutPadding()
                .encodeToString(header.getBytes(StandardCharsets.US_ASCII)) + "..";
        check(TransferFile.NAME.equals("Vey.veytransfer"));
        check(TransferFile.PREFIX.equals(prefix) && TransferFile.LIMIT == 1_400_000);
        String start = prefix + "ABCdef_01234567-.";
        String tail = "." + fill(22);
        String frame = start + "AQ" + tail;
        String maximum = start + fill(TransferFile.LIMIT - start.length() - tail.length()) + tail;
        for (String value : new String[]{frame, maximum}) {
            check(TransferFile.valid(value));
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            TransferFile.write(output, value);
            check(output.size() == value.length());
            check(TransferFile.read(new ByteArrayInputStream(output.toByteArray())).equals(value));
        }
        for (String invalid : new String[]{"", "ordinary text", " " + frame, frame + "\n",
                frame.substring(1), prefix + "A.AA" + tail, start + tail, start + "A.A" + tail,
                start + "A+" + tail, start + "A=" + tail, start + "\u0000" + tail,
                start + "\u00e9" + tail, frame.substring(0, frame.length()-1), frame + "A"}) {
            check(!TransferFile.valid(invalid));
            rejectRead(data(invalid), false);
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            try {
                TransferFile.write(output, invalid);
                check(false);
            } catch (IOException expected) { check(output.size() == 0); }
        }
        String oversized = maximum.substring(0, maximum.length()-tail.length()) + "A" + tail;
        check(!TransferFile.valid(oversized));
        rejectRead(data(oversized), true);
        rejectRead(null, false);
        rejectRead(new InputStream() {
            @Override public int read() { return -1; }
            @Override public int read(byte[] bytes) { return 0; }
        }, false);
        check(!TransferFile.valid(null));
        for(String name:new String[]{"Vey.veytransfer","Backup.VEYTRANSFER","Q.veytransfer.txt","Vey (2).veytransfer "})
            check(TransferFile.protectedName(name));
        for(String name:new String[]{"Vey.txt","safe.veytransfer.log","veytransfer",null})
            check(!TransferFile.protectedName(name));
        check(TransferFile.containsEnvelope(frame));
        check(TransferFile.containsEnvelope("\ufeff"+"wrapped note\n"+frame));
        check(!TransferFile.containsEnvelope("Vey text"));
        check(!TransferFile.containsEnvelope(null));
        System.out.println(checks + " Android file framing and stream checks passed.");
    }
}
