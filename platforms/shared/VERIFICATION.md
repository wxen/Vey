# Cross-platform verification · 1.3.0

The Windows and Android builds share the native coordinator, provider codecs and local UI. A browser layout preview, a loopback test and an authenticated provider call answer different questions. Keep their evidence separate.

## 1.3.0 verification

- Checked Windows x64 and ARM64 1.3.0.0 with the Microsoft MSIX SDK and independent archive checks. Both bundle members matched their respective MSIX files. Each portable ZIP matched 19 MSIX payload files, including the Unicode notice. Verified the reserved identity, three UI languages, tile and executable icon sizes, loader architecture and package block maps.
- An authorized Windows 11 x64 host matched 31 file digests, covering the 19 portable files, x64 MSIX and 11 isolated QA inputs. Three offline WebView2 fixtures exited successfully. They used the packaged UI and production coordinator objects with in-memory test adapters. The catalog fixture read three synthetic indexes and retained independent same-ID installations. Encrypted transfer passed in three languages. The image and older-history fixture completed five model requests per locale.
- Verified the Android development APK 1.3.0 (7) on ARM64 hardware running API 31. Upgrading from 1.2.0 (6) preserved the signing certificate, UID, original installation time and sole Script launcher. The installed digest matched the release APK. Both APK signature schemes v2 and v3 and 16 KiB alignment passed for all three ABI slices. The isolated staging build matched the shipping ARM64 library and all packaged web assets. Android cleartext stayed disabled. Only staging used a synthetic DNS alias for remote-service tests.
- In English, Chinese and Japanese on each host, the context fixture counted 24 ordinary synthetic model attempts, nine local-model replies, three pending note revocations and three individually authorized searches. It exercised distinct catalog entries, local-only conversations, blocked external continuation, parameter reporting, note correction and deletion, research assignments and source labels. Separate Android tests covered encrypted file transfer, proxy failure and direct retry policy, nested TLS and private catalog routing.
- Windows ARM64 execution, Windows Store installation and certification, real Android 13+ icon switching, microphone use and paid provider behavior were outside this run. Windows device tests used offline transport. A separate host-side test used the same curl sender with a real loopback listener. The production Android profile was not opened by the test harness.

## Capabilities by host

| Function | Windows | Android |
|---|---|---|
| Chat, branching, temporary sessions, visible-text Markdown, optional notes | C++17 coordinator with WebView2 | Same coordinator with Android WebView |
| Model formats | Responses, Chat Completions, Messages, DeepSeek, Gemini | Same |
| HTTPS transport | Static libcurl with Schannel | Platform TLS sockets with a bounded HTTP/1.1 reader |
| Local records | User-scoped DPAPI | Android Keystore and AES-GCM |
| Tools | Time, arithmetic, approved MCP calls, optional Exa search | Same |
| Research | One to three model reviews followed by synthesis | Same |
| File entry and export | Native file dialog, UTF-8 text, Markdown | Storage Access Framework, UTF-8 text, Android share intents, Markdown |
| Image input | Windows Imaging Component, one JPEG or PNG | Android BitmapFactory and ExifInterface, one JPEG or PNG |
| Model approval | Confirm by default. Optional session-only approval for text | Same |
| Private plugin indexes | Primary and mirror credentials bound to separate URLs | Same |
| Speech | Local SAPI voice and in-process recognition if installed | Offline voice and Android 12+ on-device speech recognition if available |
| Appearance | Color, type, theme, spacing, transparency. Fixed Store icon | Same settings, plus guarded Android 13+ launcher aliases |
| Encrypted transfer | Web Crypto and native file dialog | Web Crypto, local document picker and protected transfer views |
| Language | English, Simplified Chinese, Japanese | Same |

The clients do not ship a model or an owner API key. Connecting to a provider sends the selected context, instructions, enabled memories and any authorized tool output to that service. The network route is chosen independently per service. The package does not alter OS proxies. Text files over 256 KiB, PDF extraction, local OCR and full-duplex media are outside this version's attachment path. Binary files are limited to JPEG and PNG input through a separate native image flow. Research requires explicit selection. The Sub2API adapter requires a separately managed gateway. No server account is included or assumed.

## Release checks

