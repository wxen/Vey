# Offline Nova dictation checks

Run `tests/apple-voice/nova/run.sh` from the repository root on a Mac with Xcode. The script runs the macOS 14 fixture with network access disabled and type-checks the same source against the iOS 17 SDK. Both builds use Swift 5 with complete concurrency checking and treat warnings as errors.

The fixture links the production SDK, coordinator, Nova and Flux sources, WAV writer and recording library. It injects synthetic PCM and a scripted transport. The tests use a disposable home and recording directory. No account, microphone, playback or provider request is involved.

## Long holds

The default run queues 55 distinct one-second packets in the synthetic microphone stream. They fit in the relay's 64-packet capacity. The coordinator starts its one-second test deadline without waiting for any socket acknowledgement. The fixture checks each write separately and holds the second one until input stops. This lets the relay drain buffered audio even on a slow runner. Previously the producer waited for each write before feeding the next packet, so a slow run could reach the deadline with audio still outside the input stream.

For the real-time check, run `bash tests/apple-voice/nova/run.sh --long-hold`. This mode uses the normal scripted transport, feeds one packet per second and waits for the production 55-second limit. It still uses only synthetic audio.

Both modes check one input start and stop, elapsed capture time, all 55 packet boundaries and all 1,760,000 PCM bytes in the transport and decoded WAV. No clip or transcript is published while held. Release must publish the clip before sending the single close command.

## Other coverage

- Only `nova-3` and `nova-3-general` on the official root can open the [live endpoint](https://developers.deepgram.com/reference/speech-to-text/listen-streaming). The test checks all four resolved speech locales, the configured proxy, the authentication header, the query parameters and exact PCM bytes.
- [Interim results](https://developers.deepgram.com/docs/understand-endpointing-interim-results) replace a draft. A final result confirms one segment. A pause can end an utterance while the user is still dictating. Replayed segments are ignored and repeated words at distinct timestamps survive.
- A long hold stops capture and allows [KeepAlive](https://developers.deepgram.com/docs/audio-keep-alive) while waiting for release. The coordinator publishes a recoverable WAV before requesting [CloseStream](https://developers.deepgram.com/docs/close-stream). A successful send and the matching terminal Metadata receipt must both arrive. A socket closing without a receipt, a short duration or outstanding provisional words fail the take.
- Forced send failures and network congestion leave every buffered input sample in the WAV. An actual input queue overflow marks the recording incomplete. Tests compare the decoded WAV to the synthetic source bytes and check that a failed receipt leaves a playable recording without inserting a transcript fragment. A shared-relay regression checks Flux framing and its separate manual-turn handshake.
- The fixture interrupts pending permission, connection, finalization and teardown. Repeated cleanup must stop one capture and release one transport without sending another command.

This suite cannot establish real microphone behavior, provider availability, latency or recognition accuracy.
