# Apple voice boundary tests

The synthetic suite also checks local reading, stop before preparation, a hidden label with no words, automatic cancellation, and fallback to the complete reply. A multi-scalar emoji falls exactly at the original 8,000-character speech service cutoff. The test checks the exact source at that boundary and excludes the local-only notice. No real audio is played.

Run these checks from the Vey root on macOS with Xcode installed. The first command builds and runs the synthetic macOS suite five times. Omit the final argument for one run. The second command type-checks the iOS device target shared by iPhone and iPad. Neither command launches an app, simulator or device.

```sh
bash tests/apple-voice/boundary/run.sh macos 5
bash tests/apple-voice/boundary/run.sh ios
```

Both builds use Swift 5 language mode, complete concurrency checking and warnings as errors. Each target first checks the production voice, media, settings and transport sources against a small in-memory app host. A second pass compiles the test bindings. Only the macOS test binary executes, with network access denied by a process sandbox. Temporary compiler files, preferences and the executable stay in a disposable folder.

The checks cover the following behavior.

* A derived local chat scope has no remote dictation, speech or live route. A missing or replaced device-only target stays closed. The source preferences retain the separately configured online services.
* Starting local dictation despite a remote preset selects the on-device quality or performance path. Failed recognition discards tentative text. Revocation invalidates a queued press, held transcript and pending transcription. An old callback cannot change a newer draft.
* Tapping an active reply stops manual or automatic reading, including before dispatch. Different replies with identical text replace one another by ID.
* Late failures cannot interrupt a replacement or start local fallback. Cancellation, unavailable voices and microphone takeover clear the active reply. Disabling automatic reading preserves manual playback. Installed-voice matching rejects a different language and a non-Apple identifier.
* A local conversation or manually selected local chat model rejects remote voice-turn input and playback. A delayed answer cannot restore a conversation after revocation.
* Revoking an opening or active live call cancels the channel and clears the previous captions. A cancelled start cannot open a channel.

The test aliases are confined to this target. One source double represents file, streaming and on-device input. A single reader probe covers both service synthesis and unavailable local voices. Live audio and transport use the existing production injection points. No microphone access, audio rendering, real accounts, Keychain lookup, screen or camera capture is needed. The checks exercise cancellation and route decisions without asserting that a particular locale or system voice is installed. The sibling [dictation checks](../README.md) cover the real Flux parser and the [turn checks](../turns/README.md) cover the conversation loop.