| Check | Scope | Evidence or limit |
|---|---|---|
| C++17 integration | AddressSanitizer and UndefinedBehaviorSanitizer | Synthetic HTTP responses exercise split UTF-8, truncated events, cancellation, tool schemas, permission decisions, proxy policy, protected-record routing and catalog filtering |
| Common UI | Offline Node DOM double | Three languages, valid and invalid launcher advertisements, resumption events, approval invalidation, and temporary-chat isolation. The previous 1.0.2 layout suite used eight browser configurations |
| Older evidence | Offline Node and C++ model payloads | 36 synthetic English, Chinese and Japanese cases including earlier assistant replies, stale corrections, similar IDs, missing keys, failed turns, uncut short chats and oversized threads |
| Android packaging | Android SDK 36, NDK r29, JDK 17 | Development APK version 1.1.0, version code 5, v2/v3 signature, verified 16 KiB ZIP and ELF alignment, ARM64, ARMv7 and x86-64 library slices |
| Android hardware | One ARM64 phone, API 31, WebView 114 | Cold start, protected profile restoration, three languages, offline plugin installation and removal, a streamed, instrumented conversation against a loopback TLS endpoint, branching, interrupted-stream recovery, proxy assignment and the opt-in direct retry |
| Android transport | Isolated on-device process | TLS origin returned 200, nested TLS CONNECT returned 200, rejected CONNECT returned 407. Fixture checks chunked bytes, session metadata and separation of proxy and provider authentication |
| Windows packages | LLVM-MinGW x64 and ARM64 | Both 1.1.0.0 binaries cross-compiled. Microsoft MSIX SDK unpacked each MSIX and both embedded bundle architectures. Payload bytes and package family matched |
| Windows hardware | Windows 11 x64 | The portable executable ran with the installed WebView2 runtime. Main window, language persistence, reasoning slider, appearance, settings and online plugin refresh were observed. A credential-free transport probe returned HTTP 200 and valid catalogs from GitHub and Gitee |
| Windows offline sample | Dedicated x64 test executable | The real coordinator, local calculator, SSE decoder and WebView2 rendered three localized album examples. The scripted model response was gated on the correct tool result and clearly labeled as a local demo |

The desktop test used the portable build. MSIX installation, Microsoft certification, Windows ARM64 execution and the Windows App Certification Kit are separate checks. External model credentials, authenticated Sub2API usage, remote speech and live media were not exercised by these fixtures.

The Android API 31 device does not expose the alternate-icon control. The Android 13+ icon switching path needs a supported launcher for runtime testing. An unavailable DNS resolver prevented a public catalog refresh in one hardware test. Offline catalog setup worked. The loopback origin does not establish the availability, speed or answer quality of any online model. Unauthenticated fixture results must never be presented as a provider comparison.

## Reproduction

1. Use the dependency snapshots committed under vendor. Install the external build tools in a separate work directory. See the [Android](../android/README.md) and [Windows](../windows/README.md) build instructions.
2. Run [the native checks](tests/build.sh) and [the isolated Playwright checks](tests/browser.cjs) as documented in the [client overview](README.md).
3. For a Windows package, run the commands below in a new verification directory. The signature-skip option applies only to unsigned Store candidates in this local read-back check. Never disable OS signature checks to install an app.

~~~sh
makemsix unpack -p Vey-1.1.0.0-x64.msix -d verify-x64 -ss
makemsix unpack -p Vey-1.1.0.0-arm64.msix -d verify-arm64 -ss
makemsix unbundle -p Vey-1.1.0.0.msixbundle -d verify-bundle -ss -sl -sp -extract-all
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

## 1.1.0 evidence and limits

- The separate transfer test suite passed 157 codec and storage checks, 618 UI checks in two host modes and three languages, 67 Android file checks and 29 Windows framing checks. They cover normal records without a per-note activation flag, old attachment markers, new disabled imported notes, explicit scope selection and error recovery.
- The Android staging run on API 31 exercised the actual WebView, local fixture provider and protected record storage. It intercepted the system chooser intent and supplied only synthetic data. It checked the window protection flag, export confirmation, hidden-field cleanup, refusal to attach the transfer document as ordinary text, two successful unlocks, cancel-before-commit, retained draft, imported copies and disabled notes. The number of model requests did not change during the transfer.
- A Windows x64 staging executable similarly exercised WebView2 and production file I/O in English, Chinese and Japanese. The test shell replaced the model and record adapters and supplied only a disposable test path. The one-time key never crossed the test bridge or entered a screenshot. The result log contains only fixed labels. The local provider and preselected Windows path exercise data flow. They cannot prove behavior of every file picker, clipboard, synchronization service or OEM overlay.
- Windows x64 also completed the image and older-history checks in all three languages. The production executable started, exposed the new setting and loaded the public catalog. All 18 remote files matched the local x64 MSIX and portable ZIP. Microsoft Store approval and ARM64 execution remain separate.
- The Android development APK upgraded the existing 1.0.3 installation in place. Its signing identity, application UID and original installation time were preserved. The installed digest matched the local APK. Both release archives retained the three launcher aliases, artwork and default states. The real API 31 phone exposed only Script. Android 13+ switching and launcher caching were tested with framework doubles. Compatible-device testing remains open.
- The transfer path is for encrypted file copies. It does not include live device discovery, LAN, Bluetooth or relay synchronization. No personal photos, real provider credentials or user migration data were used in these tests.

