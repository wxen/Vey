# Vey native client core

In version 1.2.0, the [Windows](../windows/README.md) and [Android](../android/README.md) clients use a common C++17 coordinator and local web UI. A platform host supplies encrypted records, authenticated HTTPS, file selection, dictation and speech. The UI never fetches a script, font or stylesheet.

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

## Sending data to a model

Before sending, Vey shows the destination host, model, route, active data categories and any selected connector. Confirm every message is on by default. Turning it off allows the first text approval to apply to the same conversation and service until Vey closes. A service, credential or route change invalidates prior approvals. Attachments and research always need fresh confirmation. Cancelling leaves the draft and any staged attachment in place. The provider handles submitted data under its own privacy and retention policy.

## Image input

Enable image input in the model editor only for a model that accepts it. Supported adapters are OpenAI Chat Completions, OpenAI Responses, Anthropic Messages and native Gemini. Pick one local JPEG or PNG. The input limit is 12 MiB, 36 megapixels and 8192 pixels per side. Vey corrects orientation, flattens transparency on white and encodes a new JPEG with a longest side of at most 1536 pixels and a 2 MiB ceiling. The native coordinator discards application metadata, comments and trailing bytes. Visible personal information can remain in the pixels.

The WebView gets a small preview and a single-use reference. The full image stays in native memory until the approved turn, replacement or removal. Only its dimensions and byte count are stored with the transcript. Subsequent turns and branches require a new selection to resend an image. Images are excluded from parallel research. Context estimates are for text and do not estimate the provider's vision charges.

## Conversation semantics

- The coordinator builds a model request from visible text and explicit preferences. It keeps provider-specific continuity data in a task-scoped SDK context. That state is discarded after the turn. No hidden model state is written into progress updates or exports.
- Notes are optional and relevance-ranked. They can leave the device as part of the selected request when enabled. Temporary chats bypass both notes and transcript persistence. System-level clipboard, file export, sharing, speech engines and configured network services have their own data handling.
- Switching models is manual. Research runs one to three independent analyses, with three selected initially. Without an authorized search connector, the analyses use the model's own available context. The UI marks partial reviews and excludes failed reports from synthesis.
- The host exposes time and a four-operation calculator only when relevant. Early dispatch is opt-in for completed, validated local calls. Remote tools always require explicit per-call approval. The model cannot add a connector or choose a proxy.
- HTTPS MCP supports the modern discovery flow and an explicit legacy initialization option. Limits are eight catalog pages, 256 candidates, eight exposed tools, six model rounds and sixteen executed calls per task. Large responses fail closed. Connector schemas remain untrusted input, even after validation.
- The common UI displays the latest 60 messages initially. Earlier display pages are loaded on demand. An individual encrypted transcript record is limited to 10 MiB. Very long chats should be exported and branched before this limit.

## Research settings for one turn

Open **Research → Research plan** to choose the angles and analysis mode. Before sending, review the destination, planned model requests, output limit and reasoning parameters. Each analysis starts one model request. If any analysis completes, synthesis starts one more. Tool rounds, approved searches and proxy fallback can add requests and charges. The output limit applies to each model request. Actual token usage and cost depend on the provider.

| Mode | Settings for independent analyses |
|---|---|
| Compatibility | Uses the conversation's reasoning preference and the existing SDK defaults. On Windows and Android, the provider normally determines the output limit. The Anthropic adapter sends 8192. Apple uses a separate default of 2048. |
| Fixed limit · 8192 | Requests up to 8192 output tokens and the model's mapping of medium effort. Time and cost may change. The option is hidden if the resulting request already matches Compatibility. |
| Fast · thinking off | Requests up to 2048 output tokens with thinking disabled. Available only for `deepseek-flash` and `deepseek-v4-flash` at the official DeepSeek endpoint. |

