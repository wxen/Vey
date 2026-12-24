# Vey launcher icons

The default Script design is an ivory, single-stroke lowercase v on charcoal. Fold uses a warm white ground. Bloom is a vermilion flower. The [drawing program](../brand/DrawIcon.swift) builds the marks entirely in code. The [brand notice](../brand/NOTICE.md) covers artwork and the drawing program.

| Host | Available behavior |
| --- | --- |
| iPhone and iPad | **Settings → Appearance → App icon** is present only when [UIKit reports support](https://developer.apple.com/documentation/uikit/uiapplication/supportsalternateicons). A request uses [setAlternateIconName](https://developer.apple.com/documentation/uikit/uiapplication/setalternateiconname%28_%3Acompletionhandler%3A%29). The client checks the system value before showing the new selection. iOS can temporarily refuse rapid changes. |
| Android 13 and newer | If the launcher can resolve the packaged aliases and the OS supports [atomic component changes](https://developer.android.com/reference/android/content/pm/PackageManager#setComponentEnabledSettings%28java.util.List%29), choose Script, Fold or Bloom. A launcher can cache icons or restrict changes. |
| macOS, Windows and older Android | Script only. There is no in-app switch. A common APK contains disabled aliases for newer devices. The desktop artifacts omit the alternate icon images. |

Application preferences and chat transfer cannot change another device's launcher icon. The Mac target uses the shared asset catalog. The phone and tablet targets also include the separate PhoneIcons catalog.

## Reproduction on macOS

Run `xcrun swift brand/DrawIcon.swift` from a clean checkout to regenerate the three marks, previews and native assets. Review the diff before committing generated resources. Run `python3 platforms/apple-extensions/Tests/verify-project.py` to check resource membership in the generated project. Host selection requires the actual operating system. [The UI test](../tests/apple-ui/Smoke.swift) reads the current selection after terminating and reopening the app.

On 24 December 2026 UTC, the 1.1.0 iOS build passed three independent changes on an existing iPhone 17 Pro Max simulator and an existing iPad Pro 13-inch M5 simulator running 26.3. Each used a separate boot for Fold, then Bloom, then Script, with one relaunch per selection. The inspected Mac build in the same release exposed only Script but retained unused alternate preview artwork inside its asset catalog. The subsequent split removes those previews from Mac builds. Version 1.2.0 (build 6) repeated all six changes and relaunches on the same two simulators with the new catalogs. The signed universal Mac app and extracted Store package each contained MacIcon and PreviewScript without either alternative. Verify the final package with `xcrun assetutil --info` on its Assets.car. The physical Android 12 phone offered no switch. Alias tests for newer Android versions use framework doubles and still need a compatible device.


Build 7 of 1.3.0 repeated all six selection and relaunch checks on the same two simulators. Each finished on Script. The appearance screen also checks support again on return to the foreground and immediately before a change. The Android API 31 upgrade preserved a single Script entry. A simulation of Android 13+ component state is separate from a device launcher test.