## 1.0.3 evidence and limits

- Version 1.0.3 was built with the five refreshed dependency snapshots tracked in vendor/sources.json. The common coordinator still uses the public agents SDK with the original 8 MiB JSON input bound.
- A separate staging app on Android API 31 and a Windows x64 offline test shell used the production client UI and native coordinator with synthetic responses. An assistant reply contained a unique gate code. After over 106,000 unrelated characters, Android verified the absence of the marker by default, then recovered it only when the new option was enabled. Windows completed five fixture requests per language, including the opt-in long-chat case. The fixture checks the exact outbound payload. It does not establish live-model reasoning quality.
- The older-evidence option is off by default and does not run in temporary chats. It is limited to two short excerpts from the active thread. The tests cover named projects and structured IDs, but do not guarantee recall across every similar name, paraphrase, ambiguous correction or long document. Full transcript persistence is still subject to its 10 MiB limit.
- The signed Android development update kept the same certificate, package UID and original install date. The installed APK matched the local digest. The stock API 31 launcher still resolved Script. No QA package remained after the test.
- Both signed Android archives were inspected offline. The Script, Fold and Bloom aliases, target activities, native marks and default enabled states remained stable between 1.0.2 and 1.0.3. API 33–36 switching, invalid configurations, restored overrides and rejection handling were exercised with JDK doubles only. The pre-33 test also removed the API 33-only type before launch. Actual Android 13+ launcher refresh, upgrades on a switched device and OEM cache behavior still require physical coverage.
- All sixteen files of the deployed portable Windows payload matched the x64 MSIX and ZIP. Application startup, disabled-by-default history recovery and a live public catalog refresh were observed. Neither Windows architecture packages a Fold or Bloom icon. The verification script reads actual package metadata and assets.

## Regression details

The initial Windows candidate set a libcurl option for .netrc after the corresponding feature had been removed from the static library. The Windows probe reproduced an unknown-option result before transport. Version 1.0.1.0 removes that setter, keeps the feature disabled at build time and reports setup errors through the network error channel. A second issue was a temporary URL returned by the public Gitee catalog. Version 1.0.1 adds a single, narrowly scoped HTTPS redirect exception for the exact official index on Android and Windows. Provider, MCP and custom catalog redirects remain blocked.

For 1.0.2, a separate Android staging package exercised the visible UI, native image path, provider codecs and local HTTPS fixture. Its ARM64 native library and UI assets were byte-identical to the production candidate. The fixture returned a generated two-color JPEG through an intercepted picker intent. No personal media library was opened. The installed development APK was upgraded in place using the existing signing identity. Its SHA-256 matched the final artifact, and the package manager reported the original installation time and application UID.

On both Android ARM64 and Windows x64, the generated 2400 × 1200 JPEG had orientation 6 and a synthetic camera name. The Android fixture included artificial GPS tags. Tests verified the corrected 768 × 1536 output, expected pixel locations, removal of source metadata, zero requests on decline and no image data on the following turn. The Windows fixture substituted a generated file path for the native picker and a test transport for the network. It exercised the same WIC code and coordinator used in the package. The four supported wire formats were checked in native adapter tests. Live vision inference, real private repository credentials and selections from a personal photo library were deliberately excluded.

The Android device test sent synthetic primary and mirror tokens over loopback. A 503 selected the mirror with only its own credential. A 401 produced no mirror request. The tests also verified that reopening the editor never returned the saved keys. The Windows hardware test read back all sixteen portable payload files and compared them to their original package bytes.

Run the independent Python archive checks without a device or external packages.

~~~sh
python3 platforms/shared/tests/verify_packages.py \
  --apk .build/android/Vey-development.apk \
  --windows .build/windows/dist
~~~

The script checks the app payloads against the current UI source, verifies ZIP structure and notices, checks Android ELF architectures and load alignment, recomputes Windows block maps, validates executable architecture, compares portable and packaged payloads and verifies the bundle's embedded byte ranges. It complements the platform signature tools. It does not establish signing trust or Store approval.

