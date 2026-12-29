# Local voice for Vey

This optional companion runs on a computer you control. It offers a recorded-clip recognizer and a Pipecat voice pipeline. The Vey 1.1.0 Apple client already understands the two wire formats. No model, server binary or provider credential is embedded in the public app. Vey's built-in on-device dictation and voice turns work independently of this directory.

| Need | Entry point | Service in Vey | Processing |
| --- | --- | --- | --- |
| Dictate into the Mac on this machine | [Mac foreground launcher](local_dictation.py) | Transcription → Deepgram | M4A recognition on IPv4 loopback |
| Dictate into an iPhone, iPad or another Mac | `python -m vey_voice --dictation-only` | Transcription → Deepgram | HTTPS to your Mac, then a local recognizer |
| Use a voice model assembled from local services | `python -m vey_voice` | Live voice → GPT Live | WSS to the bridge, then loopback Whisper, chat and synthesis services |

The format names identify compatible adapters. These examples do not call a commercial speech service. Enter the address of your own instance and its dedicated access token. A remote phone still sends audio to the computer running the service. On-device speech is the right choice when no audio should leave that phone.

## Install on the computer running the bridge

The commands below run from `examples/local-voice`. The tested host was an arm64 Mac with Python 3.13. The local recognition launcher and M4A adapter use macOS Core Audio. The audio-only WSS process can run on another host with compatible Python wheels, a trusted certificate and the three local endpoints. The app never runs these setup commands.

```sh
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python -m pip check
mkdir -p build
xcrun clang++ -std=c++17 -O2 -Wall -Wextra -Werror -framework AudioToolbox \
  native/decode-m4a.cpp -o build/decode-m4a
WITH_SMALL=1 sh whisper/build_whisper.sh "$PWD/local-whisper"
```

