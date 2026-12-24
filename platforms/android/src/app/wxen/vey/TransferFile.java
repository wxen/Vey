// SPDX-License-Identifier: MIT
package app.wxen.vey;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

/** Bounded ASCII file transport only. Web Crypto owns the transfer key and authentication. */
final class TransferFile {
    static final String NAME = "Vey.veytransfer";
    static final int LIMIT = 1_400_000;
    static final String PREFIX = "eyJhbGciOiJkaXIiLCJlbmMiOiJBMjU2R0NNIiwidHlwIjoidmV5LXRyYW5zZmVyK2p3ZSJ9..";
    static final class TooLarge extends IOException {
        private static final long serialVersionUID = 1L;
    }

    private TransferFile() {}

    static boolean protectedName(String name) {
        if (name == null) return false;
        String value = name.trim().toLowerCase(java.util.Locale.ROOT);
        return value.endsWith(".veytransfer") || value.endsWith(".veytransfer.txt");
    }

    static boolean containsEnvelope(String text) {
        return text != null && text.contains(PREFIX);
    }

    static boolean valid(String text) {
        if (text == null || text.length() > LIMIT || !text.startsWith(PREFIX)) return false;
        int second = PREFIX.length() + 16;
        int third = text.length() - 23;
        if (third <= second + 1 || text.charAt(second) != '.' || text.charAt(third) != '.') return false;
        for (int i = PREFIX.length(); i < text.length(); ++i) {
            char c = text.charAt(i);
            if (i == second || i == third || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
                    || (c >= '0' && c <= '9') || c == '-' || c == '_') continue;
            return false;
        }
        return true;
    }

    static String read(InputStream stream) throws IOException {
        if (stream == null) throw new IOException();
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        byte[] buffer = new byte[16 * 1024];
        for (;;) {
            int count = stream.read(buffer);
            if (count < 0) break;
            if (count == 0) throw new IOException();
            if (bytes.size() + count > LIMIT) throw new TooLarge();
            bytes.write(buffer, 0, count);
        }
        String value = new String(bytes.toByteArray(), StandardCharsets.US_ASCII);
        if (!valid(value)) throw new IOException();
        return value;
    }

    static void write(OutputStream stream, String text) throws IOException {
        if (stream == null || !valid(text)) throw new IOException();
        stream.write(text.getBytes(StandardCharsets.US_ASCII));
    }
}