## Checking the 1.2 controls

- The note indicator identifies the entries the agent SDK included in the final prepared context of the reply’s initial request. There is no claim that a model relied on them. A successful reply keeps opaque IDs and available modification timestamps in the existing protected local thread. No second copy of titles or bodies is added to the receipt. Deleting an entry leaves the historical link unavailable. Existing 1.1.0 receipts are read on demand and their version is shown as unknown. Missing, ambiguous, restricted or expired records fail closed.
- Current note bodies expand on demand. A note can be edited, disabled, re-enabled with confirmation or deleted with confirmation. Writes are serialized. Failed and competing stale writes do not replace the current in-memory list. Hiding a private sheet dismisses it, including unsaved edits. Android requests its existing capture guard while displaying the sheet.
- Temporary conversations skip saved notes and optional older excerpts, skip transcript writes and omit source receipts. Reviewers only receive their own assignment, the authorized request including any attached text and their own permitted tool results. The final synthesis may use permitted memory and older context.
- Markdown, system share, transfer chat projections, raw error fields, diagnostics and previews exclude local note links, assignments and source manifests. The separate transfer option for deliberately selected saved notes still exports the selected content without its local ID. Visible replies may themselves quote private text or URLs. The app warns before exporting or sharing a conversation with private context. It cannot revoke prior provider copies.
- Research starts with three suggested topics. One to three distinct trimmed assignments can replace them. An empty field uses the suggested English SDK topic with a localized explanation. Each assignment is limited to 512 UTF-8 bytes and cannot contain a NUL. A transfer envelope is rejected. Custom assignments are never persisted. The SDK checks each initial question and assignment before any research request can leave the device. Later dynamic reports and tool results still have their own limits.
- Search starts unchecked for each send, even with a configured service. The named search connector is available to reviewers only. A separate prompt displays each proposed query. General MCP and search are unavailable to synthesis. Ordinary conversation preferences are preserved. This policy governs the app’s connectors and cannot control internal operations at an external provider.
- Unlike the Apple pre-analysis search flow, these hosts retain their per-reviewer, explicitly approved search calls. Worker positions allocate interleaved labels to avoid collisions across parallel calls. For example, the second of three analyses receives S2, S5, S8 and S11. Gaps are expected. There are at most twelve labeled excerpts across all reviewers, each at most 1,320 UTF-8 bytes plus its exact, filtered HTTPS address. Unsafe addresses are omitted. A response link can be copied explicitly. The client never navigates to the result automatically.
- A material receipt is returned only after the follow-up model round containing that exact labeled excerpt completes. A verbatim label in the answer is marked as a match and does not certify factual support. Detection is bounded to 512 labels and twelve distinct unmatched labels. The last three reports live in memory until the chat changes. Links, excerpts, user angles and raw reviewer text are excluded from the stored report metadata.
- Each report shows observed transport attempts, unapproved searches and service-reported usage. Counts include explicit retry dispatches and failures. They do not estimate billing or infer unreported usage. The parameter preview encodes synthetic input locally without a key. A compatibility issue returned by the provider SDK stops the incompatible request without changing the model, API format or endpoint. Conditional tools can affect compatibility. Diagnostics display actual initial wire settings and make no claim about internal model reasoning.

The offline tests use generated records in a temporary host. Run `node platforms/shared/tests/context.cjs` after building the native fixtures. Include `--large` when running the history suite for the three oversized cases. The combined fixture checks 1,667 conditions across both platform profiles and all three interface languages. The history suite covers 36 scenarios and the existing encrypted transfer suite checks 871 conditions. These tests did not send notes or transcripts to a live service.


### Device observations for 1.2.0

The installed Android build reported 1.2.0 (6), with the same application UID, signing certificate and original installation time as 1.1.0. The device APK matched the built file. A single cold launch took 542 ms on that phone. The launcher exposed Script only. A separate test application covered the new access, editing, removal, language and research controls. Temporary QA applications were removed afterward.

The Windows x64 portable application started on a Windows 11 host. The production payload and staged fixtures passed two remote digest checks. The separate WebView2 fixture completed the new controls in all three languages, using 24 simulated model calls and three approved searches. The Android staging run used the same counts. The two-analyst scenario displayed a match for the supplied excerpt and flagged a missing label. The existing transfer and image paths also passed. Neither test environment contacted provider accounts or copied private histories.

Both MSIX architectures matched the portable payload for their CPU. The ARM64 package was built and unpacked. No Windows ARM64 device was available. A launcher's caching behavior on Android 13 and later is still hardware-dependent.
