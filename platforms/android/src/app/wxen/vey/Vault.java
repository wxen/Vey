// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Instance-local Android Keystore key and authenticated, atomically replaced records. */
final class Vault {
    private final String alias;
    private final File directory;
    private SecretKey key;

    Vault(Context context) {
        this(new File(context.getNoBackupFilesDir(),"records"),"Vey.DeviceRecords.v1");
    }

    private Vault(File directory,String alias) {
        this.directory=directory;
        this.alias=alias;
    }

    // Never expose this vault to Bridge or device transfer. Each take is an
    // immutable record. Enumeration only touches names, never audio data.
    static Vault recordings(Context context) {
        return new Vault(new File(context.getNoBackupFilesDir(),"dictation"),"Vey.Dictation.v1");
    }

    Vault staging() {return new Vault(new File(directory,"pending"),alias);}

    synchronized void publish(String name) throws IOException {
        File source=staging().record(name).getBaseFile(),target=record(name).getBaseFile();
        if (target.exists()) throw new IOException();
        Files.move(source.toPath(),target.toPath(),StandardCopyOption.ATOMIC_MOVE);
    }

    synchronized void clearPending() throws IOException {
        File folder=staging().directory;
        if (!folder.exists()) return;
        File[] files=folder.listFiles();
        if (files==null) throw new IOException();
        for (File file:files) if (!file.isFile() || !file.delete()) throw new IOException();
    }

    synchronized String[] names() throws IOException {
        if (!directory.exists()) return new String[0];
        String[] found=directory.list();
        if (found==null) throw new IOException();
        return found;
    }

    synchronized void removeChecked(String name) throws IOException {
        AtomicFile file=record(name);
        file.delete();
        File base=file.getBaseFile();
        if (base.exists() || new File(base+".bak").exists())
            throw new IOException();
    }

    private SecretKey key(boolean create) throws Exception {
        if (key != null) return key;
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        key = (SecretKey) store.getKey(alias, null);
        if (key == null && create) {
            KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
            generator.init(new KeyGenParameterSpec.Builder(alias,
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

    // Only a successful authenticated read can supply these bytes. Never
    // attach them to metadata or reuse them for a subsequent request.
    static final class Receipt {
        private String name,alias;
        private File source;
        private byte[] ciphertext;
        void clear() {
            if (ciphertext!=null) Arrays.fill(ciphertext,(byte)0);
            ciphertext=null;
        }
    }

    private byte[] envelope(String name) throws IOException {
        AtomicFile file = record(name);
        if (!file.getBaseFile().exists() && !new File(file.getBaseFile().getPath()+".bak").exists())
            return new byte[0];
        if (file.getBaseFile().length() > 12 * 1024 * 1024) throw new IllegalStateException();
        byte[] bytes = file.readFully();
        if (bytes.length < 29 || bytes[0] != 1) throw new IllegalStateException();
        return bytes;
    }

    synchronized void confirm(String name,Receipt receipt) throws IOException {
        if (!name.equals(receipt.name) || !alias.equals(receipt.alias) ||
                !new File(directory,"pending").equals(receipt.source) ||
                receipt.ciphertext==null) throw new IOException();
        byte[] bytes=envelope(name);
        try {
            if (!Arrays.equals(receipt.ciphertext,bytes)) throw new IOException();
        } finally {Arrays.fill(bytes,(byte)0);}
    }

    synchronized byte[] read(String name) throws Exception {return read(name,null);}

    synchronized byte[] read(String name,Receipt receipt) throws Exception {
        byte[] bytes = envelope(name);
        if (bytes.length==0) return bytes;
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, key(false), new GCMParameterSpec(128, bytes, 1, 12));
        cipher.updateAAD(name.getBytes(StandardCharsets.US_ASCII));
        byte[] plaintext = cipher.doFinal(bytes, 13, bytes.length - 13);
        if (receipt!=null) {
            receipt.name=name;
            receipt.alias=alias;
            receipt.source=directory;
            receipt.ciphertext=bytes;
        }
        return plaintext;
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
