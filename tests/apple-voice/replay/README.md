# Offline recording replay checks

Run from the client root with Xcode installed.

```sh
bash tests/apple-voice/replay/run.sh macosx
bash tests/apple-voice/replay/run.sh iphoneos
```

Both targets type-check the SwiftUI sheet and system API bindings with complete concurrency checking and warnings treated as errors. The iOS pass also type-checks the test bindings. The macOS pass runs the tests in a process sandbox with networking denied. Its scratch folder contains temporary preferences and a recording library of synthetic silent WAV files.

The tests use the production recording library, media request builder, parser, service selection and voice boundary. Type aliases replace the player, permission and recognition callbacks, and transport. The session fixture supplies synthetic service and proxy references in memory. The checks never request system permissions, access the clipboard, play sound or contact a service.

The cases cover private and device-only access, missing or changed services, Flux, language selection, timeouts, pause and resume, repeated actions, failed uploads, late callbacks, expiration, cancellation, editable results and explicit draft acceptance. Device-specific audio routing, actual recognition quality and interactive sheet layout still need testing on Apple hardware.
