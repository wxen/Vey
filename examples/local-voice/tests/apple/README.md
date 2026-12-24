# Apple voice bridge interoperability

Run this suite on macOS with Xcode, Python 3.11 or newer and OpenSSL or LibreSSL. Activate an environment with the dependencies in `examples/local-voice/requirements.txt`. From this test directory, run the following command.

```sh
python -IB verify.py --ios
```

Omit `--ios` to skip cross-target type checking. Use `--suite bridge` to exercise only the bundled bridge or `--suite fault` to run only the scripted peer. The script always builds the macOS executable from the current checkout. It creates no Xcode project, Apple signing identity or simulator.

## What runs

The executable links the production Swift `LiveCall`, `LiveSocket`, `LiveCodec`, `LiveCaptions`, `ServiceRoute` and `Native` implementations with the vendored C++17 provider. It sends WebSocket text frames to `wss://127.0.0.1:<port>/v1/live/sessions` using the Vey `openai-live` profile. The production client constructs and parses the frames. Neither the URL nor a real credential is supplied by the caller.

The full suite uses two peers.

* **Bridge** starts `examples/local-voice/tests/fixture_host.py` on a temporary port. The bridge executes its real Pipecat pipeline with deterministic gate, recognizer, text model and speech fixtures. It checks rejection of unrelated roots, wrong and missing tokens (HTTP 401), unknown models, one occupied slot (HTTP 429), early hang-up, explicit close acknowledgment and fresh calls. Input uses 25 packets of 960 bytes, five 4,800-byte tap-sized packets and six 4,096-byte packets crossing the half-second threshold. Each completed call must produce two exact caption lines and 4,800 zero bytes. The process must exit cleanly on SIGTERM immediately after the last call.
* **Fault peer** is a separate test-only HTTPS server. It rejects tokens, inspects the complete initial frame and zero-filled input, exercises both close paths, verifies interim caption replacement and interruption handling, and injects a late or missing start, setup cancellation, an early end, 16 non-ready frames, malformed JSON, corrupted Base64, odd PCM length and an in-call error. A different certificate signed by the same temporary root exercises hostname rejection. Authorization denial must prevent any connection.

A manual hang-up can finish the input stream before the best-effort `session.close` message reaches the server. The test records a transport-first close and checks that the slot can be reused. A separate production socket test requires the application-level `session.close` and `session.closed` exchange.

## Isolation and limits

* An injected audio device submits only in-memory zeros and checks returned bytes without rendering them. No microphone, camera, player, model account or paid endpoint is used.
* The process generates a disposable token and temporary certificates inside a private directory. Raw server output, secrets, handshake headers and frame payloads are excluded from test logs. Each Swift case runs in a fresh process.
* Test-only nested type aliases replace the session factory and durable traffic accounting inside `LiveSocket`. The session delegate keeps the original trust policies, restricts trust to one generated root, disables issuer downloads and separately verifies the exact numeric loopback host. It rejects redirects. The [Apple server trust delegate](https://developer.apple.com/documentation/foundation/performing-manual-server-trust-authentication) and [per-trust anchor configuration](https://developer.apple.com/documentation/security/configuring-a-trust) apply only to these tests. No system trust, Keychain or proxy setting changes.
* The application continues to use its normal TLS checks. The test certificate cannot make an installed client trust a development server. A deployed bridge requires a certificate trusted by its actual clients for its configured hostname.
* The iOS option checks compilation for iPhone and iPad device and simulator targets. Hardware audio quality, actual model output and a signed app launch are outside this suite.


## Recorded M4A dictation

The separate short-clip suite uses the same isolated TLS verifier, build environment and bridge dependencies. Run it from this test directory with the following command.

```sh
python -IB verify_dictation.py --ios
```

The fixture encodes one second of zero samples with macOS `afconvert` as 24 kHz mono AAC in an M4A container. The native executable checks `GET /v1/models` using the C++ listing and parsing operations. It then calls the production `MediaEngine.transcribe` and `Wire.data` implementations. The Deepgram provider builds the `Token` authorization header and the request to `/v1/listen` for the `whisper-local` alias. Configure this profile with the HTTPS origin alone because the provider adds the versioned path.

To test these implementations without installing a root certificate, the test builder appends two extensions to a scratch copy of `Wire.swift`. One keeps traffic accounting in memory. The other attaches the test verifier to the file-private response delegate. The production source file remains untouched.

The production HTTPS handler and Core Audio decoder must deliver exactly 32,000 zero bytes of signed 16 kHz mono PCM to the deterministic callback. The Swift client must recover the fixture transcript. A second request must return HTTP 429 during an in-progress recognition. Cancelling the original Swift task must cancel the blocked server operation and permit another recording. Other checks cover invalid certificates, bad authorization, incorrect model selection, invalid and oversized containers, empty results, and recognition errors.

The final case starts the real `--dictation-only` command with a disposable local HTTP listener in place of Whisper. The silent clip must return HTTP 422 without making any recognition request. This verifies transport, decoding, cancellation and silence handling. No speech is recorded, played or transcribed by a model.
