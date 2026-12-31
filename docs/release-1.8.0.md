# Vey 1.8.0 Preview

[GitHub releases](https://github.com/wxen/Vey/releases) · [Gitee releases](https://gitee.com/wxever/app/releases) · [Changes](../CHANGELOG.md)

## Choose a download

| Device | Package | Use it for |
| --- | --- | --- |
| Android 8 or later | Vey-1.8.0-23-development.apk | System dictation. The recognizer returns text only. Use the separate recording control if you want to keep audio. |
| Android 8 or later | Vey-1.8.0-23-whisper-development.apk | [On-device dictation and retry](../platforms/android/whisper/README.md). This larger APK includes Whisper tiny. |
| Windows x64 | Vey-1.8.0.0-x64.zip | A portable copy for a 64-bit Intel or AMD PC. |
| Windows ARM64 | Vey-1.8.0.0-arm64.zip | A portable copy for an ARM64 PC. |
| iPhone, iPad or Mac | [Source project](../Vey.xcodeproj) | Build the Vey target for iOS or iPadOS 17 and later, or VeyMac for macOS 14 and later, using your signing team. |

Both APKs share one application ID and development signing identity. Choose one on a device. An in-place update requires the same signing identity. Google Play uses a different signature. Keep a Play installation on its own update path. Uninstalling an app can erase local conversations and saved audio.

The portable Windows builds are unsigned and require Windows 10 version 2004 or later and the WebView2 runtime. Extract the full ZIP to its own folder and keep the UI and loader beside Vey.exe. Follow your device’s installation policy. This preview passed the Windows build and automated checks. It has not been exercised on a physical Windows PC.

## Try it

1. **Choose what to send.** Open an [attached text preview](attachments.md), find a phrase and select the passage, including any conditions that affect your question. Choose **Use selection**. Review it before sending.
2. **Compare alternatives.** Open a [table](reply-appearance.md#work-with-a-reply-table) in an answer. Filter visible rows, order a price column and restore the original order. The conversation keeps the original text.
3. **Check the evidence.** Open [Web sources](reply-sources.md) under an eligible answer. Look for a matching page or excerpt and distinguish it from a search result. Other addresses supplied to the model have a separate section.
4. **Return to a draft.** Switch between saved ordinary chats on Android or Windows. An eligible draft is available in memory for the rest of that session. Save important text before quitting.

Vey uses the models and network routes you configure. On Android and Windows the existing [answer-from-search option](web-routing.md#answer-from-search-results-if-reading-fails) now covers an eligible 404 from the official DeepSeek Fetch service. When enabled, it can cost one additional model request. The answer carries a notice when only search excerpts were available.

## Check the download

The four downloads were built from [revision 7bbba5b69747](https://github.com/wxen/Vey/commit/7bbba5b69747fbc9b7c38c88f94688e74b4022ee). The release tag adds these checksums and updates two attachment controls in the test harness. All application sources and packaged resources match the build revision.

Compare the file with SHA256SUMS.txt in the release. In PowerShell use `Get-FileHash .\Vey-1.8.0.0-x64.zip -Algorithm SHA256`. On macOS and Linux use `shasum -a 256 Vey-1.8.0-23-development.apk`. Check the origin of the download separately.

| File | SHA-256 |
| --- | --- |
| Vey-1.8.0-23-development.apk | `bc52db734225e23e3e7dcb341221736b67683898aa92677f92dfa2db22ef28dc` |
| Vey-1.8.0-23-whisper-development.apk | `eadd91f16312696f1cf415cced8ae856db6ef00871e81fb4110bfd60c964de59` |
| Vey-1.8.0.0-arm64.zip | `25df5ddf2779d9637cc9d395b794c07dc3416ce3a96f7fa086f6902fce2a8834` |
| Vey-1.8.0.0-x64.zip | `d4042aa43c1b1bca0569848445fb64206ebdebe064cc5ed75aba922809b31134` |

The optional Android build includes the [Whisper and ggml notices](../THIRD_PARTY.md#optional-android-transcription). The model can mishear names, numbers and language changes. Listen back before using a transcript.

[Privacy](../PRIVACY.md) · [Support](../SUPPORT.md) · [Platform coverage](platforms.md) · [Verification](verification.md) · [Previous release](release-1.7.0.md)
