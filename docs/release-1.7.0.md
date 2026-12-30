# Vey 1.7.0 Preview

[GitHub releases](https://github.com/wxen/Vey/releases) · [Gitee releases](https://gitee.com/wxever/app/releases) · [Changes](../CHANGELOG.md)

## Choose a download

| Device | Package | Use it for |
| --- | --- | --- |
| Android 8 or later | Vey-1.7.0-20-development.apk | System dictation. The recognizer returns text only. Use the separate recording control if you want to keep audio. |
| Android 8 or later | Vey-1.7.0-20-whisper-development.apk | [On-device dictation and retry](../platforms/android/whisper/README.md). This larger APK includes Whisper tiny. |
| Windows x64 | Vey-1.7.0.0-x64.zip | A portable copy for a 64-bit Intel or AMD PC. |
| Windows ARM64 | Vey-1.7.0.0-arm64.zip | A portable copy for an ARM64 PC. |
| iPhone, iPad or Mac | [Source project](../Vey.xcodeproj) | Build the Vey target for iOS or iPadOS 17 and later, or VeyMac for macOS 14 and later, using your signing team. |

Both APKs share one application ID and development signing identity. Choose one on a device. An in-place update requires the same signing identity. Google Play uses a different signature. Keep a Play installation on its own update path. Uninstalling an app can erase local conversations and saved audio.

The portable Windows builds are unsigned and require Windows 10 version 2004 or later and the WebView2 runtime. Extract the full ZIP to its own folder and keep the UI and loader beside Vey.exe. Follow your device’s installation policy. This preview passed the Windows build and automated checks. It has not been exercised on a physical Windows PC.

## Try the update

1. **Recover a dictation.** In a regular chat, save a recording and play it back. On a supported route you can transcribe again, check the words and insert the text into your draft. Closing the shortcut leaves a saved recording in the library. Choose a cleanup period to change the default of keeping recordings until you delete them. [Voice controls and exceptions](voice.md)
2. **Check the sources behind an answer.** Ordinary chat can use the web tools enabled for your model. Open a cited link and check what the original source supports. A search excerpt can be incomplete. Reply details distinguish search results from pages actually read. [Search and reading](web-routing.md)
3. **Skip a web lookup for one question.** Include “Do not use the web” in the question to omit the built-in search and page reader this turn. The model still receives the question. Use tool settings for a lasting rule and check separate connectors. [Tool selection](chat-runtime.md)
4. **Keep one note out of a chat.** Open the notes attached to a reply and choose **Don’t use in this chat**. You can restore that note later. Older messages can still contain information from it. [Note scope](note-scope.md)

## Check the download

All four packages were built from [revision 5e8c60dc2823](https://github.com/wxen/Vey/commit/5e8c60dc282303b11ba932fb7a577b28909ffb5a). The tag adds documentation and checksums. These files contain no model accounts, service keys or internal presets. Connect a compatible service under **Settings → Services**. Providers can charge for requests.

Compare the file with SHA256SUMS.txt in the release. In PowerShell use `Get-FileHash .\Vey-1.7.0.0-x64.zip -Algorithm SHA256`. On macOS and Linux use `shasum -a 256 Vey-1.7.0-20-development.apk`. Check the origin of the download separately.

| File | SHA-256 |
| --- | --- |
| Vey-1.7.0-20-development.apk | `1bc3a2b7496406d4a0d4e7cd1eee99b8ca24e8f5627aa774a71fcbf426237e1d` |
| Vey-1.7.0-20-whisper-development.apk | `651456dd382bd6d17241f36dd43d176b25896f0dbb7036ec4ed0bcffe99e0266` |
| Vey-1.7.0.0-arm64.zip | `70a2ce82d4e98cc5f97bd7e878f8dddc5f0165b665b519f4bd064be969f9492b` |
| Vey-1.7.0.0-x64.zip | `18393539a2a385d9125bdd5db498db0175151e5d2a36ddb4fc433d7ccb3ec1f0` |

The optional Android build includes the [Whisper and ggml notices](../THIRD_PARTY.md#optional-android-transcription). The model can mishear names, numbers and language changes. Listen back before using a transcript.

[Privacy](../PRIVACY.md) · [Support](../SUPPORT.md) · [Platform coverage](platforms.md) · [Verification](verification.md) · [Previous release](release-1.6.1.md)
