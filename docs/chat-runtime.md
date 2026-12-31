# Conversation runtime

This guide follows the current source. Published versions can have different limits.

## Ordinary turns

Configure a chat service and send a question. The regular agent can search, read a public page and calculate in one conversation. It can choose no tools. Enabled notes, documents and specialist capabilities depend on the active profile and the platform. Asking for an inventory does not activate a different set. A provider reporting a capability in text is not proof that an operation ran. Use the actual result or the activity receipt.

The [tool switches and sustained budget](sustained-turns.md) belong to the selected user configuration. The host filters disabled, excluded or ineligible services and tools, then sends the vetted definitions in stable order. Exact connector exclusions use the original method name before aliasing. Negative instructions in the current question can narrow access. Use the [web settings](web-routing.md) to turn off search or reading explicitly. An attachment or worker report cannot grant access.

With a new profile, sending normal text in a new conversation uses the intended model without a route sheet. A short public search or trusted public link can run without a separate decision. The user can enable stricter confirmation. A route receipt for an existing conversation is local to that device. It excludes the secret itself. A changed destination, account revision or proxy, or legacy history without a matching receipt, can require a new decision. Cosmetic display names do not establish a new account. Cancellation does not approve another pending sheet. A separate tool server retains its own permissions. Private chats, saved or sensitive inputs, attachments, writes and paid media retain additional checks. Existing stricter preferences persist after upgrade. See [shared client compatibility](../platforms/shared/README.md) for older empty web selections.

## Per-message scope

A typed request such as “Do not use the web”, “不要浏览网页” or “ウェブを使わずに” removes the standard web search and page reader for that turn. A selected three-angle review can still run without a search. The next question uses the configured tools again. The model still receives the question. For a durable restriction, use the web settings and disable any separate connector that can perform its own lookup. Free text alone cannot cover every phrasing or third-party alias.

The host recognizes a small set of direct requests in English, Chinese and Japanese. The controls narrow access for one message. A request to edit the next passage can carry a saved-note exclusion into that passage. They leave the global preference and existing chat history unchanged.

| Request | Behavior |
| --- | --- |
| Do not use my saved notes | Skip saved-note input and recall for this message. The visible conversation can still be used. |
| Do not remember this | Skip the optional extraction request and automatic note save. It does not delete a message or change normal chat persistence. |
| Use only this message | Do not supply previous turns, older page attachments, checkpoint, saved instructions or library notes. Exclude network helpers and extra analyses. The selected chat service can still receive this message and explicit current attachments. |

Ordinary topic changes are not deletion requests. Quoted text may be the subject of an editing request. These language cues are a convenience, with known limitations in ambiguous or quoted input. Use a temporary chat and explicit controls when you need a specific privacy boundary.

The host passes a stable wording choice into both preparation and context estimation. The decision profile is the default. The exact Messages model identifier claude-sonnet-5-6 uses the attribution profile. It pays particular attention to changes and to the speaker behind each claim. Neither profile changes the service's reasoning field or permits additional tools.

All supported platforms present the same local arithmetic expression to a model. The host validates the expression and runs a bounded calculator. It supports decimal and exponent notation, parentheses, percentages, powers, absolute value, square root, floor, ceiling, nearest-integer rounding and bounded minimum or maximum. A calculation failure does not become a number. Existing offline calculator controls remain separate.

When enabled, `local_time` takes an empty object and reads the device clock only when called. Apple, Android and Windows return the local Gregorian `date` (YYYY-MM-DD), English `weekday` and 24-hour `time` (HH:MM:SS) from a single instant. The result omits location, appointments, UTC offset and time zone name. Calendar access has its own setting and permission.

## Calendar time ranges on Apple devices

On iPhone, iPad and Mac, the built-in calendar reader accepts two complete timestamps with seconds. For device time omit the zone on both boundaries. Otherwise specify UTC or a numeric offset on both. The interval must be positive and fit within 90 elapsed days. A local time that occurs twice or does not exist during a clock change needs an explicit offset or clarification. The app rejects a calendar interval it cannot represent reliably before it asks for approval. This includes intervals crossing Foundation's skipped dates at the Gregorian transition.

