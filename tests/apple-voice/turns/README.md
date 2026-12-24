# Voice-turn tests

Run `tests/apple-voice/turns/run.sh` on a Mac with Xcode. The target is separate from the existing dictation fixtures and uses a local connector, synthetic settings, inert recognized strings and a playback spy. It never invokes a real capture or speech service.

The tests use the actual Swift settings and chat transport plus the native provider library to verify the outbound JSON shape. The synthetic non-streaming connector examines the request locally. A controllable reply source then delivers partial, late, interrupted, incomplete and failed responses to the coordinator.

Coverage includes empty and invalid credentials, the explicit local endpoint exception, private-mode routing, per-turn review and editing, microphone permissions, early release, stale callbacks, playback interruption, bounded history, text-only mode and clearing data on end. See the [voice integration guide](../../../docs/voice.md).

Pass a positive integer to repeat the isolated executable without rebuilding it. For example, `tests/apple-voice/turns/run.sh 20` runs the asynchronous race checks twenty times.
