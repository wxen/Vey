// SPDX-License-Identifier: MIT
package android.security.keystore;

public final class KeyGenParameterSpec implements java.security.spec.AlgorithmParameterSpec {
    public static final class Builder {
        public Builder(String alias,int purposes) {throw new AssertionError("Unexpected key creation");}
        public Builder setBlockModes(String mode) {return this;}
        public Builder setEncryptionPaddings(String padding) {return this;}
        public Builder setKeySize(int bits) {return this;}
        public KeyGenParameterSpec build() {return new KeyGenParameterSpec();}
    }
}
