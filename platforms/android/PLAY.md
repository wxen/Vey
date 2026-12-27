# Vey Android App Bundle

The production bundle uses the same native build, Java sources, UI, artwork and notices as the production APK path. The companion script does not invoke APK signing, create a key, read a keystore or contact a device. Use a clean checkout and a new output path. Keep all upload credentials and signed deliverables outside the checkout.

## Prerequisites

Use Python 3.12 or newer, JDK 17 on `PATH`, Android platform 36, Build Tools 36, NDK r29, and either `sips` or ImageMagick. Set `ANDROID_NDK_HOME`, `ANDROID_BUILD_TOOLS` and `ANDROID_JAR` to those inputs. Unset `VEY_SDK_ROOT` so the release uses the vendored revisions. The [official bundletool 1.18.3 release](https://github.com/google/bundletool/releases/tag/1.18.3) supplies `bundletool-all-1.18.3.jar`. Its pinned SHA-256 is `a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29`. Set `BUNDLETOOL_JAR` to that file.

## Build and inspect

Run from the repository root. Set `OUT` to a new private release directory and `REFERENCE_APK` to a separately verified, non-staging production APK built from the same checkout, platform and tools. The reference may use a development signature for comparison. No signing material is copied from that APK.

```sh
set -eu
umask 077
mkdir -p "$OUT"
UNSIGNED_AAB="$OUT/Vey-unsigned.aab"
python3 -B platforms/android/build_bundle.py \
  --bundletool "$BUNDLETOOL_JAR" --build "$OUT/work" --output "$UNSIGNED_AAB"
python3 -B platforms/android/tests/verify_bundle.py \
  --bundletool "$BUNDLETOOL_JAR" --bundle "$UNSIGNED_AAB" \
  --reference-apk "$REFERENCE_APK" --report "$OUT/unsigned-report.json"
```

The builder follows Android's [command-line bundle format](https://developer.android.com/build/building-cmdline#bundletool). AAPT2 links protobuf resources with source paths excluded. The bundle requests [16 KiB alignment for uncompressed native libraries](https://developer.android.com/guide/practices/page-sizes) in generated APKs. Compression of library entries inside the upload archive is independent of that delivery setting.

The verifier constructs the default and universal APK sets using the [bundletool API](https://github.com/google/bundletool/blob/1.18.3/src/main/java/com/android/tools/build/bundletool/commands/BuildApksCommand.java). It supplies no signing configuration or source stamp. This avoids the command-line APK generator's automatic debug-key lookup. It verifies each delivered native library, every generated APK's ZIP alignment, all three ABIs, resource and launcher identity, code and asset parity, expected permissions and the complete English, Simplified Chinese and Japanese UI lexicon. UI strings live in the shared web assets and travel together.

## Optional native crash symbols

For a new release, enable symbol output at build time. Each ABI is linked once with a [GNU build ID](https://android.googlesource.com/platform/ndk/+/master/docs/BuildSystemMaintainers.md). The same linked library supplies the installed code and the private symbol table. A full NDK contains `llvm-objcopy`. With a smaller toolchain, specify the same trusted tool via `--llvm-objcopy` on both build commands.

Use these commands in place of the reference APK and bundle build steps above. Keep the ordinary verification and signing steps.

```sh
REFERENCE_APK="$OUT/reference.apk"
python3 -B platforms/android/build.py --symbol-reference \
  --build "$OUT/reference-work" --output "$REFERENCE_APK"
python3 -B platforms/android/build_bundle.py --bundletool "$BUNDLETOOL_JAR" \
  --build "$OUT/work" --output "$UNSIGNED_AAB" --native-symbols "$OUT/native-debug-symbols.zip"
```

The private ZIP contains `<abi>/libvey.so` for each architecture. The symbol tables retain function names and omit line information. Each entry is compared to its packaged library by build ID, executable sections and load segments. Removing symbols changes the offset, count and string-table index of the ELF section directory, so the runtime comparison excludes only those three header fields.

Keep the ZIP next to the corresponding build receipt outside public releases. Review it for private identifiers before [uploading symbols for that version](https://support.google.com/googleplay/android-developer/answer/9848633). Never substitute libraries from another version. The offline fixture uses small C++ functions without building an app.

```sh
python3 -B platforms/android/tests/verify_native_symbols.py --llvm-objcopy "$LLVM_OBJCOPY"
```

## Sign only with the authorized upload identity

Confirm the application ID, unused [version code](https://developer.android.com/studio/publish/versioning), [target API](https://developer.android.com/google/play/requirements/target-sdk) and upload certificate for the intended Play app before release. Under [Play App Signing](https://developer.android.com/studio/publish/app-signing), the upload certificate identifies the party submitting the bundle. Google signs the delivered APKs with the app signing key.

Set `UPLOAD_STORE` to the protected upload keystore, `UPLOAD_ALIAS` to its approved alias, and `UPLOAD_CERT_SHA256` to the expected public upload certificate fingerprint obtained independently. [JDK jarsigner](https://docs.oracle.com/en/java/javase/17/docs/specs/man/jarsigner.html) prompts for passwords. Keep passwords out of shell arguments, logs, files in the checkout and build receipts.

```sh
SIGNED_AAB="$OUT/Vey-upload.aab"
test ! -e "$SIGNED_AAB" && test ! -L "$SIGNED_AAB" || exit 1
jarsigner -keystore "$UPLOAD_STORE" -signedjar "$SIGNED_AAB" "$UNSIGNED_AAB" "$UPLOAD_ALIAS"
jarsigner -verify "$SIGNED_AAB"
java -jar "$BUNDLETOOL_JAR" validate --bundle="$SIGNED_AAB"
python3 -B platforms/android/tests/verify_bundle.py \
  --bundletool "$BUNDLETOOL_JAR" --bundle "$SIGNED_AAB" \
  --reference-apk "$REFERENCE_APK" --unsigned-reference "$UNSIGNED_AAB" \
  --upload-cert-sha256 "$UPLOAD_CERT_SHA256" --report "$OUT/signed-report.json"
```

The signed-mode audit requires each original payload entry to be unchanged and covered by one valid signature from the expected certificate. Preserve the original unsigned artifact and both reports. Release only the verified signed AAB. The [Android bundletool documentation](https://developer.android.com/tools/bundletool) describes bundle signing and Play-generated APKs. No command above uploads or publishes an app.
