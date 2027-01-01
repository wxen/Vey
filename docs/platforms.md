# Platform coverage

This matrix describes the code shipped from this tree. A native provider codec alone does not imply that every host exposes a feature. A Windows Store submission, an Apple development signature and an Android development installation are separate distribution states.

| Capability | iPhone, iPad and Mac | Windows and Android |
| --- | --- | --- |
| Host | SwiftUI, platform APIs, C++17 and SQLite | C++17 coordinator, local HTML, CSS and JavaScript in WebView2 or Android WebView |
| Minimum | iOS and iPadOS 17, macOS 14 | Windows 10 2004 with WebView2, Android 8 with a current WebView |
| Chat and history | Persistent and temporary chats, search, stars, branches, optional ongoing chat, scoped notes | Persistent and temporary chats, search, branches, optional notes and [per-chat corrections](note-scope.md) |
| Credentials | Device Keychain, excluded from ordinary exports | Windows DPAPI or Android Keystore protected records |
| Formats | Responses, Chat Completions, Messages, Gemini and DeepSeek | Same five families |
| Offline first use | Calculator and local document previews | Android has a separate calculator and a rule-based text demo. Both work without a model or account |
| Research | One to three editable angles, optional configured search, local documents, synthesis and source review | One to three editable analyses, optional approved search and synthesis with excerpt review |
| Tools | Local calculation, document and saved note retrieval, calendar, page extraction, search, approved HTTP MCP and media operations | Time, calculator, [permitted note search](note-scope.md#let-the-model-search-during-a-reply), approved HTTP MCP, direct public page reading, eligible DeepSeek search and Fetch, Exa or Tavily search and reading, and Brave Search for temporary chats |
| Service controls | Per-service HTTPS CONNECT, explicit authentication fallback, optional backup key and service routing, counters | Per-service proxy, authenticated CONNECT, explicit authentication fallback, counters and manual model selection |
| Connectors | Multiple static catalogs, local text, Sub2API, Telegram, Slack and unencrypted Matrix | Multiple public or private catalogs, scoped installations, local text and Sub2API |
| [Same-device chat](local-chat.md) | Dedicated loopback connector, local tools, on-device dictation when installed, no external fallback | Direct numeric loopback, local tools and no external fallback. Android requires trusted HTTPS |
| Documents | [Selectable excerpts](attachments.md) from text, PDF, image OCR, Office Open XML, OpenDocument, CSV and RTF previews | UTF-8 file up to 256 KiB with [local selection](attachments.md) and a single native JPEG or PNG attachment |
| Output | Markdown, [interactive tables](reply-appearance.md#work-with-a-reply-table), plain text, structured JSON, share sheets, isolated HTML preview | Markdown, [interactive tables](reply-appearance.md#work-with-a-reply-table), copy and system file export |
| Voice | System recognition when available, recorded and streaming transcription, speech playback, WebSocket duplex adapters and an interruptible turn-by-turn mode | Installed local recognizers and speech engines |
| Images and video | Explicit provider requests and image edits, optional live image or window still where supported | Image input with native re-encoding and metadata removal. No integrated generation panel |
| Devices | Encrypted portable copies plus foreground Apple discovery, verified pairing, selected chats, notes, appearance and live updates | Encrypted portable copies of selected text, notes and basic appearance. No live peer client |
| Automation | App Intents, Shortcuts, Open With, macOS Services, iOS widgets, phase-only Live Activities, local reminders and foreground tools | Android share targets, file and clipboard actions |
| Appearance | Native glass on 26+, older material or solid fallback, custom themes, type and wallpaper | Local adaptive glass styling, accent, type and spacing |
| Launcher icons | iPhone and iPad use the system alternate-icon API when available. Mac retains the primary icon | Android 13+ uses guarded atomic launcher updates where supported. Windows and older Android retain the primary icon |

[Web tool selection](web-routing.md) describes the current controls. Store submissions and earlier downloads keep their original features.

## Intentional boundaries

The public app has no bundled cloud credentials or default inference server. An ordinary model request requires the user to connect a service. The calculator, local reading, settings and saved data are available without a Vey account. A local chat history does not make a hosted model private. A service can process or retain what the user sends.

The app does not run an arbitrary operating-system shell on the model's behalf. The Apple canvas is a web preview with scripts off by default. The app does not distribute a public relay, change VPN settings or provide unrestricted background execution. The first release has no public Internet peer relay, universal Bluetooth file-transfer protocol, continuous screen broadcast, dedicated Pipecat / LiveKit server or embedded full model weights. A system notification does not run a model.

## What was checked

See [portable transfer](transfer.md), [Apple sharing](apple-sharing.md), [Apple integration](apple-integration.md), [Windows and Android checks](../platforms/shared/VERIFICATION.md), [agent experiments](https://github.com/wxen/agents-sdk/blob/main/docs/evaluation.md), [client research](client-research.md) and the [verification record](verification.md). Only claim a feature on a host with an implementation and identify the test conditions. Some service operations are verified using fixtures because paid jobs and private account access require separate live validation.
