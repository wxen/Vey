# Research settings and library selection

Run `bash tests/apple-research-modes/run.sh` on macOS with Xcode, Python 3 and a local checkout. The script compiles the production C++ provider and tool code, Swift agent, SQLite store, research planning and confirmation logic in a fresh temporary directory. A memory-only responder records serialized requests and rejects any credential use. These tests use synthetic data and do not approve a network transfer.

The approval fixture takes the real selection, model change, send, review and plan snapshot code from Session. It replaces unrelated persistence, device side effects and application startup. The user interface is compiled but never mounted. The agent exercises real storage and request projections independently. See the [interface checks](../apple-ui/README.md) for what is tested in a simulator.

## Controls

- Eighteen request sequences check compatibility, extended and fast analyses, custom limits, single answers, synthesis, a mixture of incomplete and completed workers, refusals, interruption and cancellation. Empty terminal reports still contribute reported usage. A partial answer includes a sentinel that must not reach synthesis.
- Six [pinned synthetic questions](../research-schedules/design/cases.json) retrieve 22 of 31 documents automatically. The user-opened local chooser offers nine more. Automatic retrieval stays at 22 before and after opening the chooser. These are diagnostic cases. [Ambiguous names](../apple-research-inputs/precision/README.md) can produce unrelated suggestions. No suggestion is automatically selected.
- A two-record case with identical titles plus an out-of-scope control checks exact IDs and the actual worker request, final projection and follow-up tool. Temporary chats and disabling documents prevent use of the chosen library. Invalid sets, edits with the same timestamp, expiry, changed scope, deletion and revocation interrupt the request.
- A follow-up without the original keywords still carries eight chosen records and one current attachment in the presence of five matching older files. The tool prioritizes the chosen library over historical files. A tight budget with eight long titles must fail instead of silently dropping a chosen record.
- The approval lifecycle checks 65,536 and 65,537 UTF-8 bytes in mixed scripts, changing the draft or model during preflight, turning knowledge off and back on, and revising documents while the review is open. A stale selection preserves the draft, attachment and pending analysis setting. A stable selection consumes the mode once.

These cases establish transfer scope and settings under the fixture. They cannot establish that a provider honors the ceiling or that the model reasons correctly with the supplied excerpts.

## Longer conversations and web permissions

The [capacity checks](ContextChecks.swift) exercise a staged draft, an actual store read, compatibility filtering, attachment-driven effort, output reserves, saved notes, before-send and explicit post-error approvals, a tool continuation, and a request with 1,000,000 estimated input tokens. The QA models use synthetic hostnames. The [web checks](WebChecks.swift) use local synthetic responses only. These are separate checks from live inference.
