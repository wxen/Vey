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

## Search earlier messages

In the development version after 1.8.0, enter a phrase in **Search chats**. Titles and previews still filter as you type. Choose **Search saved messages** or press Enter to search older message text on this device. Expand a chat to see the matching excerpt, author and position. **Open chat** opens the conversation at its normal position. Searching leaves your draft intact.

The list checks up to 24 saved chats per page. You can search the next group and view older matches within a chat. The reader finds the first occurrence in each matching message, folds ASCII letter case and otherwise compares literal text. The phrase limit is 256 UTF-8 bytes. The search covers saved message bodies, including file text already present in a message. It excludes temporary conversations, demo and calculator sessions, unsent drafts, failed or incomplete messages and separate notebook records.

The [native reader](native/saved-messages.h) processes one protected record at a time and returns at most three short excerpts per request. Results stay in the open search panel. No model, external service or persistent search index is involved. [Renderer checks](tests/saved-search.cjs) cover stale reads, draft restoration and cancellation.

## Sending data to a model

With a new profile, ordinary text and related chat history go straight to the model selected in Settings. An existing saved **Confirm every message** preference is respected. Open **Settings → Sharing with AI services** to require confirmation for every send and lookup. A manually selected model or web route is tied to its current service, credential, proxy and fallback revisions. Editing one of those bindings requires review until the destination is explicitly reselected. A one-time approval never changes these global preferences.

Each saved conversation keeps a local service ID and non-secret route generation for approved history sharing. Reopening a conversation with a different model, account, endpoint, credential or proxy requires review before its history can be shared. A legacy or imported conversation with no known recipient needs the same review. A fresh chat has no history to transfer. A branch inherits its source’s local route. Cancelling preserves the prior recipient. A network failure after the approved send was committed does not revoke that choice. A longer-context switch or actual fallback cannot establish the next default recipient. The local route is omitted from model requests, Markdown and device transfers.

Temporary chats, attachments and sensitive context, saved notes in use, sensitive custom instructions, research budgets, unknown MCP operations, unselected destinations and longer-context switches still require review. Estimated inputs above 256,000 tokens and requests whose preview identifies omitted history also require confirmation. Cancelling leaves the draft and staged attachment in place. The provider handles submitted data under its own privacy and retention policy.

### Waiting for streamed text

The renderer may receive one local `responseData` event with the boolean value `true` for each eligible model request. The first successfully processed read has arrived but supplied no visible text or complete tool call. The renderer checks the active request and turn after 600 ms. A completed request, changed tool stage, new web progress, cancellation, revocation or hidden page prevents a stale update. No timer blocks the native decoder. Empty and format-only replies do not become successful ordinary messages.

## Keyboard and dictation

Tap empty space in a chat to hide the keyboard and keep the draft. Turn this off in **Settings → Conversation**. Enable **Hold the composer to dictate** there to speak by holding the message field. The field stays in place by default. Enable **Hide the keyboard while holding to dictate** to lower it. A short tap still edits the draft.

Wait for the listening indicator. Slide up and release to cancel, or move back down before releasing to keep the result. The microphone button also starts and stops dictation. The timer begins when the system signals readiness or input. Sound levels reflect reported levels or captured samples. Only recognizers that supply provisional text can show a live transcript. The microphone button and hold gesture are unavailable in local-only chats and the offline demo.

