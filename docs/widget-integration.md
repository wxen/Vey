# Apple widgets and Live Activities

The [WidgetKit extension](../platforms/apple-extensions/Widgets/VeyWidgets.swift) provides Home Screen shortcuts, four Lock Screen shortcuts and a local Live Activity. It supports iOS 17 and later. The public target includes iPhone and iPad. The internal host currently targets iPhone only, and its extension matches that device family. The macOS app uses a no-op activity driver and embeds no extension.

## What appears on the device

| Surface | Behavior |
| --- | --- |
| Small Home Screen widget | Opens a blank draft. The host protects an existing draft, attachment or active request before starting over. |
| Medium Home Screen widget | Opens Vey from the background area. Three separate links lead to a new draft, the voice panel and conversation search. |
| Circular, rectangular and inline Lock Screen widgets | Each preset exposes exactly one action. Choose Open, New chat, Voice chat or Search in the widget gallery. |
| Live Activity | Shows a public phase and a symbol on the Lock Screen. Dynamic Island has expanded, compact and minimal presentations on supported hardware. All activity taps return to Vey. |

[English](../platforms/apple-extensions/Widgets/en.lproj/Localizable.strings), [Simplified Chinese](../platforms/apple-extensions/Widgets/zh-Hans.lproj/Localizable.strings) and [Japanese](../platforms/apple-extensions/Widgets/ja.lproj/Localizable.strings) use matching resource keys. The system chooses the locale for the extension. The app's private language override is not shared with it. The [code-drawn mark](../platforms/apple-extensions/Widgets/ScriptMark.swift) follows the [brand notice](../brand/NOTICE.md).

## Host contract

The shared [action enum](../platforms/apple-extensions/Shared/VeyActivity.swift) accepts only the exact URLs below. It rejects unexpected schemes, query strings, fragments, credentials, ports and paths. The host checks current UI state before navigation. Treat every incoming URL as untrusted. Custom URL schemes do not authenticate another app.

| Action | Public | Internal |
| --- | --- | --- |
| Open | `vey://open` | `vey-internal://open` |
| New draft | `vey://new` | `vey-internal://new` |
| Voice panel | `vey://voice` | `vey-internal://voice` |
| Search | `vey://search` | `vey-internal://search` |