Presets require the matching official API root and a supported reasoning setting. On-device services, gateways and custom output limits keep Compatibility. The native coordinator checks the approved settings on each model round. Changing models clears the preset and keeps the selected angles. Leaving research or switching chats discards the plan. Research always requires fresh confirmation. Search starts off and each query still needs permission. The selected mode does not change ordinary replies or synthesis.

Refused and incomplete analyses are excluded without automatic retries. The local merge keeps up to 4096 UTF-8 bytes per completed report. For longer reports, Vey keeps the beginning and end, marks the omitted middle and identifies the shortened analysis in Research details. A correction in the middle can still be lost. See the [offline checks](../../docs/shared-research-merge.md).

If no report completes, Vey skips synthesis. It reports an output-limit failure only when every analysis has an explicit limit signal. The current SDK can report incomplete Responses streams without a specific cause. Vey leaves those failures unclassified.

## Long conversations and older evidence

**Find earlier exchanges in this chat** is off by default. Turn it on in Settings → Conversation for long-running chats. This option can recover up to two short excerpts from older visible questions and answers in the current thread. Temporary chats skip this optional search and never use saved notes. The regular context window and the SDK's own compaction remain active. Saved notes are a separate opt-in feature for carrying information between chats. A research worker receives its assigned question without the parent's selected history, notes or MCP connection.

The shared client forwards a recent suffix bounded by 2048 messages and a target byte budget of six times the configured token budget, clamped to 48 KiB through 1.5 MiB. It keeps the active question intact and never starts the suffix with a detached assistant answer. Interrupted requests and their incomplete replies are left out. If recovery is enabled and history would be omitted, selection uses lexical matches, identifiers, short names and relative-day hints. The host checks the actual SDK cutoff, reserves up to a fifth of the input budget and inserts selected text only in the current user message. It does not promote old text to a system instruction. Request details show how many exchanges were restored. Large collections of notes are shortlisted locally in bounded batches before final ranking. Granting text-only approval again is required after editing notes or instructions.

Matching is heuristic. A similar project name, an ambiguous date, a very long passage or an indirect reference can cause a miss or pick the wrong excerpt. A short recovered excerpt can omit qualifications or references outside the excerpt. Review important figures in the original transcript. This feature does not search every stored chat, reconstruct discarded image bytes, or expand the 10 MiB per-record storage limit. The history sidebar searches titles and short previews. The SDK input limit and public ABI remain unchanged.

## Encrypted device transfer

Use **Settings → Transfer between devices**. Export is a user-initiated local file operation. Select a completed text chat, eligible notes or appearance, review the preview and confirm. Save the encrypted .veytransfer file to a trusted location. Reveal the one-time key separately and deliver it through a different trusted channel. Vey does not copy the key to the clipboard automatically. Closing the panel, hiding the page or a two-minute timeout clears the export field. A manual copy can remain in the operating system's clipboard history.

On the destination, open the file from the same settings page, enter the key, review and select the desired scopes. Nothing is preselected. A second confirmation creates local copies with new identifiers. It preserves the open chat, unsent draft, home chat, services, API keys and proxy settings. Imported notes start disabled. To use them for model context, activate the individual note and the global notes setting. Older local notes without an enabled field retain their existing behavior. Clients from before 1.1.0 may ignore this field after a downgrade.

The file carries at most one current non-temporary text chat with up to 500 completed messages, 64 notes and the selected theme, glass effect and text size. It omits attachment-bearing turns and their related replies, incomplete turns, protected or disabled notes, credentials and service configuration. Detection of text resembling credentials is only a safeguard. Check the preview before sharing. Keep plaintext JSON within 1 MiB and the encoded file within 1,400,000 bytes. This format moves snapshots. It does not run a pairing server, perform live synchronization or authorize a background connection.

[The codec](ui/transfer.js) uses Web Crypto AES-GCM with a freshly generated 256-bit key and a 96-bit IV under a fixed compact JWE profile. Use a current secure-origin WebView. There is no password or plaintext fallback. Only the encrypted envelope is passed to the native transfer picker. The regular text path rejects recognized transfer file names and envelopes, including a marker embedded in surrounding text. Avoid pasting the separate recovery key into chat or public documents.

