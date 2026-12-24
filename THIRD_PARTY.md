# Notices

The project license is [MIT](LICENSE). The Vey marks and drawing program are reserved under the [brand notice](brand/NOTICE.md). The vendored SDK and parser licenses apply to their own files.

- [nlohmann/json 3.12.0](https://github.com/nlohmann/json/tree/v3.12.0), [MIT notice](vendor/nlohmann/LICENSE.MIT)
- [agents-sdk](vendor/agents-sdk/LICENSE), [ai-providers-sdk](vendor/ai-providers-sdk/LICENSE), [mcp-tools-sdk](vendor/mcp-tools-sdk/LICENSE), [im-gateway-sdk](vendor/im-gateway-sdk/LICENSE) and [app-ui-sdk](vendor/app-ui-sdk/LICENSE), each MIT. See the [pinned revisions and checksums](vendor/sources.json).
- SQLite is supplied by the system on Apple devices. See [SQLite licensing](https://sqlite.org/copyright.html). System frameworks and speech components remain subject to the relevant platform terms.
- The Windows build links libcurl and ships a WebView2 loader. The Windows package contains the exact third-party notices. The Android build uses the NDK runtime. See the [platform notices](platforms/shared/VERIFICATION.md#third-party-and-brand-rights).

The Sub2API connector speaks a public service protocol. It does not bundle the Sub2API server. References in design and research notes are provided for verification.

## Optional local voice companion

The optional [voice integration](examples/local-voice/README.md) does not bundle services or model weights in Vey. Its operator-installed dependencies include [Pipecat](https://github.com/pipecat-ai/pipecat), [ONNX Runtime](https://github.com/microsoft/onnxruntime) and [whisper.cpp](https://github.com/ggml-org/whisper.cpp). Keep the upstream license notices when distributing their binaries or models. The [speech measurements](examples/local-voice/measurements/README.md) attribute the CC BY 4.0 FLEURS data and describe the transformations applied.
