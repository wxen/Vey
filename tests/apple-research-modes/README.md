# Research settings and library selection

Run `bash tests/apple-research-modes/run.sh` on macOS with Xcode, Python 3 and a local checkout. The script compiles the production C++ provider and tool code, Swift agent, SQLite store, research planning and confirmation logic in a fresh temporary directory. A memory-only responder records serialized requests and rejects any credential use. These tests use synthetic data and do not approve a network transfer.

The approval fixture takes the real selection, model change, send, review and plan snapshot code from Session. It replaces unrelated persistence, device side effects and application startup. The user interface is compiled but never mounted. The agent exercises real storage and request projections independently. See the [interface checks](../apple-ui/README.md) for what is tested in a simulator.

The preference fixture includes the production voice-revocation path with an in-memory observer. Changing reasoning depth alone keeps active dictation alive. A combined language and depth edit or a service change revokes it without changing the research draft.

## Keyboard updates before dispatch

The staged request checks replace the draft at the last preflight callback. They verify the actual serialized bytes, number of requests, SQLite writes and draft state. They include trailing spaces, a newline, changed internal whitespace, canonically equivalent Unicode with different bytes, real edits and deletion. Separate cases keep temporary, reviewed and attached drafts exact. These checks inject an edit deterministically. They do not measure a physical keyboard's timing.

## Worker instructions and lookup reviews

The request fixture verifies the scoped Flash instruction only for an explicit count of three on the eligible official route. It checks all three topic strings, Unicode source text, the reasoning field, effective limits, partial output exclusion and preservation of the main response. It also checks that changing the model, endpoint, sources, angle, count or effort, or using the ordinary chat path, retains its original projection.

The lookup tests distinguish private sessions, strict review, an earlier opt-out and unknown public material. Exact publication URLs through a current review remain subject to the original source and permission rules. Only fictional requests are used.

## Controls

- Eighteen request sequences check compatibility, extended and fast analyses, custom limits, single answers, synthesis, a mixture of incomplete and completed workers, refusals, interruption and cancellation. Empty terminal reports still contribute reported usage. A partial answer includes a sentinel that must not reach synthesis.
- Six [pinned synthetic questions](../research-schedules/design/cases.json) retrieve 22 of 31 documents automatically. The user-opened local chooser offers nine more. Automatic retrieval stays at 22 before and after opening the chooser. These are diagnostic cases. [Ambiguous names](../apple-research-inputs/precision/README.md) can produce unrelated suggestions. No suggestion is automatically selected.
- A two-record case with identical titles plus an out-of-scope control checks exact IDs and the actual worker request, final projection and follow-up tool. Temporary chats and disabling documents prevent use of the chosen library. Invalid sets, edits with the same timestamp, expiry, changed scope, deletion and revocation interrupt the request.
- A follow-up without the original keywords still carries eight chosen records and one current attachment in the presence of five matching older files. The tool prioritizes the chosen library over historical files. A tight budget with eight long titles must fail instead of silently dropping a chosen record.
- The approval lifecycle checks 65,536 and 65,537 UTF-8 bytes in mixed scripts, changing the draft or model during preflight, turning knowledge off and back on, and revising documents while the review is open. A stale selection preserves the draft, attachment and pending analysis setting. A stable selection consumes the mode once.

These cases establish transfer scope and settings under the fixture. They cannot establish that a provider honors the ceiling or that the model reasons correctly with the supplied excerpts.

## Longer conversations and web permissions

The [capacity checks](ContextChecks.swift) exercise a staged draft, an actual store read, compatibility filtering, attachment-driven effort, output reserves, saved notes, before-send and explicit post-error approvals, a tool continuation, and a request with 1,000,000 estimated input tokens. The QA models use synthetic hostnames. The [web checks](WebChecks.swift) use local synthetic responses only. These are separate checks from live inference.

## Conversation and network policy regressions