The approval lists the start and end in chronological order with a UTC offset for each endpoint. Expand **Request details** to inspect the native function name and the complete resolved parameters. The reader keeps those instants and the original clock basis while the approval is open. An approval applies to one read. System permission is also required. Disabling Calendar still removes the built-in function. A remote tool retains its own schema, destination and authorization. Reading public pages remains restricted for the rest of a turn that reached calendar review.

A successful built-in read can return up to 100 event titles and times to the selected model. Device-local queries report local event times without a zone identifier. Repeated wall times can include an occurrence number. Events crossing a clock change can include elapsed seconds. Explicit-offset queries continue to return UTC. No calendar query is needed for the device clock tool.

## Correct a match without changing the whole notebook

Vey 1.7.0 supports [excluding a single saved note](note-scope.md) in the current chat. The choice applies before recall ranking and to later memory searches. Previous turns and summaries can still include excerpts. The default tool menu remains available when other eligible notes exist.

## Correct a tool call

After a built-in calculator reports an error, the app can return a [short suggestion](https://github.com/wxen/mcp-tools-sdk/blob/3ec3f181a2c56eeb10a67301fa9d3a3d1e5c682a/docs/integration.md#local-execution) in the failed tool result. Grouped digits, invalid functions, zero divisors and out-of-range values may need different changes. Vey never silently turns `1,234` into a different number. A correction requires a new model proposal within the current limits. A remote tool with the same name retains its own responses.

A remote tool can ask for exactly one of two alternatives, such as an ID or a query. Vey checks the proposal against the same definition supplied to the model. A definite mismatch returns a short, fixed explanation with that call ID. It consumes the proposal budget and does not prompt for an operation that cannot run. If budget remains the model can submit corrected arguments with a new ID.

Unresolved schema constraints keep the normal permission and server checks. An invalid schema or exceeded validation limit remains an error. This applies to bound remote MCP calls. A local correction grants no permission for a later operation. See [MCP validation](https://github.com/wxen/mcp-tools-sdk/blob/70fbef83de49fb1bb385a267676270c102261b9e/docs/integration.md#alternative-argument-shapes).

A tool-only response can carry padding from a service. In eligible ordinary web follow-ups, spaces, newlines and paired CRLF alone do not count as an answer. Vey still charges the original representation against the existing context budget. Visible content, a refusal, cancellation or a change in permission retains its own handling.

## A web request

1. Resolve one service for the requested operation. Never turn an unavailable choice into permission to contact another provider. The official DeepSeek automatic route shares the selected chat key and network policy. A model name alone cannot activate it.
2. Check the operation, arguments, scope and actual receiver. For automatic page reads, bind the public link to the current message or an approved source in the current turn. A guessed address on the automatic DeepSeek path can return a local correction to the model. It does not start a network request.
3. Account for the request when it is dispatched. One user question shares up to two DeepSeek searches and two page reads across all model rounds and independent analyses. A dispatched failure consumes a slot. Vey does not change the device proxy. Explicitly configured direct fallback can expose the originating address. Windows and Android do not retry a DeepSeek web request directly.
4. Report only events that have happened. Search result counts come from the actual response. Only a matching result can trigger the wording that a returned page is being opened. The local status driver does not send individual results, page addresses or the private model state to a narrator. No progress timer starts a new search.
5. Normalize results and recheck enabled evidence before continuing. Ignore unstructured control syntax as an executable action. On an eligible DeepSeek final request, the transport uses the original user question and validated public outcomes as data, preserving the previous visible chat and user preferences. No tool schema, call ID or private continuation state is sent in this closing projection. The host rejects a later attempt to run another operation.

If the official DeepSeek model proposes only functions missing from a nonempty tool menu, no missing function can trigger a permission or discovery request. The primary agent can use a remaining round to answer from the available evidence. A repeated proposal in that final response cannot run. A malformed call, missing approval, revoked source, provider refusal or exhausted budget never grants a new capability.

These are application dispatch limits. The provider can meter tokens, search and page reading separately. The Apple fallback and the hosted tools all need a network to reach new online sources. Local arithmetic, history, notes and eligible document search can work offline.

### From a search result to a source

On the automatic same-account DeepSeek path, an eligible ordinary question without an address can use a short page reference. Each labeled result carries its full URL and a local name such as `p1`. The reader accepts one `ref` from already delivered results. A label keeps its meaning when a later list changes order. It cannot be guessed in the batch that created it, inherited from a worker, carried into a new question or used to authorize a different service. The provider receives the checked HTTPS address. The label has no value outside this turn.

A supplied address, separate provider or reviewed source uses the ordinary `url` interface. If a public query needs individual approval, the next round can switch back to reviewed URLs. Prior permission for that query does not also authorize reading a page. Failed references stay local. A title or snippet alone does not establish that the model saw the body.

## Separate analysis

A focused request can run through the main agent alone, including in research mode. A request for distinct lines of inquiry may add two or three analyses. A manually selected count takes precedence. All analyses share the per-message web budget. A worker limit includes all generated tokens the provider counts, so a small limit can end before a usable answer. Incomplete reports cannot be compressed into facts.

If all automatic workers finish solely by exhausting their output limits, the main agent can use its already planned request without the unfinished reports. The same principle covers an eligible count-only plan with an approved main request and a single tool-free answer. The host does not silently rerun workers or turn a refusal into an additional generation. The [research controls](research-plans.md) explain per-platform defaults and manual plans.

## Changes while sending

Apple stages a normal message before model dispatch. A late keyboard callback may add leading or trailing whitespace as the composer loses focus. An ordinary, unreviewed text-only chat may proceed only if trimming gives exactly the same outgoing UTF-8 bytes. A changed question stays in the composer, with a short notice that it was not sent. The client never submits the replacement automatically. Attachments, temporary chats and explicitly reviewed sends keep the exact staged draft check.

## Timing and accounting

Android and Windows keep short reads without a line ending in a bounded buffer. An SSE event boundary can be processed as soon as it arrives, including a carriage return, a split CRLF or the end of the stream. Transport accounting and cancellation still run on each read.

An eligible ordinary stream on Android or Windows can leave a short burst queued when the provider pauses between reads. The sender keeps ownership until a host callback claims a matching prefix. The first visible text, normal 8,192-byte flush, tool transition and terminal response retain their usual delivery path. A delayed callback may present up to 8,191 bytes after a short pause. The 24 ms timer is a scheduling target. A busy host can wait for the next ordinary flush.

The host holds a request ID and a ticket. A delayed Android callback whose ticket has changed returns to the tail of the main queue before attempting delivery. Windows drains older messages first. Cancellation, a changed revision, an obsolete ticket or a failed content check prevents a claim. Android can use an idle worker for a large pending check. Ordinary requests keep their original capacity of four running and 32 waiting. Two independent permits bound the optional work. The sender accounts for a claimed prefix exactly once and retains the full response for storage.

While a reply streams, the shared renderer appends plain text and keeps earlier text nodes in place. Long replies start a new node at a text boundary. This keeps an existing selection in the partial reply stable as new text arrives. A tool-stage reset or revocation discards the transient view. When the turn finishes, the normal message renderer takes over.

Apple prepares the normalized message, one-turn policy, research plan and narrowed settings once per synchronous send. The original draft remains available until staging or submission succeeds. This is an immutable local value. It is never reused across sends, after a review sheet or to authorize later tool calls. A new check validates the current destination and evidence before dispatch.

A local waiting state starts on submission. Indentation remains attached to the first printable passage. Blank chunks cannot clear progress, and a whitespace-only result is not a successful answer. Selected route, transport dispatch, first response headers, first stream event and first visible answer are different milestones. On Apple, enabling diagnostics makes these measurements available for ordinary non-private turns. In eligible Apple chat sessions the client can reuse a transport for the same account and proxy. A scope or credential change separates sessions. Private turns do not opt in. No background ping contains the chat credential.

The main Apple agent accounts for a terminal response before evaluating an empty answer. An explicit output-limit event can explain an empty result. An unspecified interruption alone cannot. In temporary conversations the agent skips preparation and transport diagnostic events.

The cache is controlled by the service. An identical prefix and unchanged tool ordering can help. They do not guarantee an immediate cache hit. A response can contain an explicit zero, a positive count or no reading. Do not derive a cache-hit rate from an incomplete group. A cache write and an input miss are different facts. In developer diagnostics each model response can carry its own hit and miss readings. A shorter prompt may cost less even with fewer hits.

When a manual research plan uses search excerpts, Apple marks a shortened search response separately from local cuts. A title or excerpt limit applies only to its matching source. The host charges these annotations to the same input budget and drops the annotation if its source is left out. The review covers material actually sent to the workers. The final synthesis may receive a smaller selection.

## Closing a web exchange

On Apple devices, a hosted search that the decoder marks as truncated keeps that warning when the model receives the result. A regular result stays an array. A flagged batch uses an object with the same rows in `results` and `truncated` set to true. That signal applies to the response as a whole. Row-level `shortened` still describes local clipping. Neither signal says which portions are missing. It can be useful to inspect an original page before relying on an apparent exception or a general rule.

The host charges the assistant proposal, result envelopes, current tool menu and earlier messages before continuing. When space is tight, a valid public page may be shortened at UTF-8 boundaries. Each shortened page retains both ends, its locator and a visible marker. Search snippets, refusals, short replies, other tools and earlier history remain intact. If the immutable data cannot fit, the turn stops. A locally fitted excerpt is not a claim that the entire page was read.

A depleted web batch can still answer. A single unsuccessful proposal leaves room for a correction. Repeated unsuccessful built-in web rounds or a long read that fills the input can lead directly to synthesis on supported routes. This never adds a compulsory model call to an already completed answer. The [Apple fixtures](../tests/apple-page-budget/README.md) and [shared coordinator tests](../platforms/shared/tests/engine.cpp) exercise both JSON and streaming responses.

On supported direct Responses models, Vey moves its unchanged guidance to the first developer input. It keeps the tool list stable and uses `tool_choice=none` to close a turn when the menu fits. A short prompt can still have zero cached input. No synthetic padding, artificial warm-up, storage extension or background model call is required. See the [OpenAI caching guide](https://developers.openai.com/api/docs/guides/prompt-caching) and [SDK accounting contract](https://github.com/wxen/ai-providers-sdk/blob/main/docs/responses-cache.md).

A structured Responses credit error can arrive in a stream with HTTP status 200. The parser recognizes the error envelope, without interpreting a sentence in an answer as an account signal. Apple can try a configured backup key once while the attempt is safe to replay. Visible output, completed operations, an interruption after a tool or cancellation prevent automatic replay. Shared hosts report a distinct balance error and do not silently change accounts. A missing usage receipt is unknown.

## Verification

- [Apple state and web checks](../tests/apple-research-modes/WebChecks.swift) exercise restored destinations, synthetic queries, exhaustion and stale grants.
- [Apple transport](../tests/apple-transport/README.md) uses a loopback fixture, an in-memory proxy substitute and server timing. It cannot predict end-to-end iPhone network latency.
- The [native shared checks](../platforms/shared/tests/engine.cpp), [consent renderer](../platforms/shared/tests/grants.cjs), [orchestration](../platforms/shared/tests/orchestration.cjs) and [progress checks](../platforms/shared/tests/progress.cjs) use synthetic responses. Local test profiles cannot attest to store binaries or the availability of any live service.
- The set of test cases and deterministic controls can establish specific behaviors. They cannot guarantee the capabilities, initiative or reasoning quality of another client or model.
