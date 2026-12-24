# Windows client

The C++17 Win32 application embeds the common offline UI in [Microsoft Edge WebView2](https://learn.microsoft.com/en-us/microsoft-edge/webview2/). Windows 10 version 2004 or later and the current Evergreen Runtime are required. Both x64 and ARM64 builds include their architecture-specific WebView2 loader.

- Only the local virtual origin can send and receive native messages. Navigation, new windows, browser permissions, host objects, autofill and browser accelerators are disabled.
- Per-user [DPAPI](https://learn.microsoft.com/en-us/windows/win32/api/dpapi/nf-dpapi-cryptprotectdata) protects settings, notes and chats. A failed decryption never recreates an empty account. Portable records are under the current user's local application data directory. Windows may virtualize this path for a Store package.
- Static libcurl uses the Windows Schannel trust store. HTTPS proxy credentials are isolated to CONNECT. Redirects and implicit proxy environment variables are disabled.
- Speech uses local Windows SAPI components. Dictation and playback depend on installed recognition and voice packs. Vey never installs a language pack automatically.
- The Store icon remains fixed. File import uses the native picker for UTF-8 text up to 256 KiB. Exports contain human-readable Markdown.

## Build

Use Python 3.12+, CMake 3.29+, Ninja and [LLVM-MinGW](https://github.com/mstorsjo/llvm-mingw/releases) with its compiler prefix on PATH. Artwork packaging uses the macOS sips tool or ImageMagick. The build fetches pinned libcurl and WebView2 archives over HTTPS and verifies their SHA-256 digests before unpacking. Runtime license notices ship with the application.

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
