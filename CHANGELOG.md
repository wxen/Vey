# Changes

## Unreleased

- On Apple devices, [turn off further note searches](docs/note-scope.md#choose-when-apple-devices-can-search-notes) while keeping the first selection. Show the scope on an existing send or model change review.

- Keep [one complete copy of a repeated local note](docs/note-scope.md#multiple-searches-for-the-same-note) in eligible batches. Run each search and retain its own result. Keep the original allowance for the next model request.

## 1.9.0 Candidate · Build 24

- On Android and Windows, let the selected model [search eligible saved notes](docs/note-scope.md#let-the-model-search-during-a-reply) during an ordinary answer. Reuse the existing note permission, keep a separate Tools switch and distinguish later matches from the initial selection.
- Preserve the short streaming updates for an unused note lookup. Discard a waiting update when the note permission changes.

- On Android and Windows, finish a [fresh page check](docs/web-routing.md#a-pair-immediately-after-a-successful-read) through the same fixed proxy. A successful second read can now reach the model without a spurious permission error.

- Check [grouped DeepSeek lookups](docs/web-routing.md#before-sending-a-group-of-lookups) before spending a search or page read on Android and Windows. Keep valid refreshes within their original allowance.

- On Android and Windows, [review the correction for the current conversation](docs/note-scope.md#review-a-correction-while-sending-a-text-file) alongside other selected notes. Keep the draft and attachment if memory is disabled before sending.

- On Apple devices, carry a sidebar search into the library. Preview a distant result before choosing whether to load all newer messages.
- Keep the database version unchanged when reopening an initialized store so an active writer can coexist with a new reader.

- [Find saved messages](docs/history-search.md) beyond recent previews. Show the matching phrase and its surroundings. Search phone and desktop history locally and page through starred messages on Apple devices.

- On Apple devices, [include a verified correction](docs/note-scope.md#include-a-correction-with-one-text-file) in a single text-file reply from the existing review. The draft, saved notes and automatic matching rules stay unchanged.

- Allow one [fresh page read](docs/web-routing.md#when-the-model-checks-the-same-source-again) when an ordinary DeepSeek reply asks twice for the same page immediately after a successful read. Keep both call IDs and the existing budget.
- Reject incomplete JSON input with trailing zero bytes before accepting tool arguments.

- Explain when a search provided [no automatically readable link](docs/web-routing.md#correcting-a-reference). On Apple devices, keep a verified unread-page notice when the app blocks another search at the local limit.

- Explain rejected local calculations with a short correction for that kind of error. A malformed expression never runs again by itself.
- If a model supplies an exact, verified result URL to a reference-only reader, the rejection can identify the corresponding reference for a new proposal. The rejection itself never opens the page.
- Flag a [partial list of links](docs/reply-sources.md) without displaying any excluded address.
- On Android and Windows the existing [answer from search results](docs/web-routing.md) switch can finish an ordinary chat after two complete automatic searches in the same response and one verified DeepSeek Fetch 404. Both search results must have reached the model.
- During a long streamed reply, [show a later data arrival](docs/chat-diagnostics.md#a-response-can-start-before-text-appears) only after receiving it. Restore a pending Android or Windows notice on return. Show waiting and approval phases in an enabled iOS Live Activity.
- On Apple devices, [identify unread pages](docs/chat-diagnostics.md#a-local-notice-for-an-unread-page) even after two searches or two failed reads, while preserving the existing source and permission checks.
- Reduce temporary copies when writing large replies. Keep message order, transaction rollback, search and deletion behavior.
- Append the previous tool receipt after the current user message on Apple devices. Keep a [longer shared prefix](docs/chat-diagnostics.md#reusing-a-longer-follow-up) on the next turn without saving the receipt in chat history.
- Mark a [clipped attachment preview](docs/attachments.md#what-the-model-knows-about-a-long-attachment) in ordinary Apple chats when the request has room. Mention document lookup only if available.
- Preserve [Messages cache counts](docs/chat-diagnostics.md#when-a-relay-reports-two-sets-of-counts) when a service also sends compatibility fields. A later native zero is still a correction.
- On Apple devices, reopen the matching line of an unsent excerpt. [Fit multiple local lookups](docs/attachments.md#several-searches-in-one-attached-file) in the current file by combining overlapping passages or shortening their surroundings when possible.
- [Find a passage from your question](docs/attachments.md#find-a-passage-from-your-question) on any client. Review up to three local suggestions and adjust the selection before attaching it.
- When older messages no longer fit, skip automatic opening and related excerpts from earlier file messages. Surface the omission so a short prefix cannot silently stand in for a document with a later correction.
- Share repeated automatic [web lookups](docs/web-routing.md#when-the-model-checks-the-same-source-again) in one assistant message. Recheck a source when the model requests a fresh observation in a later message. Preserve both call receipts and existing limits.
- [Correct a saved note](docs/note-scope.md) in one conversation. Revisit the original from a later reply that used the correction. Review it before restoring it.
- On Android and Windows, preserve existing message rows while sending in a long chat. Keep following the live answer when the composer grows, and respect scrolling and text selection. Preserve a supported selection or visible line when streamed text turns into Markdown.

## 1.8.0 Preview · Build 23

- Review extracted text and attach a selection on all five clients. Keep the unsent original available for local restoration. Group identical Apple destinations without changing route approval.
- Use exact match locations and non-overlapping windows for Apple document tools and local research excerpts. Preserve document and permission scope.
- Extend the opt-out answer-from-search control on Android and Windows to eligible 404 responses from the official DeepSeek Fetch service. Reuse the approved model once and mark answers based on search excerpts.

- Compare exact public links in a completed answer with the [web results passed to the model](docs/reply-sources.md). Keep uncited results separate and omit the link list from saved chats and exports.
- Add [local table filtering and sorting](docs/reply-appearance.md#work-with-a-reply-table). Keep decimal precision, stable ties, clear date labels and the original reading order. Separate quotations from mathematical comparisons.
- Restore ordinary text drafts in saved Android and Windows chats during the same session. Preserve newer edits while a history read is pending. Clear stale copy feedback on a chat switch.
- Return local correction hints for invalid MCP argument alternatives. Keep permissions, request limits and server validation in place.
- Keep a weaker duplicate from displacing a distinct saved note. Preserve integer revisions in the agent SDK and compare full note text when duplicate candidates compete in the Apple client’s local database.
- Recognize spaces and line endings around tool-only messages in eligible web follow-ups. Explain when DeepSeek Fetch returns HTTP 404 without usable page text.

- Add Standard, Subtle and Headings only under Appearance. Use Subtle for unconfigured themes. Keep the reply source, speech and provider requests unchanged when switching weight.
- Preserve up to three levels of mixed lists, including numbered children. Read each item once.
- On Android and Windows, display settled single-line headings and emphasized paragraphs during generation. Leave active selections, code and unfinished links alone.
- Decouple the short synthetic dictation test from network pacing. Keep the real-time test and add an explicit early-stop check. No product recording timeout changed.

- Keep delayed chat exports bound to the selected conversation, format and preview. Retire stale copy and share prompts before handing text to the system. Ignore obsolete completion events after a menu changes.
- Select a continuous range of text across reply blocks on iPhone, iPad and Mac. Choose plain text or the original Markdown. Copy only the selection when present.

- Use link labels, visible prose, original list numbers and code bodies for local reading. Skip hidden destinations on recognized links. Exact copy, sharing and model requests keep their sources.
- Move Apple reply formatting to the pinned AppUI package. Prepare local readings away from the UI thread and discard a result if playback was stopped or replaced. Preserve the configured speech service's original request boundary.

- Keep reply headings on one line of Markdown even when the body starts without a blank separator. Preserve arithmetic operators, explicit emphasis, inline code and original copy text. Give lists a hanging indent and keep tables within the width of the reply.
- Use semibold emphasis and underline citations so they remain visible with a black accent.
- On Apple devices, distinguish preparing, receiving audio and early termination while holding the microphone. Retain one earlier transcript or correction during a reviewed retry. Show built-in tool names in the current display language.
- On Android and Windows, keep the read-aloud button still during playback and provide a stop control in the chat header. Release the settings lock before decoding a saved thread. Honor a late stop or a changed authorization at the next transport boundary.
- Apply a follow-up request to skip online tools before dispatch. Restore the configured menu for the next ordinary question.
- When two eligible notes have the same text, keep a pin or a matching label from the selected source. Show that source in the reply details and recheck it before sending.

## 1.7.0 Preview · 30 December 2026

- In ordinary chat, ask for the exact returned URL of a cited web record when a supported web tool is available. Preserve the original menu, review rules and research source labels.
- Distinguish a DeepSeek search with no admissible entries from a successful empty list. Keep the explanation local to the failed operation.
- Show the projected output limit beside an explicit thinking level on Apple devices when the request has one clear ordinary limit.
- On Android, avoid decrypting a verified recording twice during automatic transcription. Keep fresh authentication for manual retry and playback. Use a tested two-row CPU kernel in the optional Arm64 offline decoder.

- Let a short pending burst reach the renderer during a network pause on Android and Windows. Preserve its position behind already queued text, and discard a stale preview on cancellation or a route change.
- Explain a verified DeepSeek Flash output limit in ordinary chat. Keep the original question available for editing. Changing the limit and sending a new request both require user action.

- Distinguish an early stream read from visible text. Wait briefly before changing the label, retire it on cancellation and preserve tool progress. Ignore formatting alone when checking for an empty reply. Keep the original UTF-8 bytes of visible text and bound Apple preview work on long combining sequences.
- Respect explicit requests to avoid the web in ordinary chat and parallel review. Restore the configured web tools on the next turn. Keep local tools available throughout.
- Keep upstream and locally shortened research sources distinct across worker preparation, final synthesis and the Apple research review.
- Distinguish automatic note outcomes in the local Apple inspector when diagnostics are enabled. Leave the extractor, recipient, prompt and output limit unchanged.
- Carry the hosted search decoder’s truncation signal into ordinary Apple tool results and their final summaries. Keep source references and attribution separate from the warning.
- Explain a change in the cache prefix in reply details when a verified DeepSeek answer uses earlier tool results without the original tool list. Keep this diagnostic out of saved messages, exports and model requests. Make the Apple activity lines individually accessible and suppress the missing-result caution when the result is verified.
- Show the resolved start, end and UTC offsets before each Apple calendar read. Keep the original parameter preview under **Request details**. Support device-local whole-second timestamps, reject unavailable or repeated wall times before review and preserve elapsed time for events crossing a clock change.
- Keep selectable Mac reply tables stable while accessibility clients read the transition from streamed text. Preserve column names and link destinations.
- Let a new Apple dictation reserve storage while an earlier recording list or cleanup is scanning. Restart a stale list if the library changes.
- Explain a model service failure after confirmed search excerpts without mislabelling a failed search. Keep the HTTP status and avoid sending another request. Clarify unmatched search references on Apple platforms.
- Handle up to 60 seconds of AAC in the same-machine Mac dictation launcher. Keep earlier recordings intact and require text from every window before returning a result. The standalone HTTPS and live services retain their existing limits.
- Identify the system recognizer and the configured local service separately. Explain the Mac Whisper companion’s no-speech response in the composer and on retry.
- Keep the draft and separate recording feedback from the input field. Add configurable blank tap and hold behavior. Signal actual audio, silence, interruption and transcription separately.
- Save regular Apple dictation in a protected local library before file transcription. Preserve recoverable audio on failure and support playback, language selection, retry, explicit insertion and optional age cleanup. Add opt-in live text for compatible Nova-3 routes.
- In the optional Android Whisper build, save ordinary microphone and hold dictation locally before transcription. Keep the recording after a failed attempt and support reviewed retry from the draft or saved list. The standard Android build supports separate recording and playback. Regular Windows dictation can save audio for playback and in-process retry. Retain text-only system recognition as a separate option.
- Show a local notice above an Apple reply when a verified search delivered results and an attempted read returned no text. Keep it during local review and human-readable export without displacing chat history.
- Offer an explicit, reversible title insertion in saved note editors. The copy is visible before saving and never updates automatically.
- Let a supported first question finish with the received search snippets after a hosted read times out or cannot resolve its service address without returning any data. Show the missing-page notice. The switch in Tools starts on. The same model can bill one additional request.
- In reply details, separate searches with results from reads that supplied page text. Count usable excerpts after length limits. Keep the readout in memory and outside model requests.
- Offer one-step setup for the limited Tavily keyless trial in Android and Windows Tools. Keep the current page reader, respect explicit opt-outs and contact no search service during setup.
- Reduce the cost of ranking large collections of notes with the updated Agents SDK. Preserve the matching criteria, order and selected note text.
- Distinguish DNS, connection, TLS, timeout, HTTP and extraction failures for the Android and Windows device reader. Keep live tool counts for a completed reply even when a source excerpt was shortened.
- Read public HTTPS articles on the device in Android and Windows chat. New direct profiles offer it without a reader account. Keep existing settings, hosted routes, model proxies and explicit opt-outs intact. Require an exact public URL from the question or a delivered search result.
- Let Android and Windows users allow relevant notes for one selected model and route in ordinary chat. The separate switch starts off, clears on route changes and never authorizes a web lookup.
- Request final streaming usage on the bundled local text sample at its standard endpoint and in ordinary OpenAI Chat Completions on the official endpoint. Leave other gateways unchanged.
- Preserve text following an icon with a stray quote in its attributes, script comparisons or a nested navigation section. Flag unfinished HTML as partial. Update the vendored MCP Tools SDK to c99744e.
- Separate Restore and Delete in the Apple notebook with full-size touch targets on iPhone and iPad.
- Offer **Save and use** for an edited model on Android and Windows. Explicitly selecting the saved route restores eligible tools without repeated confirmations on ordinary messages. Previously saved history still needs review before changing recipients.
- Exclude an individual saved note from future recall in a conversation. Restore it from the note list or the notebook. A new local branch inherits the choice once. The original note and other conversations stay intact.
- Keep ordinary Apple chat sends intact when the keyboard commits only leading or trailing whitespace. A change to the outgoing bytes keeps the revised draft and shows an inline message. Reviewed sends still require an exact match.
- Read the text layer of an approved public PDF with the Apple built-in page reader. Keep page labels, mark partial results and report protected or unreadable files without a second request.
- Check reply generation separately from model discovery on Android and Windows. Send a single fixed sample to the saved remote model and discard its text. Service edits and navigation invalidate late results.
- Distinguish unread Apple pages from search excerpts. Show local extraction errors and retain known HTTP status codes without attributing the failed read to a source.
- Keep an Android or Windows reply in its original conversation even when a thread read finishes while the next request is starting. A late read no longer replaces a new draft or a more recent selection.
- Keep the typed question separate from attached text on edit and retry, including after a language change. Ask for a fresh attachment if an older record has no reliable boundary.
- Let supported Chat Completions and Responses services finish once after proposing only unavailable tools. Keep disabled tools disabled and use the existing turn limits and recipient.
- In reply details, distinguish tools offered to the model from proposals and actual starts. Keep these counts in memory and skip the readout when the client lacks evidence.
- Guard Apple notebook and document edits against newer local edits and received changes. Keep an unsaved draft open if another writer changed or deleted its entry. Prevent simultaneous automatic saves from duplicating the same note across database connections.
- Treat new Nearby messages as imported history, so prior text from a different device cannot silently control memory on a local follow-up. Preserve the origin of existing local messages when synchronizing a star.

- See [downloads and checksums](docs/release-1.7.0.md).

## 1.6.1

- Fix a keyboard-triggered loop in the Apple conversation view. Pace sparse text batches without postponing the first fragment, final content, cancellation or error delivery. Keep numeric ranges and multiplication signs intact and render bounded Markdown tables.
- Keep public reads in ordinary chat under the selected policy. Recognize public article paths and year intervals, keep sensitive input and strict preferences behind review, and avoid dispatching a guessed page.
- On Apple platforms, carry verified previous tool outcomes and a limited set of page hosts for one follow-up. Keep the visible transcript, source paths and earlier model messages separate.
- Add [reply diagnostics and prompt caching](docs/chat-diagnostics.md). Keep discovery and generation checks separate. Distinguish account credit failures from connectivity and preserve confirmed usage when a stream disconnects.
- When a user sets only the number of independent analyses, let the approved primary model finish once if every standard worker runs out of output space. Identify the missing reports and omit every partial answer.
- Keep the original research angles on the official DeepSeek Flash route. With an explicit standard count of three on Apple devices, ask each worker for one decisive finding or gap within the existing output ceiling.
- Let the main model cite any original excerpt that fits its actual request, including one that the independent reports omitted. Keep the list of sources a worker mentioned separate.
- Recognize specific publication numbers in public links. Explain why an online lookup still needs a review on Apple devices. Treat a recognized browser verification page as unread.
- Reserve space for a useful excerpt before opening another eligible public page on DeepSeek. If it cannot fit, mark it unread and use the remaining response with the results already received.
- Parse long histories without repeated sibling scans. Preserve the original request size, duplicate-key checks, depth limits and tool schemas. Track the final live voice usage receipt when the provider supplies it.
- Prevent duplicate automatic notes during simultaneous saves. Protect existing notes and manual duplicates. Keep generated excerpts within the approved follow-up budget.
- Support optional native Android symbols produced from the exact linked objects. Include a build-ID and segment check for the signed bundle.
- See [downloads and checksums](docs/release-1.6.1.md).

## 1.6.0

- Keep configured tools available in ordinary chat and show explicit exclusions. Reject incomplete MCP catalogs and keep unrelated complete sources usable.
- Keep earlier exchanges intact when multiple public pages fill the input. Preserve short results and source links, mark shortened passages and reserve a final answer when more lookups would strand the evidence.
- Reuse the initial developer message and stable tool definitions on supported direct Responses models. Show available cache read, write and ordinary input figures separately. Recognize typed balance errors even inside an HTTP 200 stream.
- Keep ordinary Apple drafts in memory by chat. Make the discard decision explicit for private content. Preserve independent navigation state through keyboard and alert callbacks.
- Maintain the reading position through history loads and rendered text changes. Bind speech controls to the playing reply and allow optional foreground auto-reading. Restore the Android renderer without replaying a shared draft or action.
- Bound the streaming queue and cumulative reply size. Decode large chat windows with fewer conversions. Add local [stress checks](tests/runtime-stress/README.md) and [budget regression tests](tests/apple-page-budget/README.md).
- See [downloads, operating systems and checksums](docs/release-1.6.md).

## 1.5.0 local preview

- Remove the logo from the chat home, add a black default accent and use white for the same accent in dark mode. Preserve custom themes and launcher icons.
- Show configured capabilities in ordinary chat and open tool preferences without discarding the draft. Keep discovery out of the preview.
- Expose sustained thinking beside the effort control. Let the primary model finish early, resume supported interruptions or stop at the selected budget.
- Distinguish automatic research from a fixed worker count. Offer voice turns when a chat service is ready without a live model.
- Show all ten service types in the macOS add menu.

- Respect explicit one-turn restrictions on saved context and automatic note extraction before sending. Keep quotes, instructions, tool results and visible status separate.
- Use the same bounded calculation function for agent work on all supported platforms. Preserve the separate offline calculator.
- Prepare the Apple send policy once per attempt and check it again after review. Keep returned page references local to a single question.
- Make ordinary public lookup and calculation available without a research-mode gate. Keep explicit tool restrictions.
- Bound the official DeepSeek web path across analyses and close a resolved tool turn without another dispatch.
- Keep routine text sends on the selected recipient across new chats. Recheck a changed account before handing it prior history.
- Record public progress, per-response cache evidence and Apple transport milestones. Respect interrupted and partial replies.
- See the [runtime contract](docs/chat-runtime.md) and [web controls](docs/web-routing.md).

## 1.3.0 · 24 December 2026

- Connect a [same-device model](docs/local-chat.md). Keep branches on the local route and exclude remote helpers and automatic fallback. Start a new conversation before changing to an online model. On Apple devices, recheck the voice destination on selection changes and stop stale capture, playback and live work.
- Install more than one connector and scope each installation to its publisher. Validate raw catalogs with a shared C++ reader and check both bundled copies before publication. The bundled directory includes Local Text and Sub2API. Credential checks on Apple devices use transient access before saving.
- Check selected notes and documents again while a request is waiting. Stop later dispatches on a revoked source. Existing messages, earlier transmissions and intentional copies have separate lifetimes. See the [Apple evidence tests](tests/apple-evidence/README.md) and [other hosts](platforms/shared/VERIFICATION.md).
- Keep Japanese question terms in crowded note searches and avoid treating some Chinese and Japanese fallback words as names. See the [independent verification](tests/apple-recall/localized/followup/README.md). Update agents-sdk to 1.0.3 without changing the general instruction.
- Recheck the operating system before offering an icon change. Include the offline license notices on Apple devices and verify packaged Unicode data notices on all platforms.

## 1.2.0 · 24 December 2026

- Review and edit notes supplied with the initial message. Choose one to three research angles, inspect source excerpts and identify excluded incomplete reports.
- Preview supported model effort fields and confirm the next model after an explicit stop. A stopped message is never automatically sent again.
- Pin provider and agent revisions for identifier-aware retrieval. Record the original [independent response trial](docs/initiative-trial.md) and [retrieval measurements](docs/recall-precision.md).
- Add operator-run Mac examples for [local text](examples/local-text/README.md) and optional [Simplified Chinese dictation](examples/local-voice/measurements/zh-hans/README.md). Both are separate from the app downloads.

## Companion updates · 24 December 2026

- Added a separately run Whisper transcription adapter and a Pipecat voice pipeline compatible with the 1.1.0 Apple client. Added two speech profiles, local measurements and wire tests. Mobile and store packages remain unchanged.

## 1.1.0 · 24 December 2026

- Transfer selected conversation text, notes and basic appearance across all five platforms with an authenticated, one-time encrypted file. Review content before importing a new copy. Imported notes start disabled.
- Receive text, links, documents and still images on Apple devices with local review. Preserve existing drafts on cancellation. Handle encrypted files outside the chat attachment path.
- When accurate local OCR fails, accept fast results only if two image scales agree. Mark fallback extractions and retain the original source.
- Add a second blinded client comparison, paired results and reproducible score calculations. Keep unknown web routing and missing data explicit.

## 1.0.3 · 24 December 2026

- Choose Script by default. On Android, verify the launcher and distinct alias resources, restore manifest defaults and withdraw the picker after a rejected change.
- Bound long chat projections on Android and Windows. Optional earlier excerpts remain scoped to one conversation. Keep private sessions outside retrieval.
- Search paginated Apple notebooks by text, title and tags. Select model context independently of the UI page and exclude unrelated document excerpts from research.
- Exclude unfinished worker reports, show aggregate token use, fit local excerpts to small contexts and keep separate progress requests off the main answer path.
- Add scoped MCP list reuse, keyword filters, bounded discovery and separate routes for built-in web tools on Apple platforms.
- Recognize prepaid and rate-limit failures before voice capture. Skip a known depleted Google credential for the rest of that call attempt. Preserve local speech quality preferences across modes.

## 1.0.2 · 24 December 2026

- Windows and Android now re-encode one selected image locally, strip metadata, show a send preview and keep private directory tokens on their own origins.
- Added per-route disclosure, a four-model comparison panel, iPhone widgets, Live Activities and an explicit turn-by-turn speech path. Lock-screen status excludes chat text.
- Separated on-screen pagination from model context selection. Added note expiry and chat scopes. Improved lexical retrieval of earlier same-chat facts and recorded both gains and failures.
- Hardened cancellation around pending media, audio callbacks and temporary chat cleanup. Added an opt-in UI test with a local event-stream server.

## 1.0.1 · 24 December 2026

- Fixed Windows transport setup with a libcurl build that omits netrc support. Verified a live HTTPS catalog fetch and validated the fallback content host.
- Restricted the public Gitee catalog redirect to its HTTPS content origin and exact file path. Original credentials must not cross this boundary.
- Added appearance checks that relaunch after a system icon change, bounded voice capture and a second guard for stale attachment imports.

## 1.0.0 · 24 December 2026

- Introduced local chat, user-managed endpoints, agent loops, checked tools, scoped provider state, optional memory, research and language selection.
- Added the Apple, Windows and Android hosts, the SDK lock file, a static catalog and a set of original code-drawn app icons.
