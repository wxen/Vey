# Cross-platform verification

The Windows and Android builds share the native coordinator, provider codecs and local UI. A browser layout preview, a loopback test and an authenticated provider call answer different questions. Keep their evidence separate.

## Capabilities by host

| Function | Windows | Android |
|---|---|---|
| Chat, branching, temporary sessions, visible-text Markdown, optional notes | C++17 coordinator with WebView2 | Same coordinator with Android WebView |
| Model formats | Responses, Chat Completions, Messages, DeepSeek, Gemini | Same |
| HTTPS transport | Static libcurl with Schannel | Platform TLS sockets with a bounded HTTP/1.1 reader |
| Local records | User-scoped DPAPI | Android Keystore and AES-GCM |
| Tools | Time, arithmetic, approved MCP calls, optional Exa search | Same |
| Research | Three model reviews followed by synthesis | Same |
| File entry and export | Native file dialog, UTF-8 text, Markdown | Storage Access Framework, UTF-8 text, Android share intents, Markdown |
| Speech | Local SAPI voice and in-process recognition if installed | Offline voice and Android 12+ on-device speech recognition if available |
| Appearance | Color, type, theme, spacing, transparency. Fixed Store icon | Same settings, plus guarded Android 13+ launcher aliases |
| Language | English, Simplified Chinese, Japanese | Same |

The clients do not ship a model or an owner API key. Connecting to a provider sends the selected context, instructions, enabled memories and any authorized tool output to that service. The network route is chosen independently per service. The package does not alter OS proxies. Input over 256 KiB, image and binary attachments, local OCR and full-duplex media are outside this version's text-file path. Research requires explicit selection. The Sub2API adapter requires a separately managed gateway. No server account is included or assumed.

## Release checks

| Check | Scope | Evidence or limit |
|---|---|---|
| C++17 integration | AddressSanitizer and UndefinedBehaviorSanitizer | Synthetic HTTP responses exercise split UTF-8, truncated events, cancellation, tool schemas, permission decisions, early dispatch controls, proxy policy, protected-record routing and catalog filtering |
| Common UI | Eight isolated browser configurations | Three locales at desktop and mobile widths, plus compact Japanese and tablet Chinese dark layouts. Full interaction checks cover chat, notes, branches, markup, research, cancellation, plugin setup, reload and temporary conversations |
| Android packaging | Android SDK 36, NDK r29, JDK 17 | Development APK, v2/v3 signature, verified 16 KiB ZIP alignment, ARM64, ARMv7 and x86-64 library slices |
| Android hardware | One ARM64 phone, API 31, WebView 114 | Cold start, protected profile restoration, three languages, offline plugin installation and removal, and an instrumented conversation against a loopback TLS endpoint |
| Android transport | Isolated on-device process | TLS origin returned 200, nested TLS CONNECT returned 200, rejected CONNECT returned 407. Fixture checks chunked bytes, session metadata and separation of proxy and provider authentication |
| Windows packages | LLVM-MinGW x64 and ARM64 | Both binaries cross-compiled. Microsoft MSIX SDK unpacked each MSIX and both embedded bundle architectures. Payload bytes and package family matched. These are packaging checks, separate from native execution or the Windows App Certification Kit |

The Android API 31 device does not expose the alternate-icon control. The Android 13+ icon switching path needs a supported launcher for runtime testing. An unavailable DNS resolver prevented a public catalog refresh in one hardware test. Offline catalog setup worked. The loopback origin does not establish the availability, speed or answer quality of any online model. Unauthenticated fixture results must never be presented as a provider comparison.

## Reproduction

1. Use the dependency snapshots committed under vendor. Install the external build tools in a separate work directory. See the [Android](../android/README.md) and [Windows](../windows/README.md) build instructions.
2. Run [the native checks](tests/build.sh) and [the isolated Playwright checks](tests/browser.cjs) as documented in the [client overview](README.md).
3. For a Windows package, run the commands below in a new verification directory. The signature-skip option applies only to unsigned Store candidates in this local read-back check. Never disable OS signature checks to install an app.

~~~sh
makemsix unpack -p Vey-1.0.1.0-x64.msix -d verify-x64 -ss
makemsix unpack -p Vey-1.0.1.0-arm64.msix -d verify-arm64 -ss
makemsix unbundle -p Vey-1.0.1.0.msixbundle -d verify-bundle -ss -sl -sp -extract-all
~~~

4. Match each architecture, package family, executable and WebView2 loader. Verify that the manifest lists the same three languages and that the application has no installer, embedded browser account or private credentials.
5. Run the [instrumentation harness](../android/tests/device.py) on a designated empty development profile. Confirm that the instrumentation package is gone afterward. Check the target application's digest before reporting a hardware result.
6. Repeat live provider and speech checks separately, with explicit service authorization. Never save unredacted provider traces or credentials in a public bug report.

## Third-party and brand rights

| Component | Inclusion | License and notices |
|---|---|---|
| Vey coordinator and SDK snapshots | Compiled on both platforms | MIT. Each corresponding SDK license is included with the application |
| [nlohmann/json](https://github.com/nlohmann/json) | Compiled headers | [MIT](../../vendor/nlohmann/LICENSE.MIT) |
| [libcurl](https://curl.se/docs/copyright.html) | Static Windows client | curl license. The exact source archive's COPYING file ships with the binary |
| [WebView2 SDK loader](https://www.nuget.org/packages/Microsoft.Web.WebView2/) | Windows architecture-specific loader | The NuGet package's BSD-style LICENSE.txt accompanies the loader. The Evergreen Runtime is supplied separately by Microsoft |
| [LLVM-MinGW](https://github.com/mstorsjo/llvm-mingw) | Windows runtime portions | The distribution's LICENSE.TXT accompanies the build, including the Apache 2.0 LLVM exceptions and MinGW notices |
| [Android NDK libc++](https://developer.android.com/ndk/guides/cpp-support) | Static Android C++ runtime | LLVM project license with LLVM exceptions. Platform runtime and WebView are supplied by the operating system |
| [MSIX SDK](https://github.com/microsoft/msix-packaging) and [Playwright](https://github.com/microsoft/playwright) | Build and verification tools | MIT and Apache 2.0 respectively. Neither is shipped in the application |
| Vey name, app marks, rendered icons and drawing program | Packaged branding | [Reserved artwork and name](../../brand/NOTICE.md), excluded from the MIT grant |

The project does not embed Sub2API server code, third-party prompt archives, account data or remote executable plugins.
