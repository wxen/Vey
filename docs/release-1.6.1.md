# Vey 1.6.1

[GitHub releases](https://github.com/wxen/Vey/releases) · [Gitee releases](https://gitee.com/wxever/app/releases) · [Changes](../CHANGELOG.md)

## Choose a download

| Platform | Package | Installation |
| --- | --- | --- |
| Android 8 or later | Vey-1.6.1-14-development.apk | This APK has a development signature. An in-place update requires the same signing identity. Preserve your local data before changing installations. |
| Windows x64 | Vey-1.6.1.0-x64.zip | Extract all files to a folder. Run Vey.exe beside the UI and loader. |
| Windows ARM64 | Vey-1.6.1.0-arm64.zip | Extract the full folder and use the matching ARM64 runtime. |
| iPhone, iPad and Mac | [Source project](../Vey.xcodeproj) | Build Vey for iOS or iPadOS 17 and later, or VeyMac for macOS 14 and later, with your own signing team. |

Both portable Windows builds are unsigned. They require Windows 10 version 2004 or newer and the Microsoft Edge WebView2 runtime. Follow the security policies of your device. These files come without model accounts, service credentials or provisioned store packages.

## Check the download

All three packages were built from [revision d973004f67ae](https://github.com/wxen/Vey/commit/d973004f67aea60c855be6ed0868972444684605). The release tag adds documentation and checksums. Compare a downloaded file with the SHA-256 values below or with the SHA256SUMS.txt asset for this version. On macOS or Linux, run `shasum -a 256 Vey-1.6.1-14-development.apk`. In PowerShell, use `Get-FileHash .\Vey-1.6.1.0-x64.zip -Algorithm SHA256`. A checksum verifies file identity. Verify the source of the download separately.

| File | SHA-256 |
| --- | --- |
| Vey-1.6.1-14-development.apk | `37ea0a7135f4f316c43b709566f4704cd4907969d95c2a5e0621f6d22795c3fc` |
| Vey-1.6.1.0-arm64.zip | `eab7e690ac50389d179acf9154d9ff6162cea8db0e9b731fcbdf88136d356482` |
| Vey-1.6.1.0-x64.zip | `e7b90b2365d5b19ac78d11bff33abe150ea4921a743a3d1d04ed7f8a95cc4503` |

## Use the app

Open **Settings → Services** and connect your own model. The **Tools** control shows which supported functions are available in ordinary chat. To avoid sending a query off the device, disable that operation and review [web routing](web-routing.md). The [privacy policy](../PRIVACY.md) explains how configured services handle requests.

- On Apple devices, use **Test reply** to check whether the selected service can answer, even if its catalog was readable. The sample can incur a charge. [Check a connection or cache reading](chat-diagnostics.md).
- A first request can report a cache write and no reads. Model, endpoint, enabled tools and service retention affect reuse. History caching on eligible Messages connections is a separate choice.
- Public article reads now recognize selected institutional publication identifiers. Private requests and previously disabled automatic access keep their own checks.
- Apple conversations retain number ranges and multiplication signs in Markdown. The transcript stays responsive through keyboard transitions. The renderer spaces out large incoming batches while preserving the first fragment, cancellation and final text.
- Independent research remains optional. On Apple devices, the main model can cite original excerpts even if the independent reports did not mention each source. See [research settings and limits](research-plans.md).

[Platform coverage](platforms.md) · [Verification](verification.md) · [Previous release](release-1.6.md)
