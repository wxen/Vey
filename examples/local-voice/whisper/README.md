# Optional local Whisper transcription for a Pipecat bridge

The recognizer runs on the computer hosting the bridge. A phone using a remote bridge still sends speech to that computer. The Whisper hop itself stays on IPv4 loopback. Keep this HTTP service private to the bridge host. Only the authenticated application transport should be reachable from a device.

## Reproduce the local check

Use the three companion files `build_whisper.sh`, `probe_whisper.py` and `test_probe.py` in the same directory. A POSIX shell, Python 3.10 or newer, curl, a C++17 toolchain, CMake, `ps` and `lsof` are required. The tested configuration used Apple Silicon, Apple clang 21, Accelerate, CMake 3.31.10 and Python 3.13.2. No simulator, microphone, real voice recording or paid service is needed.

```sh
# The build target must be a fresh private directory.
sh build_whisper.sh ./local-whisper
python3 -B test_probe.py
python3 -B probe_whisper.py \
  --server ./local-whisper/build/bin/whisper-server \
  --model ./local-whisper/ggml-tiny-q5_1.bin
```

The build fetches a pinned source archive and a pinned multilingual model over HTTPS and verifies their sizes and SHA-256 hashes before use. It compiles only the server target and its dependencies. Nothing is installed into the system. On macOS without an existing CMake, set `PRIVATE_MAC_CMAKE=1` on the build command to extract a checksum-pinned [CMake 3.31.10 wheel](https://pypi.org/project/cmake/3.31.10/#files) inside that directory. Use an absolute path in `CMAKE` to select an existing executable. An offline rebuild can use absolute paths in `WHISPER_ARCHIVE` and `WHISPER_TINY` with a local CMake. Retain the same source and model checks. A regenerated archive with different bytes needs fresh review.

The probe starts one private child, discovers its actual OS-assigned ephemeral port, verifies that its only TCP listener is on `127.0.0.1`, waits for health, and sends one in-memory silent WAV. It verifies JSON, reports timing and memory without transcript text or connection details, and terminates the child on exit. The executable prints the requested port when given `--port 0`. Obtain the assigned one from the child's socket, as the probe does, before connecting. One run makes one transcription request. The separate unit tests use in-memory doubles only.

## Source and model selection

The source is [whisper.cpp v1.9.6](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6) pinned to [commit 96ec4d9823e9d0211944172da35f9f29134af990](https://github.com/ggml-org/whisper.cpp/commit/96ec4d9823e9d0211944172da35f9f29134af990). The downloaded [source archive](https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/96ec4d9823e9d0211944172da35f9f29134af990) was 10,070,481 bytes with observed SHA-256 `4d46e659151f31535b3947e322a58b0c604d3cbe93dfb284294e989a19d25ad7`. The checksum records the bytes used for this build. The release identifier and the GitHub commit provide the upstream version reference.

Both proposed profiles use multilingual files from [ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp/tree/5359861c739e955e79d9a303bcbc70fb988958b1). Use the [model repository's license and notices](https://huggingface.co/ggerganov/whisper.cpp), the [Whisper weight license](https://github.com/openai/whisper#license) and the [whisper.cpp license](https://github.com/ggml-org/whisper.cpp/blob/96ec4d9823e9d0211944172da35f9f29134af990/LICENSE) when preparing a distribution. This procedure downloads the files at setup time. No model or executable is part of the test source.

| Profile | File and upstream pointer | Bytes | SHA-256 |
|---|---|---:|---|
| Performance | [ggml-tiny-q5_1.bin](https://huggingface.co/ggerganov/whisper.cpp/raw/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-tiny-q5_1.bin) | 32,152,673 | `818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7` |
| Quality candidate | [ggml-small-q5_1.bin](https://huggingface.co/ggerganov/whisper.cpp/raw/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-small-q5_1.bin) | 190,085,487 | `ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb` |

Set `WITH_SMALL=1` on the build command to include the optional second model. For an offline build also set `WHISPER_SMALL` to its absolute path. To select it for a probe, change only the `--model` path. The helper accepts either of the two pinned file sizes and verifies the corresponding full SHA-256 before starting the child.

Both downloads were verified against the upstream LFS pointers and both models passed the readiness check. The quality label is a proposed profile. This probe cannot evaluate recognition quality or latency on speech. Those require independent English, Chinese and Japanese recordings with permission. An English-only `.en` model cannot serve those three languages. Select the model at process start. To change tiers, finish or cancel the current request, stop the old child and start a new one with the approved local file. Keep only one loaded model per active bridge unless capacity has been measured.

## Launch and request contract

The tested CPU launch settings were as follows. The probe supplies a fresh private, empty document root, a random hexadecimal route segment and the actual model path. It also sets `VECLIB_MAXIMUM_THREADS=2` for its own child only. Keep stdout and stderr private. The server logs filenames and diagnostic details.

```sh
"$SERVER" --host 127.0.0.1 --port 0 \
  --public "$EMPTY_DIRECTORY" --request-path "/$RUN_SEGMENT" \
  --model "$MODEL" --language auto --threads 2 --processors 1 \
  --best-of 1 --beam-size 1 --no-gpu --no-timestamps
```

With a route segment, prepend it to both paths below. Omit `--request-path` to use the upstream default paths only in a suitably isolated environment. The probe's `--plain-path` option selects those defaults. The [server example](https://github.com/ggml-org/whisper.cpp/blob/96ec4d9823e9d0211944172da35f9f29134af990/examples/server/README.md) and [pinned implementation](https://github.com/ggml-org/whisper.cpp/blob/96ec4d9823e9d0211944172da35f9f29134af990/examples/server/server.cpp#L831-L898) define the contract.

1. Check `GET /health` for HTTP 200 and JSON `{"status":"ok"}`. Keep readiness bounded. The probe allows 20 seconds for child startup.
2. Reject invalid PCM, all-zero data and turns without detected speech in the bridge. Use a voice activity detector before transcription. Trim excess leading and trailing silence. Limit a turn to 30 seconds of signed little-endian 16-bit mono PCM at 16,000 Hz. This is at most 960,000 raw bytes. Wrap the samples in a standard PCM WAV header in memory. The probe deliberately passes its zero fixture through to test server behavior.
3. Send `POST /inference` with `multipart/form-data`, a library-generated boundary, fixed `Content-Length` and the following parts. Use a fixed synthetic filename so no personal path or device name reaches the server logs.

| Part | Value |
|---|---|
| `file` | Binary RIFF/WAV body, filename `turn.wav`, part MIME `audio/wav` |
| `response_format` | `json` |
| `language` | `auto`, or a known language such as `zh`, `en` or `ja` |
| `translate` | `false` |
| `temperature`, `temperature_inc` | `0` for each |
| `no_timestamps` | `true` |
| `token_timestamps` | `false` |

For example, with Python `aiohttp.FormData`, add `form.add_field("file", wav_bytes, filename="turn.wav", content_type="audio/wav")` and add the other parts as text with `form.add_field(name, value)`. An in-memory bytes field permits a fixed body length. Disable environment proxy discovery and redirects, accept only a prevalidated loopback origin and bound the whole request in the bridge. Do not pass arbitrary client-supplied form fields or URLs. The reference probe uses Python's standard-library HTTP client with a fixed numeric address, socket timeouts and no redirect handling.

4. Accept only a completed HTTP 200 JSON object with a string `text` and no error field. Limit response bytes before decoding, for example to 65,536. Trim outer whitespace and preserve meaningful text boundaries. Ignore blank output. A nonempty result alone is insufficient evidence of speech. Do not forward raw error bodies or treat an HTTP failure as transcript text. Some errors return plain text. On cancellation close the HTTP connection, drop any late response and suppress downstream model or speech requests for the cancelled turn.

Use `language=auto` for language detection followed by transcription. The default language is English. The [language-only flag](https://github.com/ggml-org/whisper.cpp/blob/96ec4d9823e9d0211944172da35f9f29134af990/src/whisper.cpp#L7004-L7028) stops after language detection. Avoid `detect_language=true` on the transcription route. In this version `temperature_inc=0` reaches the decoder directly. Leave `--convert` off so PCM WAV bytes are decoded in memory without an external converter.

## Resource and trust boundaries

- The server [serializes inference with a mutex](https://github.com/ggml-org/whisper.cpp/blob/96ec4d9823e9d0211944172da35f9f29134af990/examples/server/server.cpp#L831-L842). Allow one active transcription and bound or reject queued input. More HTTP workers cannot make this model parallel. `--threads 2` controls the compute setting and does not cap the entire process's thread count.
- The build sets `CPPHTTPLIB_PAYLOAD_MAX_LENGTH=1048576`, `CPPHTTPLIB_MULTIPART_FORM_DATA_FILE_MAX_COUNT=16` and `CPPHTTPLIB_THREAD_POOL_COUNT=2`. The [upstream reader](https://github.com/ggml-org/whisper.cpp/blob/96ec4d9823e9d0211944172da35f9f29134af990/examples/server/httplib.h#L4529-L4567) applies the payload limit to fixed-length bodies. Enforce the PCM and response limits in the bridge as well. These settings provide no process-wide memory ceiling. A full 30-second WAV with this probe's form layout would occupy 960,990 bytes on the request body. This is a size calculation only.
- A loopback listener can be reached by other local applications and accounts. The upstream server enables [wildcard CORS](https://github.com/ggml-org/whisper.cpp/blob/96ec4d9823e9d0211944172da35f9f29134af990/examples/server/server.cpp#L743-L745) and exposes a [model-loading route](https://github.com/ggml-org/whisper.cpp/blob/96ec4d9823e9d0211944172da35f9f29134af990/examples/server/server.cpp#L1186-L1240) with no built-in client authentication. Never forward `/load` or the document root through the bridge. A random route reduces accidental access but is visible in local process arguments and provides no account isolation. On a shared or untrusted host, use OS isolation or an embedded recognizer before processing private speech.
- Start the child only when needed. Capture no audio or transcript logs. Shut down on exit, cancellation of the session or an idle policy. The probe requests termination, waits up to three seconds and force-stops only its own child if needed. An HTTP client timeout alone does not guarantee immediate release of native resources.

## Observed one-shot result

One macOS arm64 run on 2026-12-24 sent 16,000 zero-valued samples in a 32,044-byte WAV with a 32,990-byte multipart body. The assigned listener was verified as IPv4 loopback only. Health and inference returned HTTP 200. The JSON `text` string retained **three characters after trimming whitespace despite digital silence**. No transcript value was printed or passed downstream. This is why the bridge must reject silence independently.

Readiness including process launch and socket checks took 729.6 ms. The local request took 297.5 ms. The server child reached a peak resident set of 112,984,064 bytes (107.75 MiB) according to `wait4` and exited with status zero. The source was compiled again from a clean directory with the same transport definitions. The two executable hashes differed, so the reproducibility claim is limited to the build procedure and its inputs. The second build did not receive another inference request.

The small model passed a separate health-only launch. The child showed 285,792 KiB resident at readiness and exited normally. No audio was submitted in that check. This is an idle observation, so it cannot predict the peak during a real utterance.

These measurements cover one synthetic request in the local recognizer and an idle model check. They do not establish real speech accuracy, sustained throughput, the peak at 30 seconds, on-phone performance or end-to-end latency through the WSS bridge.
