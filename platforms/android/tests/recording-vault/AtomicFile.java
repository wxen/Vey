// SPDX-License-Identifier: MIT
package android.util;

import java.io.*;
import java.nio.file.*;

/** Only the operations used by Vault. The actual pending-to-final move is production code. */
public final class AtomicFile {
    public interface Hook {void run(File file) throws IOException;}
    public static Hook afterWrite,beforeRead,afterRead;
    public static int staged,archive;
    private final File file;
    public AtomicFile(File file) {this.file=file;}
    public File getBaseFile() {return file;}
    private File writing() {return new File(file+".new");}
    public FileOutputStream startWrite() throws IOException {
        Files.createDirectories(file.getParentFile().toPath());
        return new FileOutputStream(writing());
    }
    public void finishWrite(FileOutputStream stream) throws IOException {
        stream.close();
        Files.move(writing().toPath(),file.toPath(),StandardCopyOption.ATOMIC_MOVE);
        if (afterWrite!=null) afterWrite.run(file);
    }
    public void failWrite(FileOutputStream stream) throws IOException {
        stream.close();
        Files.deleteIfExists(writing().toPath());
    }
    public byte[] readFully() throws IOException {
        if (file.getName().startsWith("take_")) {
            if ("pending".equals(file.getParentFile().getName())) staged++;
            else archive++;
        }
        if (beforeRead!=null) beforeRead.run(file);
        byte[] bytes=Files.readAllBytes(file.toPath());
        if (afterRead!=null) afterRead.run(file);
        return bytes;
    }
    public void delete() {file.delete();}
}
