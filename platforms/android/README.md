# Android client

The app supports Android 8.0 and above with an up-to-date WebView. The native coordinator is built for arm64-v8a, armeabi-v7a and x86_64. The manifest targets API 36. Each APK build verifies the package signature and 16 KiB native library alignment.

## Build a 1.2.0 test APK

Install JDK 17, Python 3.12+, Android SDK Platform 36, Build Tools 36.0.0 and NDK r29. Set ANDROID_HOME to the SDK root and ANDROID_NDK_HOME to the NDK root. The resource packer uses the macOS sips tool or ImageMagick. The build also accepts explicit ANDROID_JAR and ANDROID_BUILD_TOOLS paths.

~~~sh
python3 platforms/android/build.py
~~~

The script invokes the NDK compiler, AAPT2, javac, D8, zipalign and apksigner. It does not download Gradle dependencies or install an emulator. Test builds use a generated development key in the private build directory. The key and password must remain outside source control. Keep this key locally for subsequent updates to the same test installation.

For an owner-signed distribution APK, supply an existing PKCS#12 store and alias. Use a protected prompt or the VEY_ANDROID_STORE_PASSWORD environment variable. Do not put the password on the command line.

~~~sh
python3 platforms/android/build.py --keystore /path/to/release.p12 --alias vey
~~~

## Platform behavior