Writes use the normal local protected record store. The import publishes the chat index last and attempts rollback after a reported error. Each record is replaced atomically. A power loss between records can still interrupt a multi-record import. In-memory JavaScript strings, external keyboards, file providers and manually copied data are not subject to guaranteed secure erasure by Vey.

## Catalog and plugins

The catalog reads the [GitHub index](https://raw.githubusercontent.com/wxen/vey-plugins/main/index.json) and falls back to [Gitee](https://gitee.com/wxever/vey-plugins/raw/main/index.json). The exact built-in Gitee index can issue one temporary redirect to the matching raw.giteeusercontent.com path. This exception applies only to a GET with an empty header set and body. A bundled Sub2API description remains available offline. Additional HTTPS indexes can be added in Settings → Plugins → Repositories. Refresh is explicit. Custom indexes support an optional read-only Bearer token and a separate HTTPS mirror with its own optional token. Each key is bound to the exact URL and stored in the operating system's protected records. The mirror is eligible on network failure, timeout, DNS failure, HTTP 404 or HTTP 5xx. Authentication rejection, TLS failure, redirects and incompatible metadata do not trigger it. The primary token is never copied to the mirror.

For a private GitHub repository, use the [Contents API](https://docs.github.com/en/rest/repos/contents#get-repository-content) URL ending in /repos/OWNER/REPO/contents/index.json. Vey requests the raw representation on api.github.com. Restrict the fine-grained token to Contents read access for that repository. Other hosts need an endpoint serving the JSON directly over HTTPS and supporting Bearer authorization for private access. Do not put tokens in URLs.

Version 1 accepts the supported Sub2API model provider adapter only. A catalog cannot install code or provide a credential destination. Users supply the endpoint, key, model and route in the normal service editor. A probe checks the model list and reads supported numerical usage fields when available.

## Verification

Use the pinned repositories under [vendor](../../vendor) by default. For coordinated development, set VEY_SDK_ROOT to the absolute path of a separate SDK workspace containing the same three projects. Never commit local credentials, traces, mock runtime state or signing keys.

Run the integration checks with a C++17 compiler and ASan/UBSan. Use SANITIZE=0 only when the toolchain lacks sanitizers.

~~~sh
platforms/shared/tests/build.sh
~~~

Run the dependency-free UI and history checks with Node after building the native test helper. These commands never start Chrome or a device.

~~~sh
sh platforms/shared/tests/transfer.sh
node platforms/shared/tests/controls.cjs
node platforms/shared/tests/context.cjs
node platforms/shared/tests/catalog.cjs
node platforms/shared/tests/revocation.cjs
node platforms/shared/tests/history.cjs --large
python3 platforms/android/tests/launcher.py
~~~

The UI double checks the language tables, launcher controls, approval invalidation and interrupted turns. It cannot measure native rendering. The history runner uses the production selection helpers and an in-memory transport to inspect the generated model payload. The optional large cases generate more than 8 MiB of synthetic history. The Java launcher runner uses temporary framework doubles on the JDK.

The checks exercise actual provider, agent and MCP codecs with a deterministic in-memory transport, including split UTF-8, incomplete responses, cancellation, endpoint binding, local tools, external approval and refusal, proxy 407 handling, records and catalog filtering.

For the UI checks, install Playwright into an isolated dependency directory and point CHROME at an existing Chromium-compatible browser. The test launches a temporary profile. It intercepts every page request and routes host commands to the compiled test helper. No real service credentials are used.

~~~sh
npm install --prefix .build/browser --no-package-lock --no-fund --no-audit --ignore-scripts playwright@1.66.1
NODE_PATH="$PWD/.build/browser/node_modules" CHROME="/path/to/chrome" node platforms/shared/tests/browser.cjs
~~~

The shared layout previews are rendered by an isolated browser. Device or OS screenshots require the corresponding native binary running on that platform. Keep these evidence categories separate when preparing store materials.
