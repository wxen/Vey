# Vey native client core

The [Windows](../windows/README.md) and [Android](../android/README.md) clients use a common C++17 coordinator and local web UI. A platform host supplies encrypted records, authenticated HTTPS, file selection, dictation and speech. The UI never fetches a script, font or stylesheet.

## Ownership and trust boundaries

| Layer | Responsibility |
|---|---|
| [engine.cpp](native/engine.cpp) | Settings and route validation, budgets, request lifecycle, incremental output, approval and tool dispatch |
| [Local UI](ui/app.js) | Chat actions, user preferences, multilingual display, research coordination and accessibility |
| [agents-sdk](../../vendor/agents-sdk) | Context selection, effort, optional memory retrieval, research roles, compaction and loop limits |
| [ai-providers-sdk](../../vendor/ai-providers-sdk) | Endpoint-specific requests, tool continuity, native effort mapping, bounded SSE and JSON decoding |
| [mcp-tools-sdk](../../vendor/mcp-tools-sdk) | Tool selection, bindings, schema checks and MCP messages |
| Android host | Android Keystore, private records, fixed-origin WebMessagePort and TLS sockets |
| Windows host | Per-user DPAPI, WebView2 origin checks and static libcurl with Schannel |

The key editor sends a replacement secret to the host and clears the field after saving. Configuration reads return a presence flag. Changing an endpoint or API format requires re-entering a stored key or explicitly clearing it. Proxy passwords never appear in model input. A proxy URL is scoped to the selected route. A rejected outer CONNECT can trigger an approved direct retry only on HTTP 407 before any response bytes. Certificate errors, origin failures, redirects and missing credentials cannot trigger that retry.

The operating system and the user's network can still impose their own routing. These applications never change system proxy settings. Proxy concurrency and rolling rate limits apply within one process. Counters are persisted on the device. Transfer estimates cover request bodies and accepted response bytes. Resetting the service, changing devices or restarting the process does not provide a provider-level quota guarantee.

## Conversation semantics

- The coordinator builds a model request from visible text and explicit preferences. It keeps provider-specific continuity data in a task-scoped SDK context. That state is discarded after the turn. No hidden model state is written into progress updates or exports.
- Notes are optional and relevance-ranked. They can leave the device as part of the selected request when enabled. Temporary chats bypass both notes and transcript persistence. System-level clipboard, file export, sharing, speech engines and configured network services have their own data handling.
- Switching models is manual. Research runs three scoped reviews and sends the resulting reports for synthesis. Enabling research increases API usage. Without an authorized search connector, the reviews use the model's own available context. The UI marks partial reviews and never presents a failed review as evidence.
- The host exposes time and a four-operation calculator only when relevant. Early dispatch is opt-in for completed, validated local calls. Remote tools always require explicit per-call approval. The model cannot add a connector or choose a proxy.
- HTTPS MCP supports the modern discovery flow and an explicit legacy initialization option. Limits are eight catalog pages, 256 candidates, eight exposed tools, six model rounds and sixteen executed calls per task. Large responses fail closed. Connector schemas remain untrusted input, even after validation.
- The common UI displays the latest 60 messages initially. Earlier display pages are loaded on demand. An individual encrypted transcript record is limited to 10 MiB. Very long chats should be exported and branched before this limit.

## Catalog and plugins

The catalog reads the [GitHub index](https://raw.githubusercontent.com/wxen/vey-plugins/main/index.json) and falls back to [Gitee](https://gitee.com/wxever/vey-plugins/raw/main/index.json). The exact built-in Gitee index can issue one temporary redirect to the matching raw.giteeusercontent.com path. This exception applies only to a GET with an empty header set and body. A bundled Sub2API description remains available offline. Additional HTTPS indexes can be added in Settings → Plugins. Refresh is explicit. Version 1 accepts the supported Sub2API model provider adapter only. A catalog cannot install code or provide a credential destination. Users supply the endpoint, key, model and route in the normal service editor. A probe checks the model list and reads supported numerical usage fields when available.

## Verification

Use the pinned repositories under [vendor](../../vendor) by default. For coordinated development, set VEY_SDK_ROOT to the absolute path of a separate SDK workspace containing the same three projects. Never commit local credentials, traces, mock runtime state or signing keys.

Run the integration checks with a C++17 compiler and ASan/UBSan. Use SANITIZE=0 only when the toolchain lacks sanitizers.

~~~sh
platforms/shared/tests/build.sh
~~~

The checks exercise actual provider, agent and MCP codecs with a deterministic in-memory transport, including split UTF-8, incomplete responses, cancellation, endpoint binding, local tools, external approval and refusal, proxy 407 handling, records and catalog filtering.

For the UI checks, install Playwright into an isolated dependency directory and point CHROME at an existing Chromium-compatible browser. The test launches a temporary profile. It intercepts every page request and routes host commands to the compiled test helper. No real service credentials are used.

~~~sh
npm install --prefix .build/browser --no-package-lock --no-fund --no-audit --ignore-scripts playwright@1.66.1
NODE_PATH="$PWD/.build/browser/node_modules" CHROME="/path/to/chrome" node platforms/shared/tests/browser.cjs
~~~

The shared layout previews are rendered by an isolated browser. Device or OS screenshots require the corresponding native binary running on that platform. Keep these evidence categories separate when preparing store materials.