Neither the widget nor the URL handler sends a request, opens a microphone, accepts arbitrary text, creates a service or passes a record identifier. [Apple's deep-link guidance](https://developer.apple.com/documentation/widgetkit/linking-to-specific-app-scenes-from-your-widget-or-live-activity) describes how WidgetKit routes these actions.

[LiveStatus](../platforms/apple/Integrations/LiveStatus.swift) is owned by the app. All entry points run on the main actor. Pass the same in-memory request token to the three per-turn calls.

```swift
LiveStatus.shared.restore()  // Once during host startup.
LiveStatus.shared.start(id: runID, phase: .preparing, privateMode: thread.privateMode)
LiveStatus.shared.update(id: runID, phase: .researching)
LiveStatus.shared.finish(id: runID, phase: .finished)
LiveStatus.shared.reset()    // When the user disables progress or abandons the turn.
```

- The host gates requests on its Lock Screen progress preference. The driver independently checks the system's activity setting. Private conversations, unavailable drivers, declined starts and fast replies produce no new activity.
- The driver waits 1.2 seconds before requesting an activity, so short answers do not flash on the Lock Screen. It coalesces phase changes for 500 ms and ignores repeated deltas and stale request IDs.
- Public phases are `preparing`, `connecting`, `waiting`, `approval`, `researching`, `tools`, `responding`, `media`, `finished`, `stopped` and `failed`. The static attributes are empty. The content state contains only the phase. A request ID stays in the host. No prompts, replies, service names, files, tool arguments, private settings, error strings or credentials enter ActivityKit.
- In ordinary chat, the waiting phase means that a response body arrived before a visible answer. The approval phase means the app needs a decision. Neither carries the text of a prompt or a proposed action. A slower transfer can still stop after its first bytes.
- After 120 seconds without a phase change, the activity asks the user to open the app to check progress. It never estimates a percentage or completion time. A normal completion requests dismissal after five seconds. Cancellation and failure request immediate dismissal. On the next launch, previously orphaned activities are ended.
- No APNs registration, shared container, App Group, background task, timer-based model request or extension network client is needed. Suspending the app can delay local status updates. The system controls visibility and dismissal. See [ActivityKit's lifecycle guide](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities).

## XcodeGen configuration

The relevant sections of [project.yml](../project.yml) are shown below. Merge these settings into the existing target definitions. Keep the host's existing sources, signing configuration and version numbers. Both extensions inherit their host's marketing version and build number. Use distinct matching provisioning profiles for signed builds.

```yaml
targetTemplates:
  Widget:
    type: app-extension
    platform: iOS
    deploymentTarget: "17.0"
    sources:
      - path: platforms/apple-extensions/Widgets
      - path: platforms/apple-extensions/Shared
    settings:
      base:
        PRODUCT_NAME: "$(TARGET_NAME)"
        DISPLAY_TITLE: Vey
        SKIP_INSTALL: YES
        APPLICATION_EXTENSION_API_ONLY: YES
        INFOPLIST_FILE: platforms/apple-extensions/Info.plist
        GENERATE_INFOPLIST_FILE: NO
        SWIFT_OBJC_BRIDGING_HEADER: ""
        TARGETED_DEVICE_FAMILY: "1,2"
targets:
  VeyWidgets:
    templates: [Widget]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: app.wxen.vey.widgets
  VeyInternalWidgets:
    templates: [Widget]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: app.wxen.vey.internal.widgets
        TARGETED_DEVICE_FAMILY: "1"
        DISPLAY_TITLE: Vey Internal
        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) VEY_INTERNAL"
  Vey:
    dependencies:
      - target: VeyWidgets
        embed: true
  VeyInternal:
    dependencies:
      - target: VeyInternalWidgets
        embed: true
```

Include `platforms/apple-extensions/Shared` in the app source template. Keep `LiveStatus.swift` in the host only. Both targets in the internal pair need `VEY_INTERNAL`. The extension's [Info.plist](../platforms/apple-extensions/Info.plist) declares `com.apple.widgetkit-extension`. The [host plist](../platforms/apple/Resources/App.plist) declares [NSSupportsLiveActivities](https://developer.apple.com/documentation/bundleresources/information-property-list/nssupportsliveactivities) and registers `$(URL_SCHEME)` under `CFBundleURLTypes`. Use `vey` for the public app and `vey-internal` for the internal app. Never copy the internal settings resource or app bridging header into an extension. See the [XcodeGen project specification](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md) and [WidgetKit extension guide](https://developer.apple.com/documentation/widgetkit/creating-a-widget-extension).

## Verification and device checks

Run the [isolated checks](../platforms/apple-extensions/Tests/run.sh) from the repository root on a Mac with Xcode installed.

```sh
python3 platforms/apple-extensions/Tests/verify-project.py
platforms/apple-extensions/Tests/run.sh
platforms/apple-extensions/Tests/run.sh --render /tmp/vey-widget-previews
```

On 24 December 2026, the checks linked public and internal extension executables for arm64 iOS and iOS Simulator with deployment target 17.0. The host's ActivityKit code passed strict Swift concurrency type checking. The desktop recording driver verified delayed start, cancellation, denial, private-session suppression, stale IDs, transitions, terminal cleanup and 5,000 repeated updates. Both URI schemes passed the intended-route and malformed-route fixtures. All three localization tables contained the same 20 keys.

The [generated project audit](../platforms/apple-extensions/Tests/verify-project.py) confirmed that each iOS host embeds the matching extension and that the macOS target embeds neither one. It checks extension source membership, language resources, device families, compiler conditions, the absence of the app bridging header, and the absence of extension shell-script phases. The complete Swift host sources passed type checking on a public iOS simulator target, an internal iOS device target and macOS.

The optional renderer produces six SwiftUI content previews covering both appearances and all three locales. These verify layout and translations in isolation. They do not reproduce the system's widget chrome or constitute physical-device screenshots.

For a release, verify the host embeds only the matching `PlugIns/*.appex` and confirm both bundle signatures. On a signed test installation, add each supported family and exercise all four actions from both a cold start and a foreground session. Check a draft with an attachment and a running turn. Confirm that opening voice leaves the microphone off. Compare a private chat, a disabled activity preference, a short response, a long research run, an interrupted run and a disconnected service. Verify Lock Screen redaction, Dynamic Island layout, stale state, dismissal and behavior after relaunch on supported hardware.