New checks exercise ordinary inventory and source access, dynamic worker counts including zero, anonymous in-memory search and read fixtures, stale sheet IDs and saved routing revisions. They verify that an automatic plan with exhausted analysts can keep its original primary request without using a partial report. A provider refusal still stops that path. The terminal DeepSeek fixture retains the user message, prior visible dialogue and structured outcome text while rejecting extra tool calls.

Search and page reading share a per-turn transport allowance with manual pre-search. HTTP 429, cancellation and simultaneous proxy-path reservations all have controlled outcomes. The host verifies that a permission covering a sensitive search cannot grant a subsequent page read. A text attachment can still require review when it is outside the twelve most recent messages but present in the model input. Recording prior status or a cosmetic style preference alone does not request a second confirmation.

These are local Swift and C++ checks. They require no live account or device and do not measure a model's reasoning quality.

The ordinary DeepSeek reader fixture also checks the advertised schema on a real serialized request. It exercises exact resolution through two reorderings, same-batch rejection, expired and wrong-account references, mixed parameters and transition back to typed addresses after individual approval. A previously submitted file keeps its review boundary even when the latest question has no attachment. The input preparation test checks that a user changing the draft during review cannot carry an authorization to that draft.

## Live tool counts

The [receipt tests](Receipts.swift) compare the number of functions on the first serialized request with the counts available in reply details. They exercise an ordinary local model, a disabled menu, a successful calculator call, a denial, an unavailable operation, no-record controls, interruptions and a changed recipient. The [device test](../apple-ui/Smoke.swift) also compares the visible numbers before and after disabling the calculator, using an on-device HTTP fixture.

## Note search during a reply

[Tool availability](Integration.swift) compares the first selection, preview, delivery review, system instructions, bindings and a late proposal after disabling the separate lookup. The [file case](Receipts.swift) verifies that a chosen correction can still accompany a file. The [approval lifecycle](Review.swift) covers changing the preference twice while a document review is running. [Backup](WebChecks.swift) and [context](ContextChecks.swift) cases compare the review text with the receiving model's access. All use in-memory replies.

## Billing and replay

The Responses fixture sends a structured credit failure inside a successful HTTP exchange. When the operator configured a backup credential, a fresh answer can try it once. A failed backup, missing backup, unrelated error message, visible output or completed tool operation must not trigger another attempt. This also exercises the buffered response form. No real service is contacted. The separate [web budget checks](../apple-page-budget/README.md) cover continuation near the input ceiling.

## Calendar windows

The native reader has its own review step. These checks decline every valid request before system access and verify that a malformed interval never prompts. A repeated call ID cannot create a second review. The tests cover the original 90-day limit, offset variants, device-local time, missing and repeated hours, a half-hour shift, a skipped day, leap dates, extreme years and the order of events across a clock change. No real calendar, appointment or permission grant is needed.

## Automatic note receipts

The fixture checks the production maintenance path with synthetic content and a local SQLite store. It verifies a single request with the current user message, default prompt and output limit. An output-limit stop, an empty result, declined extraction, explicit abstention, local rejection, a new note and a verified duplicate have distinct diagnostic outcomes. The tests also cover ordinary short calls, cancellation, changed routes and disabled or stale diagnostics. All displayed labels must remain separate from input text and stored messages.

## Output limit evidence

The ordinary Flash checks distinguish a verified reasoning-only length stop from a partial call or partial text. They exercise the smaller of the configured input budget and the remaining window, including an exact fit and a one-token overrun. A reported total that conflicts with input and output suppresses the suggestion. The original error, usage and request count remain unchanged. All cases use the local fixture.

The search checks use the strict native parser. They distinguish an ordinary empty list, partial success, rejected results, structural errors, a root provider error and a failed page. Rejected URLs and text cannot appear in the diagnostic or the tool result. The menus also exercise the ordinary URL instruction with web tools present, absent or removed for a turn.