The build uses CMake and fetches a pinned [whisper.cpp](https://github.com/ggml-org/whisper.cpp) archive and verified weights. The [recognizer guide](whisper/README.md) covers supplying already downloaded files, an isolated CMake option and attribution. Omit `WITH_SMALL=1` to download only Tiny. Never commit a binary, weight file, certificate, key or audio fixture to a public repository.

## Dictate on one Mac

```sh
python -IB local_dictation.py \
  --server local-whisper/build/bin/whisper-server \
  --model local-whisper/ggml-small-q5_1.bin \
  --decoder build/decode-m4a --language auto
```

Choose `ggml-tiny-q5_1.bin` for a lower memory footprint. Explicit languages are `zh`, `en` and `ja`. The [recognition measurements](measurements/README.md) show the speed and error trade-offs. The single-machine launcher starts one recognizer in a fresh directory. It checks that the native service is listening on IPv4 loopback and discovers its short-lived address. It exposes a separate authenticated, loopback-only API to Vey. No TLS certificate is needed in this mode. Never publish or forward this cleartext listener.

1. In Vey, add **Transcription → Deepgram**, use the API root `http://127.0.0.1:19647`, and enter `whisper-local` as the model. Leave the proxy blank. Read the dedicated token from the private file named by the launcher, normally `~/.config/vey-voice/access.key`. It is created with owner-only permissions in a private directory. Do not place it in the URL.
2. Use **Check connection** to confirm the model name. Under **Voice and input**, choose the configured transcription service. Review the recognized text before sending.
3. Keep the terminal open while using it. Control-C stops both processes. There is no background installation. This profile accepts one AAC recording at a time, up to 60 seconds of decoded audio and 2 MiB of encoded data. Rebuild the native decoder above when upgrading from a 30-second version. The existing Whisper server and models need no change. A silent or unrecognized recording returns HTTP 422. A second concurrent clip is rejected with HTTP 429.

The Mac launcher can process a full 55-second Apple dictation in one upload. Clips up to 30 seconds follow the original single-window path. For longer clips the launcher first shortens digital silence beyond 400 ms in a working copy. Quiet speech stays intact. If the remaining audio still exceeds 30 seconds, it chooses a quiet point near the middle. A nearly full minute with no quiet midpoint can require three windows. They run in order in the same local worker. No window overlaps another. The child server keeps its 1 MiB request limit. The full request, including decoding and all recognition windows, still has a 50-second deadline.

If any window returns no text, the whole recording returns HTTP 422. A recognizer error or timeout fails the request. Vey never substitutes a successful prefix for a failed later window. Recognition itself can still mishear words or miss phrases even on success. Check the end before sending. With the recording library enabled, the original audio remains available to review and retry.

The authentication scheme is the token format used by the existing transcription adapter. A caller must match the loopback host and port. The service rejects browser-origin requests. Use a trusted personal computer. The upstream whisper.cpp server does not provide its own access control. Its random local path reduces accidental discovery but is no substitute for process isolation. See [local trust and resource limits](whisper/README.md).

## Optional Simplified Chinese on macOS

Use this only when you want Mandarin recognition with output rendered in Simplified Chinese. Build the small local converter from the reviewed source. Do not load a library supplied by an endpoint.

```sh
xcrun clang++ -dynamiclib -fobjc-arc -O2 -std=c++17 -fvisibility=hidden \
  -framework Foundation native/simplified.mm -o build/libVeySimplified.dylib
chmod 700 build/libVeySimplified.dylib
python -IB local_dictation.py \
  --server local-whisper/build/bin/whisper-server \
  --model local-whisper/ggml-small-q5_1.bin \
  --decoder build/decode-m4a --language zh-Hans \
  --script-converter build/libVeySimplified.dylib
```

The same-machine launcher passes Chinese to Whisper, then applies Apple's [Foundation string transform](https://developer.apple.com/documentation/foundation/nsstring/applyingtransform%28_%3Areverse%3A%29). A different script can change proper names or technical terms. Check the draft before sending. If the output changed, the first API alternative contains the displayed version and the second contains the original. Vey shows the first alternative only. Neither is kept by the helper once the response has been served. Select plain `zh` for unconverted Chinese, or use `auto`, `en` or `ja`. The `zh-Hant` alias requests Chinese without rewriting the recognizer's output. It does not force a particular script.

[Paired Mandarin measurements](measurements/zh-hans/README.md) compare raw and converted scores separately. Run `python -IB tests/test_script_display.py` for locale checks and local response tests. On macOS it also compiles and exercises the conversion library.

## Optional LAN service

This is an explicit operator configuration. Use a certificate and private key for the hostname that the receiving device already trusts. Never disable certificate verification or use test trust anchors as a production setup. Bind to one private address on a trusted network. Public addresses and unrestricted wildcard listeners are rejected. Set a high-entropy 32–128 character base64url `VEY_BRIDGE_TOKEN` in the launching process through a protected environment. Use a different secret for each process and each upstream. The bridge does not read provider credentials from the app.

Run a local whisper.cpp server using [the documented settings](whisper/README.md). Set `VEY_WHISPER_URL` to its exact loopback inference URL, including any route prefix. To share recorded dictation from this Mac, set `VOICE_LAN_IP`, `VOICE_CERT` and `VOICE_KEY` for the listener and run the following.

```sh
python -m vey_voice --dictation-only --decoder build/decode-m4a \
  --host "$VOICE_LAN_IP" --port 9444 --cert "$VOICE_CERT" --key "$VOICE_KEY"
```

On the client select the Deepgram recording adapter, model `whisper-local`, the dedicated credential and the HTTPS origin including port 9444. Do not add a path. The HTTPS recording profile keeps its 30-second limit. It does not implement live transcription with Flux.

For conversational voice, supply a local chat service and a local PCM speech service as well. Use the alias `vey-local` in Vey. Upstream model and voice IDs are set by the operator at launch, so a client cannot select arbitrary processes or endpoints.

```sh
python -m vey_voice --host "$VOICE_LAN_IP" --port 9443 \
  --cert "$VOICE_CERT" --key "$VOICE_KEY" \
  --model "$CHAT_MODEL" --speech-model "$SPEECH_MODEL" --voice "$VOICE_NAME"
```

In **Live voice**, choose the GPT Live format and enter the HTTPS address ending in `:9443/v1`. Supply the alias and dedicated token. **Check connection** verifies the bridge identity and model listing. It does not synthesize speech or validate every downstream model. Start a call from **Voice chat**. Speak naturally and leave a brief pause at the end of a turn.

| Launch variable | Local default | Required behavior |
| --- | --- | --- |
| `VEY_WHISPER_URL` | `http://127.0.0.1:8080/inference` | whisper.cpp multipart, WAV in and JSON text out |
| `VEY_CHAT_URL` | `http://127.0.0.1:8081/v1/chat/completions` | Completed non-streaming Chat Completions responses, e.g. a compatible [llama.cpp server](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) |
| `VEY_SPEECH_URL` | `http://127.0.0.1:8082/v1/audio/speech` | A PCM-compatible endpoint such as an appropriately configured [Kokoro FastAPI](https://github.com/remsky/Kokoro-FastAPI) instance. Return raw little-endian signed 16-bit mono at 24 kHz, no RIFF header |

The three corresponding `_TOKEN` variables optionally supply separate bearer credentials. Local adapters require a loopback IP literal, explicit port and absolute path. They ignore environment proxy settings and reject redirects. They cannot configure how an independently installed upstream processes data or whether it contacts external services.

## What runs and what stays private

[Pipecat](https://docs.pipecat.ai/pipecat/learn/pipeline) processes one detected speech segment per worker. The bridge resamples microphone input from 24 kHz to 16 kHz and applies Silero voice activity detection. The processor sequence is recognition, chat, synthesis and paced delivery. Concurrent microphone input can interrupt a reply. This fallback is turn-based, audio-only and does not implement video calls or simultaneous semantic speech generation. For native duplex models, use Vey's direct adapters.

Anonymous pipes carry M4A bytes to the fixed Core Audio decoder and back as PCM. The bridge does not write audio or captions to disk. The app can create a temporary recording while capturing a file-based turn. Session history in the bridge is limited to six completed pairs or 32 KiB, cleared at disconnect. Incoming audio is time-bounded. Output is sent in at most 100 ms blocks. A failed, interrupted or incomplete answer never becomes a completed history entry. Errors do not return raw upstream bodies or credentials. The conversation route accepts one active call, allows one short redial wait and ends a connection after one hour.

The bridge sets `ORT_DISABLE_TELEMETRY=1` before importing the packaged ONNX Runtime and disables Pipecat metrics, tracing and debug payload logs. [Microsoft documents the initialization requirement](https://github.com/microsoft/onnxruntime/blob/v1.32.0/docs/Privacy.md#disabling-telemetry). The isolated startup test inspects only newly created temporary profiles. It does not constitute a network audit of native dependencies. Operators should verify all installed engines, network policies and logs.

## Verification

```sh
python -B whisper/test_probe.py
python -IB tests/test_bridge.py
python -IB tests/test_cancel_io.py
python -IB tests/test_script_display.py
python -IB tests/test_local_recording.py
python -IB tests/test_privacy.py
python -IB tests/apple/verify.py --ios
python -IB tests/apple/verify_dictation.py --ios
python -B measurements/summary.py
```

The [Apple suites](tests/apple/README.md) use production codecs and isolated, test-only TLS anchors, with no microphone or playback. Live tests cover 19 fault cases, 10 actual bridge fixture sessions and clean shutdown. Recorded tests cover 16 cases including cancellation, malformed data, authentication, duplicate work and the silence guard. Public speech was separately tested against real Whisper. The end-to-end smoke check used local, deterministic chat and synthesis substitutes. No live third-party TTS quality, native phone microphone, acoustic echo cancellation or large-scale concurrency claim follows from those checks.

The integration source is MIT licensed. Pipecat, ONNX Runtime, the upstream engine, models and datasets have their own licenses. This example does not redistribute their code or recordings.
