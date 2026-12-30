# Android client

The app supports Android 8.0 and above with an up-to-date WebView. The native coordinator is built for arm64-v8a, armeabi-v7a and x86_64. The manifest targets API 36. Each APK build verifies the package signature and 16 KiB native library alignment.

## Build a test APK

Install JDK 17, Python 3.12+, Android SDK Platform 36, Build Tools 36.0.0 and NDK r29. Set ANDROID_HOME to the SDK root and ANDROID_NDK_HOME to the NDK root. The resource packer uses the macOS sips tool or ImageMagick. The build also accepts explicit ANDROID_JAR and ANDROID_BUILD_TOOLS paths.

~~~sh
python3 platforms/android/build.py
~~~

The script invokes the NDK compiler, AAPT2, javac, D8, zipalign and apksigner. It does not download Gradle dependencies or install an emulator. Test builds use a generated development key in the private build directory. The key and password must remain outside source control. Keep this key locally for subsequent updates to the same test installation.

For an owner-signed distribution APK, supply an existing PKCS#12 store and alias. Use a protected prompt or the VEY_ANDROID_STORE_PASSWORD environment variable. Do not put the password on the command line.

~~~sh
python3 platforms/android/build.py --keystore /path/to/release.p12 --alias vey
~~~

## Play distribution and reporting

Use the [bundle build and verification guide](PLAY.md) to produce an upload artifact. Development APKs and Play may use different signing certificates. Keep the original app and its data intact when testing. The isolated staging ID is suitable for side-by-side checks.

Settings includes a read-only copy of the [privacy policy](../../PRIVACY.md). Users can switch between the three packaged translations without changing the UI language. The policy opens without a provider, account or network. The build checks all three source documents against the packaged assets.

