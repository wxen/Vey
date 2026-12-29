# Offline Nova dictation checks

Run `tests/apple-voice/nova/run.sh` from the repository root on a Mac with Xcode. The script runs the macOS 14 fixture with network access disabled and type-checks the same source against the iOS 17 SDK. Both builds use Swift 5 with complete concurrency checking and treat warnings as errors.

The fixture links the production SDK, coordinator, Nova and Flux sources, WAV writer and recording library. It injects synthetic PCM and a scripted transport. The tests use a disposable home and recording directory. No account, microphone, playback or provider request is involved.

- Only `nova-3` and `nova-3-general` on the official root can open the [live endpoint](https://developers.deepgram.com/reference/speech-to-text/listen-streaming). The test checks all four resolved speech locales, the configured proxy, the authentication header, the query parameters and exact PCM bytes.
- [Interim results](https://developers.deepgram.com/docs/understand-endpointing-interim-results) replace a draft. A final result confirms one segment. A pause can end an utterance while the user is still dictating. Replayed segments are ignored and repeated words at distinct timestamps survive.
- A long hold stops capture and allows [KeepAlive](https://developers.deepgram.com/docs/audio-keep-alive) while waiting for release. The coordinator publishes a recoverable WAV before requesting [CloseStream](https://developers.deepgram.com/docs/close-stream). A successful send and the matching terminal Metadata receipt must both arrive. A socket closing without a receipt, a short duration or outstanding provisional words fail the take.
- Forced send failures and network congestion leave every buffered input sample in the WAV. An actual input queue overflow marks the recording incomplete. Tests compare the decoded WAV to the synthetic source bytes and check that a failed receipt leaves a playable recording without inserting a transcript fragment. A shared-relay regression checks Flux framing and its separate manual-turn handshake.
- The fixture interrupts pending permission, connection, finalization and teardown. Repeated cleanup must stop one capture and release one transport without sending another command.

This suite cannot establish real microphone behavior, provider availability, latency or recognition accuracy.
