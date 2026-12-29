# Local dictation archive checks

From the repository root on macOS with Xcode installed, run `tests/apple-voice/archive/run.sh`.
Add `--sdks` to type-check the library for iOS 17 and the installed iOS and macOS SDK versions.
The executable targets macOS 14 using Swift 5, complete concurrency checking and warnings as errors.

AVFoundation writes a synthetic PCM signal to WAV and AAC M4A files in a disposable test directory.
The checks use an explicit library root. They do not use the app's data, a microphone, playback,
speech recognition, an account or a network connection.

The fixtures check stable recording URLs, duplicate finalization, playable partial takes,
metadata fields, backup exclusion, permissions, date ordering, strict expiration and notifications.
They also check interrupted publication of AAC and PCM, repeated launches, temporary-session isolation,
cleanup of unaccepted reservations, missing or replaced files, unsupported
containers, size limits, malformed metadata, unrelated files, links and directory substitution.
Additional checks cancel a list operation, overlap a refresh with a deletion, and run two cleanups
together. An independent temporary take stays out of the list throughout.

The iOS checks compile the file-protection code. Runtime protection while a physical device is
locked is outside this offline suite.
