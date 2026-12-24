# Apple media checks

Run `tests/apple-media/run.sh` on macOS with Xcode installed. The script links the actual C++ provider adapters and Swift bridge, uses a temporary build directory and removes it when finished. It needs no service credentials, network, microphone permission, camera access or simulator.

The test replaces HTTP, WebSocket and audio devices with local fixtures. It checks the request and response formats, origin restrictions, JSON media handling, polling backoff, one submission per video job, protected credential placement, microphone permission gating, full-duplex event flow, provisional caption replacement, interruption, reconnection and cancellation. MP3 and MP4 samples contain only inert container markers. This is not a playback, encoding quality, or hardware test.

Before shipping a media integration, exercise the following with explicit user input on a real device.

* Confirm the recording indicator appears only after the service accepts the session. End a call during the permission prompt and after playback starts.
* Change the audio route and interrupt the app during a call. The audio graph should stop without continuing to transmit. Retry on the new route.
* Check echo cancellation, latency and clipping with the built-in microphone and a headset. Verify playback at both supported input rates.
* Test the selected account's media permissions, generation limits, output formats and billing. Request provider-hosted video only after the user has opted in.
* Verify large downloads, quota responses, timeouts, interrupted video jobs and cancellation. Confirm the client never forwards authorization headers to a different origin.

The image-sharing checks use an embedded one-pixel fixture and a mock WebSocket. They cover stale session rejection, permission boundaries, disallowing images on an audio-only route, JPEG bounds, a one-frame-per-second ceiling and ticket invalidation on reconnect. They call only the sizing function of the window picker and never request screen capture.
