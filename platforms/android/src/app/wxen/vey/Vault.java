// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Instance-local Android Keystore key and authenticated, atomically replaced records. */
final class Vault {
    private static final String ALIAS = "Vey.DeviceRecords.v1";
    private final File directory;
    private SecretKey key;

    Vault(Context context) {
        directory = new File(context.getNoBackupFilesDir(), "records");
    }

    private SecretKey key(boolean create) throws Exception {
        if (key != null) return key;
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        key = (SecretKey) store.getKey(ALIAS, null);
        if (key == null && create) {
            KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
            generator.init(new KeyGenParameterSpec.Builder(ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256).build());
            key = generator.generateKey();
        }
        if (key == null) throw new IllegalStateException("Key unavailable");
        return key;
    }

    private AtomicFile record(String name) {
        if (!name.matches("[A-Za-z0-9_-]{1,80}")) throw new IllegalArgumentException();
        return new AtomicFile(new File(directory, name));
    }

    synchronized byte[] read(String name) throws Exception {
        AtomicFile file = record(name);
        if (!file.getBaseFile().exists() && !new File(file.getBaseFile().getPath()+".bak").exists())
            return new byte[0];
        if (file.getBaseFile().length() > 12 * 1024 * 1024) throw new IllegalStateException();
        byte[] bytes = file.readFully();
        if (bytes.length < 29 || bytes[0] != 1) throw new IllegalStateException();
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, key(false), new GCMParameterSpec(128, bytes, 1, 12));
        cipher.updateAAD(name.getBytes(StandardCharsets.US_ASCII));
        return cipher.doFinal(bytes, 13, bytes.length - 13);
    }

    synchronized void write(String name, byte[] bytes) throws Exception {
        AtomicFile file = record(name);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, key(true));
        cipher.updateAAD(name.getBytes(StandardCharsets.US_ASCII));
        byte[] iv = cipher.getIV();
        if (iv.length != 12) throw new IllegalStateException();
        byte[] ciphertext;
        try {
            ciphertext = cipher.doFinal(bytes);
        } finally {
            Arrays.fill(bytes, (byte)0);
        }
        FileOutputStream stream = file.startWrite();
        try {
            stream.write(1);
            stream.write(iv);
            stream.write(ciphertext);
            file.finishWrite(stream);
        } catch (Exception e) {
            file.failWrite(stream);
            throw e;
        }
    }

    synchronized void erase(String name) {
        record(name).delete();
    }
}
