// SPDX-License-Identifier: MIT
package app.wxen.vey;

import java.io.*;
import java.security.*;
import java.security.cert.Certificate;
import java.util.*;
import javax.crypto.*;

/** Test process only. Supply one ephemeral key and observe ordinary JCE calls. */
public final class HostProvider extends Provider {
    private static final long serialVersionUID=1L;
    private static SecretKey key;
    static int encryptions,decryptions;
    static byte[] lastPlaintext,lastEncoded;

    static void install() throws Exception {
        KeyGenerator generator=KeyGenerator.getInstance("AES","SunJCE");
        generator.init(256);
        key=generator.generateKey();
        if (Security.insertProviderAt(new HostProvider(),1)!=1) throw new AssertionError();
    }

    private HostProvider() {
        super("SyntheticVault",1.0,"Ephemeral recording test");
        put("KeyStore.AndroidKeyStore",Keys.class.getName());
    }

    public static final class Keys extends KeyStoreSpi {
        public Key engineGetKey(String alias,char[] password) {return key;}
        public void engineLoad(InputStream stream,char[] password) {if (stream!=null) throw new AssertionError();}
        public Certificate[] engineGetCertificateChain(String alias) {throw new AssertionError();}
        public Certificate engineGetCertificate(String alias) {throw new AssertionError();}
        public Date engineGetCreationDate(String alias) {throw new AssertionError();}
        public void engineSetKeyEntry(String a,Key k,char[] p,Certificate[] chain) {throw new AssertionError();}
        public void engineSetKeyEntry(String a,byte[] k,Certificate[] chain) {throw new AssertionError();}
        public void engineSetCertificateEntry(String a,Certificate c) {throw new AssertionError();}
        public void engineDeleteEntry(String a) {throw new AssertionError();}
        public Enumeration<String> engineAliases() {throw new AssertionError();}
        public boolean engineContainsAlias(String a) {throw new AssertionError();}
        public int engineSize() {throw new AssertionError();}
        public boolean engineIsKeyEntry(String a) {throw new AssertionError();}
        public boolean engineIsCertificateEntry(String a) {throw new AssertionError();}
        public String engineGetCertificateAlias(Certificate c) {throw new AssertionError();}
        public void engineStore(OutputStream out,char[] p) {throw new AssertionError();}
    }

    static byte[] encrypt(String name,byte[] bytes) {
        if (name.startsWith("take_")) {encryptions++;lastEncoded=bytes;}
        return bytes;
    }
    static byte[] decrypt(String name,byte[] bytes) {
        if (name.startsWith("take_")) decryptions++;
        return bytes;
    }
    static byte[] opened(String name,byte[] bytes) {
        if (name.startsWith("take_")) lastPlaintext=bytes;
        return bytes;
    }
}