A flag under an AI reply and a Settings entry both open the reporting disclosure. After confirmation, a separate WebView loads the public report form from Google. Its allowlist covers only the blank form, its submission route and selected static resources. This view has no native message channel, service secret, chat context, file chooser or hardware access. The report connection goes directly to Google outside a configured model proxy. Responders can choose a category and optionally describe the problem. Keep editor access restricted and public response summaries disabled. Review reports when improving safeguards, test representative cases with synthetic examples and honor the [deletion procedure](../../PRIVACY.md#android-ai-reports-and-deletion).

If Google Forms is unreachable, the app offers a new blank form or a return to the current screen. Only the user can initiate another request. An interrupted response does not establish whether a submission arrived, so Vey never retries a submission automatically. A separate button copies only the public support email address. Email identifies its sender.

Run these checks from the repository root with JDK 17 and Node.js 20 or later. The first command builds the native helpers used by the Android UI fixtures. Both commands work offline.

~~~sh
platforms/shared/tests/build.sh
sh platforms/android/tests/play.sh
~~~

## Platform behavior

- [Android Keystore](https://developer.android.com/privacy-and-security/keystore) holds a non-exportable AES key. The device stores authenticated GCM records with distinct nonces, record-specific associated data and atomic replacement under no-backup storage. Key access errors are surfaced without wiping the records.
- A fixed HTTPS document origin maps only to packaged files. A [WebMessagePort](https://developer.android.com/reference/android/webkit/WebMessagePort) is transferred to the exact trusted origin. The local chat renderer disables file access, mixed content, arbitrary redirects and WebView network loading.
- The native network layer uses validated TLS for both the outer HTTPS proxy and each service. It bounds response headers, rejects ambiguous framing, streams response bytes into the native parser and closes the affected socket on cancellation. No global proxy or trust settings are modified.
- Dictation requests microphone permission at the first use. It uses Android's on-device speech recognizer where supported. Voice availability depends on installed system recognition and voice packs. The client reports unavailability instead of silently delegating voice input to a remote service.
- Regular chats expose **Record audio and history** in More options and Settings. This separate action captures up to 60 seconds of 16 kHz mono PCM when supported. Choose **Stop and save** to keep a take. A cap or read interruption leaves captured audio available for manual saving. Cancel, closing the panel and leaving the foreground discard unsaved samples. The standard APK and Play build use on-device system dictation for microphone and hold gestures. This system path returns text only.
- The recording library uses an independent Keystore key and a private no-backup directory. Audio stays in native code. Playback, manual deletion and custom expiry are available locally. Expiry is off by default and is measured from saving. Temporary, private, offline demo and local-only chats have no recording entry point. The default APK and Play bundle can replay saved audio. The [optional Whisper APK](whisper/README.md) saves ordinary composer dictation before local recognition. It can also transcribe a selected recording on the device. File transcription never opens the system microphone or uploads a clip.
- The [optional offline APK](whisper/README.md) saves a regular dictation before transcribing it. It checks the recorded samples and the published file. Retry and playback use the recording library, even after a restart.
- Share targets and text selection insert a draft without automatically sending it. The Storage Access Framework imports a selected UTF-8 text file up to 256 KiB and writes Markdown to a user-chosen destination.
- Launcher icon selection is hidden until Android 13+, a resolvable launcher and all three declared aliases support [atomic component updates](https://developer.android.com/reference/android/content/pm/PackageManager#setComponentEnabledSettings(java.util.List)). Vey requires an enabled, exported default home handler, three distinct nonzero icon resources, matching alias targets and exactly one consistent launcher entry. It applies all three states in one package-manager transaction. After a denial or inconsistent refresh it attempts to recover the prior selection and hides the control for this activity. Returning to Script clears component overrides so future launches follow the manifest defaults. Resume refreshes the reported selection.
- A fresh installation on an earlier Android version starts with Script and never exposes the switch. The app does not rewrite an externally imposed component state on unsupported systems. Stable alias names allow an existing selection to survive an upgrade when the package manager preserves overrides. A reset or reinstall uses the manifest default. OEM launchers may cache or substitute icons, and the app cannot guarantee that every launcher renders an alternate icon immediately.

A separate local-only image picker requests one JPEG or PNG. It needs no broad media permission. The decoder bounds the original, applies EXIF orientation and produces a metadata-free JPEG plus a small preview. See [image limits](../shared/README.md#image-input).

### Offline text demo

Choose **Try the offline demo** in a blank chat, tap **Insert an example**, then send and choose **Count locally**. A second message compares lengths. Send `/total` to add up completed samples in the current branch. For an attached UTF-8 file the count applies to the file. The caption and text remain visible in the conversation. **Exit demo** starts a fresh regular chat without moving the sample or changing the selected service.

This mode counts Unicode scalar values, including spaces and line breaks. It uses deterministic rules and requires no model, account, keys or downloads. Native preview and execution receive the current input and previous numerical counts. Both operations have no service route. The [test driver](tests/demo-driver.cpp) fails if either operation tries to load a profile or send a network request. The regular UI saves standard demo chats in local history. Temporary samples skip saved history. Users must confirm any explicit share or export. The demo is excluded from device transfer.

### Offline calculator

From an empty Android chat, tap **Calculator**. Enter two signed decimal numbers separated by one operator, for example `18 * 24`, then tap **Calculate**. The result is `432`. The operator buttons insert +, −, × or ÷. Input also accepts ASCII keyboard equivalents. Each number can contain up to 15 significant digits. Calculations use double precision and a decimal result may be rounded. Parentheses, chained calculations and formulas are unsupported.

Calculations run directly on the device using the same arithmetic function as the local model tool. They require no model, credentials or connection. The calculator uses a separate transcript and leaves the current chat, its draft and attachments untouched. Copy a result or branch from it to continue independently. Ordinary calculator chats are saved in protected history. Reopen one from the sidebar. Temporary mode keeps calculations in memory until the panel closes. Opening a saved calculation from temporary mode works on a private copy. Manual clipboard, sharing and export actions can move text outside Vey.

Run the [shared native checks](../shared/README.md) first, then run the offline calculator checks from the repository root.

~~~sh
node platforms/android/tests/calculator.cjs
~~~

## Device transfer

The dedicated picker requests a local-only content URI for a .veytransfer document through the Storage Access Framework. Vey requests FLAG_SECURE for transfer views. Only encrypted ASCII is sent to the provider. Some providers may rename a file or synchronize it independently. Use a local destination that you trust. The ordinary text path checks a selected document's display name when available and also screens for a transfer envelope. Refer to the [shared transfer guide](../shared/README.md#encrypted-device-transfer) for limits, key handling and import behavior.

## Checks

### Local checks for AI-generated text

Android checks a limited set of explicit requests and delivery phrases in English, Chinese and Japanese for categories such as child exploitation, deceptive documents and phishing. The check runs in the app process. It adds no model instructions, analytics, network calls or moderation records. Open **Settings → Sharing with AI services** to see its scope. The same check applies to all Android users and builds.

A match at preflight leaves the draft editable. The coordinator also checks selected context, proposed tool arguments, tool results before another model request, and streamed or complete replies, including research. A failed reply is excluded from future turns. Earlier text can be visible before a later fragment triggers a local block or provider refusal. Android then clears the preview and omits it from the saved reply. The original question and a generic error may remain in ordinary chat history. Prior requests cannot be recalled.

These are language-specific heuristics. They can miss paraphrases, other languages, long obfuscations or harmful material without an explicit cue, and can misclassify quoted or educational material. They do not inspect pixels or classify all content delivered by third-party services. Review provider safeguards, report handling and residual risks before distribution. See [Google Play policy](https://support.google.com/googleplay/android-developer/answer/13985936?hl=en) and [safeguarding guidance](https://support.google.com/googleplay/android-developer/answer/16353813). Passing these tests alone does not establish compliance.

Run the shared native checks first. The extra host tests use only benign fixtures and do not need a device.

~~~sh
sh platforms/shared/tests/build.sh
node platforms/android/tests/content.cjs
classes=$(mktemp -d)
javac --release 8 -encoding UTF-8 -d "$classes" platforms/android/src/app/wxen/vey/ContentCheck.java platforms/android/tests/ContentCheckTest.java
java -cp "$classes" app.wxen.vey.ContentCheckTest
~~~

### Renderer interruption

If Android removes the chat renderer, Vey closes the original message port and chat bridge, discards staged input and stops local voice work. A native screen explains the interruption and offers **Reopen Vey**. Reopening creates a fresh Activity. The initial share intent is consumed once. Only existing saved chat data is available after restarting. Temporary chats, draft text and unfinished replies may be lost. Reopening never automatically repeats a model request or tool action. An already authorized file export can finish independently.

The report form has its own renderer-loss handler. The main view and the report form can share a renderer, so each cleans up its own view. See [WebViewClient.onRenderProcessGone](https://developer.android.com/reference/android/webkit/WebViewClient#onRenderProcessGone(android.webkit.WebView,%20android.webkit.RenderProcessGoneDetail)).

The offline Android policy suite includes the [renderer lifecycle test](tests/RendererRecoveryTest.java). To exercise the native recovery screen separately, use an existing empty staging profile and pass both `--staging` and `--renderer-recovery` to the instrumented test command below. The opt-in scenario invokes the main callback with a synthetic text share and a draft, checks immediate view disposal and opens the replacement once. It checks that the previous share is absent and that editing still works. The test does not terminate a renderer or reproduce actual memory pressure. Measure process death and OEM memory behavior on designated hardware separately.

### Launcher and device tests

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