- [Android Keystore](https://developer.android.com/privacy-and-security/keystore) holds a non-exportable AES key. The device stores authenticated GCM records with distinct nonces, record-specific associated data and atomic replacement under no-backup storage. Key access errors are surfaced without wiping the records.
- A fixed HTTPS document origin maps only to packaged files. A [WebMessagePort](https://developer.android.com/reference/android/webkit/WebMessagePort) is transferred to the exact trusted origin. File access, mixed content, redirects to arbitrary web pages and WebView network loading are disabled.
- The native network layer uses validated TLS for both the outer HTTPS proxy and each service. It bounds response headers, rejects ambiguous framing, streams response bytes into the native parser and closes the affected socket on cancellation. No global proxy or trust settings are modified.
- Dictation requests microphone permission at the first use. It uses Android's on-device speech recognizer where supported. Voice availability depends on installed system recognition and voice packs. The client reports unavailability instead of silently delegating voice input to a remote service.
- Share targets and text selection insert a draft without automatically sending it. The Storage Access Framework imports a selected UTF-8 text file up to 256 KiB and writes Markdown to a user-chosen destination.
- Launcher icon selection is hidden until Android 13+, a resolvable launcher and all three declared aliases support [atomic component updates](https://developer.android.com/reference/android/content/pm/PackageManager#setComponentEnabledSettings(java.util.List)). Vey requires an enabled, exported default home handler, three distinct nonzero icon resources, matching alias targets and exactly one consistent launcher entry. It applies all three states in one package-manager transaction. After a denial or inconsistent refresh it attempts to recover the prior selection and hides the control for this activity. Returning to Script clears component overrides so future launches follow the manifest defaults. Resume refreshes the reported selection.
- A fresh installation on an earlier Android version starts with Script and never exposes the switch. The app does not rewrite an externally imposed component state on unsupported systems. Stable alias names allow an existing selection to survive an upgrade when the package manager preserves overrides. A reset or reinstall uses the manifest default. OEM launchers may cache or substitute icons, and the app cannot guarantee that every launcher renders an alternate icon immediately.

A separate local-only image picker requests one JPEG or PNG. It needs no broad media permission. The decoder bounds the original, applies EXIF orientation and produces a metadata-free JPEG plus a small preview. See [image limits](../shared/README.md#image-input).

## Device transfer

The dedicated picker requests a local-only content URI for a .veytransfer document through the Storage Access Framework. Vey requests FLAG_SECURE for transfer views. Only encrypted ASCII is sent to the provider. Some providers may rename a file or synchronize it independently. Use a local destination that you trust. The ordinary text path checks a selected document's display name when available and also screens for a transfer envelope. Refer to the [shared transfer guide](../shared/README.md#encrypted-device-transfer) for limits, key handling and import behavior.

## Checks

Run the JDK decision tests and inspect the delivered launcher declarations from the actual binary Android manifest, resource table and adaptive icon resources. The assertion about alias identity compares against the supplied earlier APK. It is independent of launcher cache behavior.

~~~sh
python3 platforms/android/tests/launcher.py
python3 platforms/shared/tests/verify_icons.py --apk .build/android/Vey-development.apk --previous-apk /path/to/prior.apk --windows .build/windows/dist
~~~


Run the [shared integration tests](../shared/README.md) and install on a designated development device. Exercise a cold start, process recreation, localized settings, model create/edit/delete, a denied connector, temporary chat and the offline catalog. Check that collecting crash reports does not include prompts, access tokens or private keys.

The [transport fixture](tests/TransportTest.java) runs only in a separate test process on loopback. It exercises a real TLS origin, a nested TLS CONNECT proxy, rejected authentication, request-header isolation, chunked response framing and MCP session metadata. Generate a disposable PKCS#12 certificate for 127.0.0.1 in a temporary test directory. Never import it into a device-wide trust store. The runner removes both of its own temporary device files. It is not packaged into the app.

~~~sh
python3 platforms/android/tests/loopback.py
~~~

### Instrument an installed development APK

The separate [test-only APK](tests/instrumented/AndroidManifest.xml) runs against the actual installed binary. It uses the same locally generated development signing identity as the target. Run only on a dedicated, empty test profile with the device already unlocked. It does not install an emulator, reset user data or alter device trust settings.

~~~sh
adb -d install .build/android/Vey-development.apk
python3 platforms/android/tests/device.py --build .build/android \
  --apk .build/android/Vey-development.apk --output .build/android/evidence
~~~

The runner checks the installed package digest and refuses to replace any existing instrumentation package. It creates a short-lived loopback certificate inside a temporary directory. Trust is scoped to the instrumented application process. The local fixture implements a small Chat Completions exchange. The test operates the actual service editor, input, branch button and diagnostic panel. Each language requires a streamed calculator call, a validated result of 42, a partial UI update before the final event and a formatted answer. A cancellation check verifies that incomplete text stays out of the next request. A second scenario adds a local proxy, checks that an outer HTTP 407 blocks the default route, explicitly enables a direct retry, counts the single retry and removes the fixture records.

Screenshots are copied directly from the application's WebView region using PixelCopy. They show a real device with a local fixture, without external model inference or account data. The generated development certificate and test application must never ship in the Store package. Keep the development identity private. A deployment build signed with a different key typically cannot update this test installation in place.

For the image scenarios, use a separate staged application. The QA provider is non-exported and is compiled into staging only. A test activity monitor consumes the image picker intent and returns a two-color image made in the test process. The normal APK contains no fixture provider or test image. The same staging-only provider creates a disposable encrypted document for the export and import checks. The test driver runs inside the staging renderer. It makes the synthetic key field non-rendering before it reads the value, never logs or copies the key, and checks that the field is empty on dismissal. The production user-facing reveal action remains explicitly controlled by the user.

~~~sh
python3 platforms/android/build.py --staging --abis arm64-v8a
adb -d install .build/android/Vey-staging.apk
python3 platforms/android/tests/device.py --staging --build .build/android --apk .build/android/Vey-staging.apk --output .build/android/staging-evidence
~~~

Use the device's matching ABI. Keep the development signing directory intact. Remove only your separate staging package after testing. The private registry scenario verifies primary and mirror isolation over loopback with two synthetic tokens. The staging run also records a fact in an assistant message, inserts an unrelated section of over 106,000 characters, checks the wire payload with recovery off and on, checks the diagnostic counter and restores the default setting. All three appearances are checked for absence of alternate-icon controls on releases before API 33. Do not accept an OS update or change device settings as part of these checks.

See the [platform verification record and dependency notices](../shared/VERIFICATION.md).
