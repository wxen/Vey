# Notices

The project license is [MIT](LICENSE). The Vey marks and drawing program are reserved under the [brand notice](brand/NOTICE.md). The vendored SDK and parser licenses apply to their own files.

- [nlohmann/json 3.12.0](https://github.com/nlohmann/json/tree/v3.12.0), [MIT notice](vendor/nlohmann/LICENSE.MIT)
- [agents-sdk](vendor/agents-sdk/LICENSE), [ai-providers-sdk](vendor/ai-providers-sdk/LICENSE), [mcp-tools-sdk](vendor/mcp-tools-sdk/LICENSE), [im-gateway-sdk](vendor/im-gateway-sdk/LICENSE) and [app-ui-sdk](vendor/app-ui-sdk/LICENSE), each MIT. See the [pinned revisions and checksums](vendor/sources.json).
- The bundled catalog validator uses a table of Unicode 15.1 character categories and spacing boundaries. See the [Unicode License v3](platforms/shared/native/Unicode.txt). An [offline copy of the notices](platforms/apple/Resources/Notices.txt) is included in each Apple app.
- SQLite is supplied by the system on Apple devices. See [SQLite licensing](https://sqlite.org/copyright.html). System frameworks and speech components remain subject to the relevant platform terms.
- The Windows build links libcurl and ships a WebView2 loader. The Windows package contains the exact third-party notices. The Android build uses the NDK runtime. See the [platform notices](platforms/shared/VERIFICATION.md#third-party-and-brand-rights).

The Sub2API connector speaks a public service protocol. It does not bundle the Sub2API server. References in design and research notes are provided for verification.

## Optional Android transcription

The [optional Android APK](platforms/android/whisper/README.md) links [whisper.cpp and ggml](https://github.com/ggml-org/whisper.cpp/tree/96ec4d9823e9d0211944172da35f9f29134af990) and includes [OpenAI Whisper](https://github.com/openai/whisper#license) tiny [converted to GGML q5_1](https://huggingface.co/ggerganov/whisper.cpp/tree/5359861c739e955e79d9a303bcbc70fb988958b1). That APK includes the MIT notices in `assets/notices/whisper.txt`. The default APK and Play bundle omit this engine and model.

## Optional local voice companion

The optional [voice integration](examples/local-voice/README.md) does not bundle services or model weights in Vey. Its operator-installed dependencies include [Pipecat](https://github.com/pipecat-ai/pipecat), [ONNX Runtime](https://github.com/microsoft/onnxruntime) and [whisper.cpp](https://github.com/ggml-org/whisper.cpp). Keep the upstream license notices when distributing their binaries or models. The [speech measurements](examples/local-voice/measurements/README.md) attribute the CC BY 4.0 FLEURS data and describe the transformations applied.

## Optional local text service

The [Mac text example](examples/local-text/README.md) downloads a separately licensed [llama.cpp release](https://github.com/ggml-org/llama.cpp/tree/7b923e60af99239b876f33c192b736623ab573cf) and [Qwen3 0.6B weights](https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/tree/23749fefcc72300e3a2ad315e1317431b06b590a) only when an operator starts a build. Their original licenses, including the model's [Apache 2.0 terms](https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/blob/23749fefcc72300e3a2ad315e1317431b06b590a/LICENSE), remain applicable. The Python environment uses [aiohttp](https://github.com/aio-libs/aiohttp) with its own dependencies. The published source checkout and standard Vey packages omit the text model weights and inference engine binary.
