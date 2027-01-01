# Research, notes and tools on Apple devices

Use **Settings → Developer** to select the amount of reasoning, progress style, tool policy and approximate input budget. The active provider decides the actual inference limit. The [format adapters](https://github.com/wxen/ai-providers-sdk/blob/main/docs/providers.md) document known controls. Start with one model for a focused question.

[Research plans](research-plans.md) explains per-analysis limits, one-turn confirmation and optional selection of library documents on Apple devices.

The [conversation runtime](chat-runtime.md) covers the normal send path, permission changes, per-message web limits, diagnostics and closing behavior.

## Decide how much work to request

The default chat sends one conversational turn and may use authorized tools. The main agent handles ordinary requests, including focused questions in research mode. Automatic research can schedule two or three independent analyses for separable work. An explicit count takes precedence. The main agent can request a lookup in either mode. The original user request controls note retrieval and remains present in the final request. Model-reported input, output and cached input from completed research calls contribute to the visible token counters. These are approximate usage figures. They exclude unreported provider activity, separate optional description or memory work and external tool charges.

Select **Deep research → Plan** in the composer to choose one, two or three analyses. A two-angle plan normally issues three model requests. Replace an angle by typing a short, distinct question. Each analyst gets its own assignment, the question and the same selected excerpts. The synthesis receives the original question, bounded copies of the excerpts and the completed analyses. Each request consumes a separate budget. The preflight check catches oversized questions before dispatch. A large response, extra tool round or later provider limit can still cause a failure.

Turn off **Allow web search and tools** to prevent Vey from using its search service, discovering MCP endpoints or offering tools in this run. **Allow tools during synthesis** can be disabled while retaining an initial configured search. You can also withhold saved memory and knowledge when enabled globally. These controls narrow Vey's behavior. They do not change the model provider's internal capabilities or remove a selected attachment, text already in chat history or information included in the question. These choices persist until you leave research mode or change chats. A custom angle requires a new review before sending. Its text is excluded from remembered route approvals.

Open **Review research** on an answer to see which analyses completed and the excerpts supplied for analysis. The sheet compares literal labels such as `[S2]` against this list. It can flag a missing label, but cannot verify the truth of the associated claim. A label can also occur inside a quotation or code. It checks up to 512 occurrences and displays at most twelve distinct unknown labels. It keeps the three most recent reviews in process memory until the chat is left. The transcript can still contain quoted text and source links. A query-bearing search URL may be represented by a domain name without an open action. Links open in the system browser, which follows its own network settings.

In [two measured tasks](research-quality.md), parallel execution was faster than running the same three jobs in sequence. The complete workflow was slower and consumed more tokens than a single high-effort answer. The application therefore leaves research under user control.

- Workers receive the current question, independent assignments and a bounded set of original sources. The local allocator reserves space for each accepted source before using the remaining budget for longer excerpts. Automatic search requires a matching passage. Explicitly chosen documents can provide a bounded excerpt on follow-up questions. The file deliberately attached to the current question may contribute an initial excerpt even when the user only says “summarize this.” No relevant source means the worker is told to avoid citations.
- An empty, unfinished, refused or tool-dependent worker reply cannot serve as completed evidence. Failed jobs are identified in the merge. When all automatic workers hit their output limits, the one already planned main request can use the original question and available sources without the unfinished analyses. No worker is retried. A refusal, cancellation or transport failure cannot trigger this path. An explicitly sized plan still reports a failure if every job fails. A failed transfer does not silently replay the same research call.
- The host checks the synthesis request against the actual preparation SDK, including its chat instructions and estimated history budget. If necessary, it shortens each report on this device and retains both ends, marks the omission and retries only the local projection. The user question is preserved. If even the smallest useful form cannot fit, increase the budget or shorten the request.
- Read the original sources before relying on the synthesis. Several analyses may repeat the same mistake or misread the same document.

## Pick a progress style

**Native** leaves short updates to the selected chat model. The client still shows confirmed tool and service events. **Explain milestones** asks for verified findings and their implications on longer tasks. **Separate model** requires a selected description model. It receives fixed public tool outcomes, match counts or aggregate counts and the current activity label. It receives no file names, remote tool names, call IDs, raw arguments, outputs, question text or private model state.

The separate request is delayed by 600 ms. An immediate reply skips this request. The main answer continues without waiting for the description. A newer tool phase, answer text or cancellation invalidates late captions. Private conversations and hidden tool activity disable the separate request. A provider can charge for an already transmitted request even when it is cancelled. Generated descriptions are optional and can be inaccurate.

## Choose what the model can look up

Open **Memory** to inspect saved notes. Cross-chat memory and automatic extraction are independent settings and start off. The knowledge notebook is separate. Notes can be disabled, made specific to one conversation, pinned or given an expiry date. Expired notes remain editable. A pin cannot override a disabled, expired or differently scoped record.

In the source after build 24, [Search saved notes in chat](note-scope.md#choose-when-apple-devices-can-search-notes) in **Manage tools** lets you keep the initial selection while turning off additional local note searches by the model.

After an answer, **Saved notes included** opens the current versions of the notes selected for the initial request. The app keeps the identifiers and revision times on this device. The list does not claim that the answer depended on a particular note. Later tool calls can find additional entries. An older app version, an imported reply or a branch may have no links. Editing, disabling and deleting affect future prompts. Text already visible in a conversation can still recur as chat context. Reopen Memory to enable a disabled entry. A record deleted or restricted to another chat no longer reveals its contents in the sheet.

A typed request can exclude saved notes for a single reply. When the request clearly introduces a passage for editing, the exclusion can also cover the next message in the same conversation. Vey excludes saved notes as a group, including when a single note is named, and pauses automatic note extraction on that turn. A request only to avoid recording leaves saved-note lookup available. Neither action changes the user's settings. The visible conversation and deliberate attachments have separate controls.

Recognition uses local language cues and can miss paraphrases or mistake a quotation for an instruction. Use the explicit settings or a temporary chat when access must be disabled. New portable imports are marked locally, so their old exchanges are not taken as a fresh edit instruction. This marker is retained in local branches and omitted from chat exports. Older imports may lack it.

Automatic memory only considers the current user message after a complete chat, research or canvas answer. It skips private sessions, local arithmetic, standalone media actions, refusals, interruptions, likely credentials and inputs over 4,096 UTF-8 bytes. The credential filter is a precaution and can miss sensitive text. Changing a background service, credential or proxy during a response invalidates the pending choice. Switching settings cannot recall a request already sent.

The entry list loads 24 items per page. Use search to find words in the body, title or tags. SQLite substring matching folds ASCII case. Open **Nearby devices** to choose individual unscoped notes for a transfer. Their selection is independent of model retrieval.

Model preparation does a separate bounded local lookup. It scans recent eligible storage in each enabled notebook, up to 8,192 records or 16 MiB of encoded data. It keeps at most 96 notes or 16 documents and returns at most 1.5 MiB of records per notebook. The agent SDK then selects the final context. Tools can perform another local lookup using a more specific query after an initial response. The user sees a notice when the scan reaches a size limit. These lexical searches can miss synonyms, conflicting values and records far back in a large collection. The [ongoing-chat lookup](history-recovery.md) uses separate limits for earlier messages in the same chat.

## Limit tool discovery and network paths

Use [web tools](web-routing.md) to control search and reading independently. Public searches and trusted links use the same rules in either mode. New profiles allow both during synthesis. Disabling a reader, disabling follow-up tools or requesting no web access narrows the menu. Research with extra model calls can still require a plan review.

Enter comma-separated **Discovery keywords** in an MCP service. A match anywhere in the first 6,000 characters of the current request makes that server eligible. The check is local and case-insensitive. A blank field keeps the server eligible whenever tools are enabled. Vey considers all eligible servers in preference order, with at most three simultaneous discoveries and an eight-second deadline for the group. A server with an unfinished page traversal, duplicate method names or an oversized catalog is unavailable for that turn. Other complete catalogs remain usable. The group admits up to 128 servers and 3 MiB of serialized catalogs. Exceeding those group limits stops preparation with an explicit error. The active set includes all eligible functions up to the 128-function limit. Add exact original names under **Excluded MCP tools**, one per line, to omit particular operations. Inspect a server separately with **Check connection** when it needs a longer startup time.

A validated, complete modern catalog can stay in process memory while every page remains fresh according to its [MCP caching hints](https://modelcontextprotocol.io/specification/2026-07-28/server/utilities/caching). The earliest page expiry wins and no list lives longer than five minutes. All lists are treated as private and separated by thread, endpoint and credential revisions. The host skips this reuse for private chats, legacy sessions, missing or malformed hints, partial traversals and servers that require list-change notifications. A call failure invalidates the cached definitions for the next turn. The host never replays the failed call. Empty caches refresh only on demand.

Open **Settings → Proxies** to route built-in web search and page reading separately, including through the bulk editor. DuckDuckGo receives the query when built-in search is used. The built-in reader contacts the approved site. A hosted reader receives the approved full URL. The two built-in HTTP operations carry no model key. The automatic DeepSeek API path uses the chat account and proxy only at the official DeepSeek origin. An explicitly configured search provider uses its own profile. If the assigned proxy is missing, the request stops. A direct retry after rejected proxy authentication requires an explicit choice for that route. Direct requests follow the device network.

## Offline regression checks

Run `tests/apple-host/run.sh`, `tests/apple-settings/run.sh` and `scripts/test-store.sh`. The host fixtures cover scoped and expired notes, catalog isolation, paged lists, ignored and late descriptions, unavailable tools, incomplete worker responses and 4K, 8K and 24K synthesis projections. See the [local host harness](../tests/apple-host/README.md) for limitations and the frozen [1.0.2 evaluation](../tests/research-quality/README.md) for comparison. The live media path has a separate [readiness guide](media-readiness.md).

## Choose what happens after an explicit decline

**Settings → Services → Select the next model after a refusal** changes this chat's model for a future message. It starts off in public builds. A structured refusal ends the current request. Vey never infers a refusal from an ordinary sentence. With this option enabled, the next active model in priority order becomes the current chat's selection. The last entry has no successor. A manual change during the response, a removed service or a changed proxy can cancel the selection.

The next message requires destination review, even if a route was previously approved. A different provider can receive earlier visible conversation text with the next message. Start a fresh chat if you do not want earlier messages included. Cancelling keeps the draft. Network failover before an answer begins and a backup credential after a quota error are independent settings.

## Tool visibility in ordinary chat

[Chat tools and sustained thinking](sustained-turns.md) explains the per-capability controls, connected services, exact MCP method exclusions and the separate time, output and tool budgets. The phrase used to ask a question cannot activate an otherwise disabled function. Enabled tools can be combined in ordinary chat. Each action still needs the appropriate authority. Local-only chats exclude external services.

See [per-model capacity](context-windows.md), [media authorization results](../tests/media-routing/README.md) and [service selection](web-routing.md).
