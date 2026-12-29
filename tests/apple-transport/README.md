# Apple chat transport checks

Run from a checkout with the vendored SDKs, Xcode command line tools and Python 3.12+.

```sh
python3 -B tests/apple-transport/run.py
```

The local stream checks distinguish headers from data without text. They verify that the first useful content keeps its indentation and that a control-only body does not count as text in either the streamed or the JSON path. A real proposal without text remains eligible. See the Apple research mode checks for display pacing, code copying and SQLite readback.

The usage checks distinguish the official OpenAI and DeepSeek roots, the bundled local text sample on its default address and custom endpoints. An arbitrary loopback URL, changed port or different local model must not inherit the sample's streaming options. An actual zero, an absent report and a trailing usage event have separate checks.

Add `--require-cache-split` when the provider SDK exposes `cacheMissTokens` and prioritizes an explicit provider split over a compatibility alias. The basic checks run on the earlier decoder as well.

To reproduce the connection comparison, use the original source from the base commit.

```sh
baseline=$(mktemp -d)
git show c277ca02a3edf7737201ce249f76c273b2532232:platforms/apple/Network/Wire.swift > "$baseline/Wire.swift"
python3 -B tests/apple-transport/run.py --baseline-wire "$baseline/Wire.swift"
```

The fixture binds only to 127.0.0.1 on an ephemeral port. It uses synthetic model input, an in-memory preference double, and a local HTTP/1.1 server with persistent connections. It tests unknown, zero and reported cache counts, trailing usage, empty and tool-only output, fragmented events, per-task cancellation, concurrent routing, identity changes, temporary requests, stale evidence and connection loss. The server checks that a dropped POST is not replayed. Its timing scenario inserts separate delays before a non-visible event and public text. Only event framing is inspected by the transport observer.

Proxy and fallback checks install an in-memory URLProtocol in a generated test copy of the production session configuration. They verify the configured CONNECT policy, credential replacement and explicit retry rules without opening a proxy tunnel or weakening trust. The benchmark varies an artificial per-socket delay between zero and 40 ms. Each run records the first request separately from the next fifteen. The queue comparison intentionally holds one slot for 25 ms before release. Hardware, server policy and system scheduling affect absolute results. The tests do not establish savings for a real provider or a change in prompt-cache hit rate.

The sparse-stream check sends indentation, a short visible line, then a delayed final usage event. Both Chat Completions and DeepSeek must preserve the indentation. A deterministic clock verifies that the first printable text can be emitted before any subsequent event. Loopback timestamps are diagnostic because scheduling and packet coalescing vary. Whitespace alone is never a successful ordinary reply.
