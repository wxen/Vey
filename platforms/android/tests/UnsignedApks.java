// SPDX-License-Identifier: MIT
// Generate test APKs directly through bundletool's API. The command line
// build-apks parser can look for an installed debug keystore, so skip it.
import com.android.tools.build.bundletool.androidtools.Aapt2Command;
import com.android.tools.build.bundletool.commands.BuildApksCommand;
import java.io.OutputStream;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.HexFormat;
import java.util.jar.JarFile;

public final class UnsignedApks {
    // Verify signed payload entries against a known upload certificate using
    // the certificate embedded in the AAB. No private key is required.
    private static void verifyUploader(Path path, String expected) throws Exception {
        try (JarFile jar = new JarFile(path.toFile(), true)) {
            var entries = jar.entries();
            int verified = 0;
            while (entries.hasMoreElements()) {
                var entry = entries.nextElement();
                if (entry.isDirectory() || entry.getName().startsWith("META-INF/")) continue;
                try (var in = jar.getInputStream(entry)) {
                    in.transferTo(OutputStream.nullOutputStream());
                }
                var signers = entry.getCodeSigners();
                if (signers == null || signers.length != 1) throw new SecurityException("Unsigned or multisigned entry");
                var leaf = (X509Certificate) signers[0].getSignerCertPath().getCertificates().get(0);
                leaf.checkValidity();
                byte[] sha = MessageDigest.getInstance("SHA-256").digest(leaf.getEncoded());
                if (!HexFormat.of().formatHex(sha).equalsIgnoreCase(expected))
                    throw new SecurityException("Unexpected upload certificate");
                ++verified;
            }
            if (verified == 0) throw new SecurityException("No signed entries");
        }
    }

    public static void main(String[] argv) throws Exception {
        if (argv.length < 3 || argv.length > 4) throw new IllegalArgumentException("Expected AAB, AAPT2, output directory and optional certificate fingerprint");
        Path bundle = Path.of(argv[0]);
        if (argv.length == 4) verifyUploader(bundle, argv[3]);
        Aapt2Command linker = Aapt2Command.createFromExecutablePath(Path.of(argv[1]));
        for (BuildApksCommand.ApkBuildMode mode : new BuildApksCommand.ApkBuildMode[]{
                BuildApksCommand.ApkBuildMode.DEFAULT, BuildApksCommand.ApkBuildMode.UNIVERSAL}) {
            Path output = Path.of(argv[2], mode.name() + ".apks");
            BuildApksCommand command = BuildApksCommand.builder()
                .setBundlePath(bundle).setOutputFile(output).setOverwriteOutput(false)
                .setAapt2Command(linker).setApkBuildMode(mode).build();
            if (command.getSigningConfiguration().isPresent()
                    || command.getSigningConfigurationProvider().isPresent()
                    || command.getSourceStamp().isPresent()) {
                throw new IllegalStateException("Only unsigned, unstamped APK sets are supported");
            }
            command.execute();
        }
    }
}
