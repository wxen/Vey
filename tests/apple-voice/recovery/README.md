# Offline dictation recovery checks

Run the suite from the repository root on macOS with Xcode installed.

```sh
tests/apple-voice/recovery/run.sh --sdks
```

The executable targets macOS 14. The optional `--sdks` pass also type-checks the same files for iOS 17.
Both use Swift 5, complete concurrency checking and warnings as errors. The runner isolates the home directory,
recordings and module cache in a disposable folder. The test executable runs with network access denied.

A synthetic source writes deterministic PCM16 steps and silence through the production dictation take.
File-mode tests encode AAC offline. The tests exercise the real coordinator, library, draft insertion,
gesture decisions, preferences and retry eligibility. They never start an audio device, request permissions,
play audio, read credentials or contact a service.

The checks cover frame progress, stalls, expiration, temporary audio and interruption. They verify that a
playable recording exists before simulated upload, that empty and failed results leave an editable draft
untouched, and that discarded takes leave no files. The source can suspend preparation, stopping, upload or
cleanup to reproduce late events across a chat change. A short injected deadline exercises the 55-second
limit. The tests validate state transitions and saved samples. They cannot assess recognition accuracy,
physical gestures, microphone quality or audio routing.
