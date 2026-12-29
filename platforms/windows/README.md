# Windows client

The C++17 Win32 application embeds the common offline UI in [Microsoft Edge WebView2](https://learn.microsoft.com/en-us/microsoft-edge/webview2/). Windows 10 version 2004 or later and the current Evergreen Runtime are required. Both x64 and ARM64 builds include their architecture-specific WebView2 loader.

- Only the local virtual origin can send and receive native messages. Navigation, new windows, browser permissions, host objects, autofill and browser accelerators are disabled.
- Per-user [DPAPI](https://learn.microsoft.com/en-us/windows/win32/api/dpapi/nf-dpapi-cryptprotectdata) protects settings, notes and chats. A failed decryption never recreates an empty account. Portable records are under the current user's local application data directory. Windows may virtualize this path for a Store package.
- Static libcurl uses the Windows Schannel trust store. HTTPS proxy credentials are isolated to CONNECT. Provider redirects and implicit proxy environment variables are disabled. Only the public, unauthenticated built-in catalog can follow its exact Gitee download path.
- Speech uses local Windows SAPI components. Dictation and playback depend on installed recognition and voice packs. Vey never installs a language pack automatically.
- The Store icon remains fixed. File import uses the native picker for UTF-8 text up to 256 KiB. Exports contain human-readable Markdown.
- The native image dialog accepts JPEG and PNG files on a local drive. A worker uses Windows Imaging Component to orient, downsample and flatten each image before re-encoding. The coordinator strips metadata and requests confirmation before sending. See [image limits](../shared/README.md#image-input).

## Saved dictation

In a regular chat, choose **Dictate and save audio on this device** or use the optional hold gesture. Stop or release to save up to 60 seconds locally and transcribe. Slide up and release, or press Escape while dictating, to discard. An interruption such as switching applications can leave an incomplete recording. Vey stops input when it loses foreground and suppresses the interrupted result. If the microphone supplies no samples or storage fails, there may be no recoverable recording.

**Recent recording** opens the newest recordings. Typing, closing the shortcut or switching chats hides the shortcut. Find the recording again under **More options → Saved recordings** or **Settings → Saved recordings**. Choose **Play** or, with a matching Microsoft desktop speech pack, **Transcribe on device**. Check or edit the text and choose **Add to draft**. Recognition never sends a message.

**Keep recordings** defaults to **Until I delete them**. A positive number of minutes, hours or days sets a period from the time of saving. Shortening a period or turning on automatic deletion asks for confirmation and affects existing recordings. Expiry runs while the app is open and at startup. Deleting a chat and deleting a recording are independent.

Temporary chats and the explicit **More options → System dictation · Text only** command use the existing configured in-process SAPI engine. Use a trusted installed engine. These paths keep no recording in Vey. Local-only chats, the offline demo and calculator have no recording history.

### Local implementation

The ordinary route starts a single [WASAPI input](https://learn.microsoft.com/en-us/windows/win32/coreaudio/capturing-a-stream) after a gesture. It requests shared-mode PCM16 at 16 kHz mono with [Windows format conversion](https://learn.microsoft.com/en-us/windows/win32/coreaudio/audclnt-streamflags-xxx-constants). The input closes before recognition. The app verifies a per-user DPAPI record against the captured bytes. A filename contains a random identifier, save time, sample count and interruption flag. The record stores PCM. It carries no transcript or chat identifier and stays outside chat export and device transfer. Windows account access, system backups and storage recovery are separate considerations.

The native recognizer receives only [an explicit memory stream](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/ee413281%28v%3Dvs.85%29) and requires a matching Microsoft desktop token in the [MS-1033-80-DESK family](https://learn.microsoft.com/en-us/dotnet/api/system.speech.recognition.speechrecognitionengine.-ctor?view=netframework-4.8). Availability depends on the installed Windows components. No fallback microphone, automatic download, online transcription request or default-engine change is used. Vey accepts genuine final phrases only after the stream ends successfully. The [Windows worker checks](tests/recordings.cpp) and [renderer checks](../shared/tests/windows-recordings.cjs) use synthetic input.

## Device transfer

The transfer workflow uses a native file dialog with a .veytransfer filter, overwrite confirmation and the option to omit recent documents. The ordinary text path rejects transfer file names and recognized envelopes. Minimize or close the key page when leaving your desk. Vey also requests dismissal of sensitive transfer views when minimized. The [shared transfer guide](../shared/README.md#encrypted-device-transfer) explains key handling and retention limits.

## Build

Use Python 3.12+, CMake 3.29+, Ninja and [LLVM-MinGW](https://github.com/mstorsjo/llvm-mingw/releases) with its compiler prefix on PATH. The verified cross-build used LLVM-MinGW 20261215 UCRT, WebView2 SDK 1.0.4402.50 and libcurl 8.24.0. Artwork packaging uses the macOS sips tool or ImageMagick. The build fetches pinned libcurl and WebView2 archives over HTTPS and verifies their SHA-256 digests before unpacking. Runtime license notices ship with the application.

~~~sh
python3 platforms/windows/build.py --portable-only --arch x64
~~~

For MSIX output, also put the [MSIX SDK](https://github.com/microsoft/msix-packaging) makemsix command on PATH, built with packaging and manifest validation enabled. The development reference used SDK revision 25a65f5c1690930813bcc10cdf1d59fa865f2bb1. Build both architectures to create a bundle.

~~~sh
python3 platforms/windows/build.py
~~~

The SDK's cross-platform writer produces a validated flat bundle. The [bundle helper](bundle.py) embeds each application byte-for-byte without compression, records its byte range in the manifest and regenerates the bundle manifest block map. The build invokes Microsoft's independent reader to unpack the applications and bundle. It verifies all staged application files, each embedded byte range and package identity. The default artifacts land under .build/windows/dist.

## Distribution

- Extract a portable ZIP into its own directory and launch Vey.exe. Keep WebView2Loader.dll and the ui directory beside the executable.
- The MSIX and MSIX bundle target the reserved Store identity in [AppxManifest.xml](AppxManifest.xml). They are unsigned ingestion candidates. Microsoft Store certification, signing and distribution are separate steps. Use your own Store identity and brand when maintaining a fork.
- The restricted runFullTrust capability is required for the desktop process. It hosts WebView2, invokes the file picker, communicates with configured model providers and uses the operating system credential protector. The executable requests the invoking user's privileges. No elevation service, remote code installer, custom driver or network filter is included.
- Before publishing a new version, synchronize the package manifest, executable resource version and build script version. Verify the existing Store identity and reserve the fourth component for Store use. Review the [Store package requirements](https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/msix/app-package-requirements) and run Windows certification checks on each target architecture.

See [shared design and regression checks](../shared/README.md).

See the [platform verification record and dependency notices](../shared/VERIFICATION.md). A portable ZIP is intended for development checks. A Store-signed build and a portable executable have different signing, update and storage behavior.

## Reproduce the Windows checks

Build x64 with the normal script first. Keep the object files and dependency directory. Run these examples from the repository root with the same LLVM-MinGW toolchain. Adapt C and D to an explicit cache and build directory if you supplied build flags. For a separate local run, extract the x64 portable ZIP under an isolated QA folder and set LAB to the extracted directory containing Vey.exe and ui. Keep every QA binary outside package assembly.

~~~sh
C="$PWD/.build/windows/dependencies"
D="$PWD/.build/windows"
LAB="$PWD/.build/windows/qa/Vey"
python3 platforms/windows/tests/build_sample.py --cache "$C" --build "$D" --output "$LAB/VeySample.exe"
~~~

[The sample builder](tests/build_sample.py) reuses the actual core objects, the Win32 shell and packaged WebView2 assets. It generates temporary copies of the shell sources, switches the shell to a dedicated profile and replaces the production network and record adapters with [a deterministic local fixture](tests/sample.cpp). Launch VeySample.exe on a Windows test desktop that can fit a 1536 × 960 client. The test writes only its own visible client area to SampleScreenshots, moves through three localizations and exits. The visible label identifies the local demo. The fixture checks that the SDK selected the calculator, executed exactly one call and supplied 42 as the result before returning a prewritten explanation.

Use the separate image scenario to verify uploads without touching personal files. It builds a one-purpose test executable with a synthetic JPEG, an offline model and a test-only local UI driver. It captures the confirmation and result, checks that decline sends nothing, verifies pixel orientation and validates that a follow-up contains no image. The test requires an unobscured 1536 × 960 client. Run it in the same extracted test folder as the portable UI assets.

~~~sh
python3 platforms/windows/tests/build_sample.py --images --cache "$C" --build "$D" --output "$LAB/VeyPictures.exe"
~~~

The audit file in SampleScreenshots contains one line per locale. Each passing line records five expected model requests. The first two exercise the image and subsequent text turn. Three more verify older evidence after an unrelated 106,000-character response. This fixture checks that the icon control is absent and that the older-evidence switch starts disabled. The only Windows icon is the bundled Script mark. The application bundle contains none of the QA executables or drivers.

For the encrypted transfer round trip, compile the staging-only scenario beside a fresh copy of the portable UI assets.

~~~sh
python3 platforms/windows/tests/build_sample.py --transfer --cache "$C" --build "$D" --output "$LAB/VeyTransfer.exe"
~~~

The test shell uses an isolated in-memory profile. It supplies a disposable path in place of the interactive file dialog and exercises the same native file reader and writer as the application. All three languages test sharing, the wrong-picker warning, masked-field cleanup, cancelling a pending import, importing selected copies and disabled notes. No screenshot helper is included in this scenario. The generated key is confined to hidden test fields and a local renderer closure. TransferResults.txt contains only the language and a fixed status label. The temporary encrypted file is removed after each run.

For an explicit foreground screenshot of an empty QA installation, build [the window checker](tests/window.cpp) and place it alongside that installation's Vey.exe. Press Capture Vey while the client is visible. The helper verifies the window class, title, owner executable path, dimensions and foreground visibility. Use a dedicated test profile with no private data. This helper requires a work area of at least 2200 × 1100 physical pixels.

~~~sh
x86_64-w64-mingw32-clang++ -DUNICODE -D_UNICODE -D_WIN32_WINNT=0x0A00 -DNTDDI_VERSION=0x0A000006 \
  -std=c++17 -static -municode -mwindows -Os -s platforms/windows/tests/window.cpp \
  -ldwmapi -lgdiplus -lgdi32 -o "$LAB/VeyQA.exe"
~~~

[The network probe](tests/transport.cpp) uses the same network object and static Schannel build as Vey. Launch it only when the two public index URLs may be contacted. It shows the expected diagnostic for the removed option, both HTTP statuses, response sizes and index shape. No account or gateway key is required.

~~~sh
x86_64-w64-mingw32-clang++ -DUNICODE -D_UNICODE -D_WIN32_WINNT=0x0A00 -DNTDDI_VERSION=0x0A000006 \
  -DCURL_STATICLIB -I"$C/curl-8.24.0/include" -Iplatforms/windows/src -Iplatforms/shared/native -Ivendor \
  -std=c++17 -static -municode -mwindows -Os -s platforms/windows/tests/transport.cpp \
  "$D/x64/records.o" "$D/x64/network.o" "$C/curl-8.24.0-x64/lib/libcurl.a" \
  -lole32 -loleaut32 -luuid -lshell32 -lgdi32 -ladvapi32 -lbcrypt -lcrypt32 -lsecur32 \
  -lws2_32 -liphlpapi -o "$LAB/VeyTransport.exe"
~~~