- Android uses the [on-device recognizer](https://developer.android.com/reference/android/speech/SpeechRecognizer) and requests the interface language. After a microphone permission prompt, start dictation again. System [recognition callbacks](https://developer.android.com/reference/android/speech/RecognitionListener) and [haptic feedback](https://developer.android.com/reference/android/view/HapticFeedbackConstants) vary by device and settings.
- [Windows regular dictation](../windows/README.md#saved-dictation) saves audio on this device before attempting transcription with a matching Microsoft desktop pack. The microphone stops before recognition starts. Choose **Saved recordings** to listen again, retry, or set a retention period. Temporary chats and explicit text-only dictation use the configured SAPI engine. [SAPI events](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/ee431845%28v%3Dvs.85%29) distinguish provisional text from a final result. Use a trusted engine.

Direct text-only recognizers provide no reliable audio copy for Vey to save or retranscribe. If final recognition fails after returning some words, review them and choose **Use partial text** to append them to the draft. Typing, starting another dictation, leaving the chat or putting the app in the background clears this temporary preview. Vey sends no message until you choose Send.

The [shared gesture and event checks](tests/dictation.cjs) and [Android callback checks](../android/tests/dictation.py) run without a microphone.

## Read replies aloud

The speaker reads the rendered reply, including off-screen table cells and list entries. An item numbered 7 remains item 7 when earlier entries are missing. Labeled links contribute their text. The destination behind a label, the code language label and the copy control are omitted. Bare URLs and code examples remain literal. In the oversized plain-text fallback the displayed source is also the reading text. The shared reader makes no new web request or second DOM tree.

Tap the speaker under an assistant reply. The same button stops playback while the voice is starting or speaking. Starting another reply replaces the first. Use **Stop reading** in the chat header when the reply has scrolled off screen. On narrow screens, look for the speaker next to **Stop**. A background transition, a new chat, dictation, revocation or a new send cancels playback.

**Settings → Read new replies aloud** starts off. It applies only to new completed replies in a visible ordinary chat. It skips failed or interrupted turns, temporary conversations, local-only conversations and the offline demo. Temporary chats allow a manual tap with a recognized offline voice. Playback never opens the microphone. The choice stays on the device and is outside the portable appearance settings.

- Android selects an installed voice for the interface language that advertises offline support. The client checks the selected voice before each chunk and waits for [utterance completion](https://developer.android.com/reference/android/speech/tts/UtteranceProgressListener). It ignores [voices that need additional data](https://developer.android.com/reference/android/speech/tts/TextToSpeech.Engine#KEY_FEATURE_NOT_INSTALLED).
- Windows keeps the selected [SAPI voice](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/ms719820%28v%3Dvs.85%29) for manual reading in ordinary chats. Use a trusted offline engine. Automatic and temporary playback require a recognized Microsoft desktop token and system voice data location. Other voices can remain available for manual reading in ordinary chats. No alternative voice or cloud service is selected. Registration metadata cannot guarantee how a third-party speech engine processes text.
- The platform adapter completes each speech request on a terminal event. Android uses an utterance identifier for each bounded chunk. Windows polls the [completion state](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/ms719834%28v%3Dvs.85%29) without waiting on the UI thread, only while a reading is active. Obsolete completion events cannot stop the next reading.

The [shared lifecycle checks](tests/read-aloud.cjs), [Android voice test](../android/tests/reader.py) and [Windows voice policy checks](../windows/tests/speech-policy.cpp) run without audio. The isolated browser suite also exercises the same button, persistence and stale responses. Listening quality and OS-specific interruptions need a separate device check.

## Web search and page reading

**Settings → Tools** controls **Web search** and **Read a web page** independently. With no dedicated web service saved, a selected official DeepSeek model with its own key offers **Auto · DeepSeek**. In chat, open **Tools** to see the available operations. Choose **Manage tools** to change the settings. Turning off a reader leaves the separate search setting intact. **Add a connector** lets you configure a dedicated web service instead. Saving even an unselected web connector disables the implicit route. Select that service for each desired operation. Changing a selected connector’s endpoint, provider or keyless mode clears its selections.

Automatic use requires the DeepSeek API format and exactly `https://api.deepseek.com`, optionally followed by `/v1`, `/chat/completions` or `/v1/chat/completions`. A model name, compatible API format, custom host or path, stale selection, missing key or display fallback cannot enable it. A one-turn change to a longer-context model drops the implicit tools. Offline, no-web and no-tools instructions still take precedence.

**Off** persists across restarts. Older records that include an empty choice with a saved route version stay off. Some older versions stored only an empty ID for both an untouched choice and a cleared chip. These records are indistinguishable. They use the default when no dedicated web connector is saved. Select **Off** to retain that preference explicitly.

| Connector | Main reply search | Main reply page reading | Independent analyses |
| --- | --- | --- | --- |
| Selected official DeepSeek model | Up to five hits per search | One URL via Fetch | Search only, sharing the same limit |
| Exa at `https://api.exa.ai` with a key | Up to five hits | One URL via Contents | Search only, with separate approval |
| Custom HTTPS Exa connector | Existing search contract | Unavailable | Search only, with separate approval |
| Tavily at `https://api.tavily.com` | Up to five hits | One URL via Extract | Search only, with separate approval |
| Brave Search at `https://api.search.brave.com` with a key | Temporary chats only | Unavailable | Unavailable |

DeepSeek web requests use the selected model’s credential and proxy route. Web calls may be billed separately. One user send shares a native ceiling of **two search requests and two page reads** across tool rounds, concurrent analyses, subsequent attempts and synthesis. A dispatch counts even if it fails. Declining before dispatch spends nothing. An exhausted operation returns a local limit result to the model. These requests never retry automatically, switch to a direct connection after a proxy error, or fall back to another provider. A new user send starts a new allowance. The limits do not cap chat, MCP or dedicated web service charges.

For direct remote chat with no saved web service, no automatic DeepSeek search and no explicit search opt-out, **Tools → Enable Tavily keyless search** adds a standard connector and selects its saved generation. [Setup and recovery](../../docs/web-routing.md#try-search-without-a-key) cover the independent device reader and a partially completed save. The ordinary chat and research permissions still apply.

Tavily normally requires a key. **Use Tavily without a key** explicitly selects its limited trial at the official origin. Remove any saved key before enabling it. Trial requests carry no API key. Vey never retries with a different credential, tool or provider. A missing key leaves an official connector unavailable unless the Tavily trial was selected. Existing custom Exa gateways keep their previous authentication behavior.

The [optional answer after a hosted read failure](../../docs/web-routing.md#answer-from-search-results-if-reading-fails) is enabled by default. The preference is local. The client uses only the existing search results in an eligible ordinary chat. Changing it does not add a tool or change the model prefix. The renderer sends a withdrawal signal ahead of queued storage operations. Both native hosts process this signal without waiting for a network worker. A subsequent enable applies only to future sends. The settings panel reports any persistent write failure.

A selected search source exposes `web_search(query)`. A selected reader normally exposes `page_read(url)`. When both web operations use the selected official DeepSeek account, an eligible public chat without a supplied address can expose `page_read(ref)`. The reference belongs to a delivered result on this question only. The reader resolves it locally and sends the checked address to Fetch. Direct links, research, other services and separately reviewed sources use the URL interface. With confirmation off, an enabled official DeepSeek, Exa or Tavily route can handle a bounded public search tied to the current question. Automatic page reads are restricted to safe HTTPS addresses supplied in that question or returned by its automatic searches. A manually approved lookup never expands this set. With automatic DeepSeek search available, a guessed safe URL is returned to the model as a local error so it can look for a verified source within the remaining budget. The client does not automatically start a search or ask the user to approve a guess. Explicit review remains available for sensitive actions and manually authorized sources.

An implicit DeepSeek query may include one `site:domain` filter for an ordinary public domain. The remaining search terms must still relate to the user’s question. Local addresses, URL syntax, credentials, unusual host labels, multiple operators and detected text copied from private instructions require review. Other lookups require review. Unsafe or malformed URLs can still be rejected entirely. Vey reserves both tool names even when the corresponding source is off or unavailable. Other MCP tools retain their independent permissions. Local-only conversations exclude online tools.

The main reply, including synthesis, can use the destinations selected in Settings and shown at send time. A selected MCP server can receive a discovery request. Each MCP operation requires individual approval, regardless of the service description.

For ordinary public requests with automatic DeepSeek search enabled, **Search service for this plan** uses the same recipient by default. You can turn off reviewer searches before approving the independent analyses. Other plans start with reviewer searches **Off**. To enable them, select an eligible source, verify its endpoint, access mode and route, then enable reviewer requests for this plan. Changing that selection clears the grant. Public queries can use the explicitly approved reviewer service for this question. Sensitive and unrelated queries require review. Independent analyses cannot use MCP, page reading or Brave. A change to a service or credential invalidates the reviewed configuration. A direct answer has no independent analysis and never inherits a reviewer search grant.

During DeepSeek synthesis the main reply can also read an exact safe URL returned by an automatic search in a completed analysis. The native coordinator checks the structured result against the source labels accepted in the merge. Text generated by a reviewer, a one-time lookup approval, an unmerged result or a previous turn cannot grant that access.

### What leaves the device

When a lookup requires review, the dialog shows the proposed query or link and where it will be sent. Eligible public lookups can run automatically. Check the [routing rules](../../docs/web-routing.md) for each operation. Search accepts up to 512 Unicode scalar values (2,048 UTF-8 bytes). Provider-specific limits also apply. The complete encoded Brave URL must fit in 4,096 bytes. Oversized queries are rejected before approval. Check for personal or confidential details derived from messages, files or notes. Services can charge for a request and retain data. Brave sends the query in its GET request URL. Temporary chats avoid saving replies and raw Brave results locally. Manual copy, sharing, export and provider retention are separate.

For page reading, use a public HTTPS address up to 512 bytes with a DNS name and a simple ASCII path. Omit ports, query strings, fragments, credentials, percent escapes and opaque tokens. These conservative checks can reject legitimate links. With a hosted reader, the service receives the approved URL and can return cached content. Vey cannot check how that service resolved the address or followed redirects.

With **Read on this device**, Vey contacts the site directly. The site can see the network address and requested path. Vey extracts text locally and can send an excerpt and link to the selected model. This option can start enabled for an eligible new direct profile. A configured model proxy or automatic fallback makes it unavailable. Existing installations keep their reader settings. See [direct reading](../../docs/web-routing.md#read-on-this-device) and the [privacy policy](../../PRIVACY.md).

The model gets bounded text, titles, source links and available dates as untrusted evidence. A page can supply up to 12,000 UTF-8 bytes. Ordinary search excerpts are limited to 3,000 bytes per hit. Official responses are capped at 2 MiB and custom Exa responses at 4 MiB. A shortened or incomplete official result adds a notice. If a hosted read times out or its service address fails to resolve before returning data, an eligible first question can [finish from search excerpts](../../docs/web-routing.md#answer-from-search-results-if-reading-fails). This can add one billed model request. Disable that option in **Tools** to stop on failure. For dedicated web connectors, only a separately approved pre-dispatch proxy 407 retry can switch the selected route to direct. DeepSeek standalone search and page requests never make that retry.

The shared client keeps ordinary tool inputs and raw results out of saved transcripts, diagnostics and exports. A user’s own message and the model’s visible reply can contain the same links or quotes. Non-temporary DeepSeek, Exa and Tavily research can retain bounded evidence in memory for the last three reports in the open thread. Temporary research omits these receipts.

## Image input

Enable image input in the model editor only for a model that accepts it. Supported adapters are OpenAI Chat Completions, OpenAI Responses, Anthropic Messages and native Gemini. Pick one local JPEG or PNG. The input limit is 12 MiB, 36 megapixels and 8192 pixels per side. Vey corrects orientation, flattens transparency on white and encodes a new JPEG with a longest side of at most 1536 pixels and a 2 MiB ceiling. The native coordinator discards application metadata, comments and trailing bytes. Visible personal information can remain in the pixels.

The WebView gets a small preview and a single-use reference. The full image stays in native memory until the approved turn, replacement or removal. Only its dimensions and byte count are stored with the transcript. Subsequent turns and branches require a new selection to resend an image. Images are excluded from parallel research. Context estimates are for text and do not estimate the provider's vision charges.

## Conversation semantics

- The coordinator builds a model request from visible text and explicit preferences. It keeps provider-specific continuity data in a task-scoped SDK context. That state is discarded after the turn. No hidden model state is written into progress updates or exports.
- Notes are optional and relevance-ranked. They can leave the device as part of the selected request when enabled. Temporary chats bypass both notes and transcript persistence. System-level clipboard, file export, sharing, speech engines and configured network services have their own data handling.
- Ordinary chat uses the selected model unless you approve a longer-context alternative for one turn. Research keeps its reviewed model. The main reply can answer directly or synthesize completed independent analyses. The UI marks partial reviews and excludes failed reports.
- [Tool selection and sustained thinking](../../docs/sustained-turns.md) describes independent time, calculator and connector settings. The configured schemas are stable across questions. Web functions still depend on the selected service. The current user can narrow the set. A tool mentioned in a message cannot turn itself on.
- Early execution applies only to validated local calls after the provider signals completion. It is disabled for sustained turns. MCP actions retain separate approval. The model cannot add a connector or choose a proxy.
- On the final official DeepSeek request the SDK can present bounded tool results and the original request without executable functions. A repeated proposal cannot run.
- HTTPS MCP supports modern discovery and optional legacy initialization. Catalog discovery accepts up to eight pages and 256 candidates. After exact exclusions up to 128 total eligible tools can be offered. Oversized sets fail visibly. Normal turns allow six requests and sixteen operations. The optional long-turn limits follow the selected budget.
- The common UI displays the latest 60 messages initially. Earlier display pages are loaded on demand. An individual encrypted transcript record is limited to 10 MiB. Very long chats should be exported and branched before this limit.

## Limiting context for one message

The shared clients check the words you type for instructions that narrow the current turn. The local preflight and the native request builder use the same tool selector. An adjacent user instruction to edit the next passage can carry a note exclusion into that passage. Neither a file nor a reviewer can enable a capability.

| Example instruction | Effect for this turn |
| --- | --- |
| “Ignore saved notes”, “不要使用我保存的笔记” or “メモを参照しないでください” | Skip saved notes, retrieval of omitted excerpts and remote memory or recall tools. The model can still receive the usual visible conversation history. |
| “Do not remember this”, “别记住这条消息” or “この件は記憶しないでください” | Suppress automatic memory recording. The shared clients do not automatically extract saved notes. Existing note access and ordinary conversation storage follow your settings. |
| “Use only this message”, “只根据这条消息” or “このメッセージだけ” | Send only the current question and any attachment you explicitly added to the selected chat model. Omit prior exchanges, older excerpts, notes and saved custom instructions. Skip longer-context routing, independent analyses, web tools and MCP. Enabled local arithmetic and time tools remain available. |
| “Do not use tools” | Disable tools, saved note retrieval and automatic memory recording while keeping visible chat history. |

These instructions leave saved messages and preferences intact. Changing the topic alone keeps the conversation history available. Confirmation settings, attachment review, local-only restrictions and recipient checks still apply. An isolated question sent to a different model cannot authorize sharing the omitted conversation later. Use a temporary chat when you want to avoid saving the conversation locally.

## Research settings for one turn

Open **Research → Research plan** to choose the angles and analysis mode. **Auto** starts with a direct answer or adds two or three analyses when the question calls for independent perspectives. Selecting a count sets it exactly. With Auto and custom angles, the last filled angle determines the count. Choosing a nonstandard worker preset without an angle requests one analysis. Before sending, review the destination, planned model requests, output limit and reasoning parameters. Each analysis starts one model request. If any analysis completes, synthesis starts one more. Tool rounds, approved searches and proxy fallback can add requests and charges. The output limit applies to each model request. Actual token usage and cost depend on the provider.

| Mode | Settings for independent analyses |
|---|---|
| Compatibility | Uses the conversation's reasoning preference and the existing SDK defaults. With an unknown model window, the provider normally determines the output limit. The Anthropic adapter sends 8192. A configured window applies the standard cap below. Apple uses a separate default of 2048. |
| Fixed limit · 8192 | Requests up to 8192 output tokens and the model's mapping of medium effort. Time and cost may change. The option is hidden if the resulting request already matches Compatibility or the configured window has insufficient room. |
| Fast · thinking off | Requests up to 2048 output tokens with thinking disabled. Available only for `deepseek-flash` and `deepseek-v4-flash` at the official DeepSeek endpoint. |

Presets require the matching official API root and a supported reasoning setting. On-device services, gateways and custom output limits keep Compatibility. The native coordinator checks the approved settings on each model round. Changing models clears the preset and keeps the selected angles. Leaving research or switching chats discards the plan. An automatic plan with no analysts follows ordinary send rules. Additional analyses or manual choices require fresh confirmation. Only an eligible automatic DeepSeek selection can start with reviewer search preselected on the plan. A reviewer grant never substitutes for the selected main route. The selected mode does not change ordinary replies or synthesis.

Refused and incomplete analyses are excluded without automatic retries. The local merge keeps up to 4096 UTF-8 bytes per completed report. For longer reports, Vey keeps the beginning and end, marks the omitted middle and identifies the shortened analysis in Research details. A correction in the middle can still be lost. See the [offline checks](../../docs/shared-research-merge.md).

When no report completes, Vey skips the merge. For an automatic plan with at least two attempted analyses, if every analysis reaches its output limit and no lookup was declined, the already approved main request can answer the original question without worker data. The reply is marked partial with the reason. This preserves its original tool permissions and shared web budget. Cancellations, refusals, ambiguous truncations and mixed failures cannot trigger this path.

A count-only plan with two or three standard analyses has a separate recovery rule. When its confirmation explicitly covers the fallback and each first worker request hits its output ceiling, the primary model can answer once without the incomplete reports or further tool calls. The same recipient must still be selected. Custom settings, a refused or partial lookup and a previous approval cannot activate this recovery. The current SDK can report incomplete Responses streams without a specific cause. Vey leaves those failures unclassified.

## Model windows and input budgets

In **Settings → Services**, edit each model separately. Set **Total context window** to the provider’s combined input and output limit. The list distinguishes 1,000,000, 1,048,576 and 1,050,000. Custom totals accept integer token counts from 1,024 to 4,000,000. Existing profiles start at **Unknown**. An unknown window keeps the normal provider output settings and uses the global input budget. It cannot trigger a change or serve as a longer-context alternative.

In **Settings → Advanced**, the input budget still defaults to 16,384 tokens. It accepts 1,024 through 1,048,576. With a known window, Vey limits the input to the smaller of this budget and the window minus the output cap. Vey requests up to 8,192 output tokens, or 16,384 for high and maximum reasoning. Anthropic keeps its 8,192 ceiling. These ordinary caps are also limited to one quarter of the window. Reviewed research presets retain their own output limits. For a 1,000,000-token window with standard reasoning, up to 991,808 estimated tokens are available for input when the global budget allows.

**Offer a longer-context model** starts off. In ordinary chat the shared coordinator measures the current request and recent history before sending anything to a provider. When the selected model would lose input that the global budget permits, the agents SDK picks the first compatible model in saved list order with a strictly longer window and enough room after its own output cap. You can exclude a destination in its model editor. A global budget alone never triggers a switch. If there is no suitable alternative, the current model keeps the most recent whole exchanges that fit. An oversized current request stays in the editor.

A proposed change always needs a fresh decision. Check the proposed model, address, proxy and possible direct fallback. More history can reach a different provider and cost more. Cancel to keep the unsent draft and attachment. An approval applies to that turn and its tool continuations. The selected model stays unchanged. Local-only and hosted services never substitute for one another. Temporary chat still excludes notes and optional history recovery. Research retains its reviewed destination and worker settings.

Estimates include text, the generated system prompt and the available tool schemas, including when only the global budget is known. Provider tokenization, vision inputs, later-discovered tools, notes, research reports and tool results can change the space needed. The coordinator checks the selected route again at dispatch. It checks the assistant’s proposed calls before allowing tools and each result before continuing. An oversized result stops the turn before another model request. Even with early local execution on, calls wait for the provider’s completion signal so a truncated response cannot trigger a queued call. It never automatically replays a provider rejection, refusal, partial response or tool call. For a recognized input-limit rejection, shorten the request or choose another model before retrying. Only a bounded 8 KiB model error is inspected locally. Unrecognized errors keep their original category.

## Long conversations and older evidence

**Find earlier exchanges in this chat** is off by default. Turn it on in Settings → Conversation for long-running chats. This option can recover up to two short excerpts from older visible questions and answers in the current thread. Temporary chats skip this optional search and never use saved notes. The regular context window and the SDK's own compaction remain active. Saved notes are a separate opt-in feature for carrying information between chats. A research worker receives its assigned question without the parent's selected history, notes or MCP connection.

The shared client forwards up to 16,320 recent messages. The target is six times the configured token budget in bytes, clamped to 48 KiB through 4 MiB. The active question and any attached text must fit in 4 MiB with JSON framing. Text file imports retain their 256 KiB limit and the research question retains its 64 KiB limit. Note selection uses up to 3 MiB per batch. The local agents SDK accepts 8 MiB commands and the Windows and Android bridge accepts 12 MiB commands, measured in UTF-8 bytes. The protected transcript limit remains 10 MiB. If a reply would no longer fit, copy it before leaving the chat. It keeps the active question intact and never starts the suffix with a detached assistant answer. A cut-off chat or synthesis reply remains visible with an incomplete warning. Only completed earlier question and answer pairs can enter later requests. This also excludes a lone question left by an interrupted write in an older chat. If recovery is enabled, selection uses the chosen model’s input allowance and looks for lexical matches, identifiers, short names and relative-day hints. The host checks the actual SDK cutoff, reserves up to a fifth of the input budget and inserts selected text only in the current user message. It does not promote old text to a system instruction. Request details show how many exchanges were restored. Large collections of notes are shortlisted locally in bounded batches before final ranking. Messages with selected notes or sensitive instructions require review.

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

Run `python3 -IB platforms/shared/tests/build_inputs.py` with a local C++17 compiler to check the Android and Windows incremental builds. The fixture changes a shared core header without changing its length or timestamp and runs the linked result. The engine must rebuild while the other objects remain reusable.

Run the integration checks with a C++17 compiler and ASan/UBSan. Use SANITIZE=0 only when the toolchain lacks sanitizers.

~~~sh
platforms/shared/tests/build.sh
~~~

Run the dependency-free UI and history checks with Node after building the native test helper. These commands never start Chrome or a device.

~~~sh
sh platforms/shared/tests/transfer.sh
node platforms/shared/tests/controls.cjs
node platforms/shared/tests/context.cjs
node platforms/shared/tests/context-window.cjs
node platforms/shared/tests/orchestration.cjs
node platforms/shared/tests/turn-controls.cjs
node platforms/shared/tests/grants.cjs
node platforms/shared/tests/web.cjs
node platforms/shared/tests/catalog.cjs
node platforms/shared/tests/revocation.cjs
node platforms/shared/tests/history.cjs --large
python3 platforms/android/tests/launcher.py
~~~

The UI double checks the language tables, launcher controls, approval invalidation and interrupted turns. It cannot measure native rendering. The history runner uses the production selection helpers and an in-memory transport to inspect the generated model payload. The optional large cases generate more than 8 MiB of synthetic history. The context-window checks exercise the production renderer, native planner and provider encoder with near-million-token ASCII and multilingual inputs. No request leaves the in-memory test transport. The Java launcher runner uses temporary framework doubles on the JDK.

The checks exercise actual provider, agent and MCP codecs with a deterministic in-memory transport, including split UTF-8, incomplete responses, cancellation, endpoint binding, local tools, external approval and refusal, proxy 407 handling, records and catalog filtering.

For the UI checks, install Playwright into an isolated dependency directory and point CHROME at an existing Chromium-compatible browser. The test launches a temporary profile. It intercepts every page request and routes host commands to the compiled test helper. No real service credentials are used.

~~~sh
npm install --prefix .build/browser --no-package-lock --no-fund --no-audit --ignore-scripts playwright@1.66.1
NODE_PATH="$PWD/.build/browser/node_modules" CHROME="/path/to/chrome" node platforms/shared/tests/browser.cjs
~~~

The shared layout previews are rendered by an isolated browser. Device or OS screenshots require the corresponding native binary running on that platform. Keep these evidence categories separate when preparing store materials.
