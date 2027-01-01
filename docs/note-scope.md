# Exclude a saved note from one conversation

The exclusion controls below are available in Vey 1.7.0. The correction controls described below are in the development source after the 1.8.0 preview.

Suppose you have a note about a client’s old delivery date. You still need it for an audit, but a new planning conversation keeps picking it up. Open the note list attached to a reply and choose **Don’t use in this chat** on that entry. Keep asking questions in the same chat. No extra mode or new instruction is needed.

| Action | Future effect |
| --- | --- |
| Don’t use in this chat | Omit the selected note from automatic recall and later note searches in this conversation on this device. |
| Allow in this chat | Remove this exception. The note still needs to be enabled, in scope, unexpired and relevant. |
| Disable a note | Keep its contents in the notebook and remove it from eligible lookups across chats. |
| Start an independent chat | Apply the notebook’s ordinary settings to that chat. |
| Branch locally | Copy the current exceptions as the branch starts. Later changes in either conversation stay independent. |

## Where to look

On Apple devices choose **Saved notes included** beneath the reply. On Android and Windows open **Notes for this reply**. The list records which notes went into the first request for that reply. The notebook can have changed since then. The list cannot say whether a note determined the answer or include every later tool result.

To undo the choice, reopen that list or open the notebook while viewing the affected conversation. Look for **Allow in this chat**. Changing note use does not run a new model request. Finish or stop a running answer first. A temporary chat or an unrelated draft cannot change the saved conversation’s choices.

## Correct a note in this chat only on Apple devices

In an existing ordinary chat, choose **Saved notes included** under the reply, then **Correct for this chat only**. This action requires the original saved reply and an enabled, unexpired global note at the revision used in that reply. If the note has changed, review its current version in Memory. **Edit** still changes the original wherever it is available.

Review the title and change the body. Saving creates a separate note restricted to this conversation and excludes the original here in one operation. The new note retains the original expiration. Pins and tags stay with the original. The usual memory settings, recipient checks and retrieval limits still apply. No new reply is requested. Earlier messages may still quote the old text. A new local branch inherits the exclusion only.

To go back, open **Review this chat’s correction** on either the original or the correction below a reply, or in Memory while viewing the same chat. Check the preview of the original. Confirm **Restore original** to disable the unmodified correction and allow the original here again. This leaves other conversations and earlier replies unchanged.

If either entry has changed or is no longer available, a paired restore cannot proceed. Where the original remains visible, **Unlink notes** removes only the local association. It keeps the original excluded and leaves both entries unchanged. Review any remaining correction in Memory before separately allowing the original. Removing or disabling one entry never enables the other.

### Include a correction with one text file

A file can contain an order number or a date that affects automatic note matching. When the preceding completed reply has one note reference and that note has an active correction for this chat, an ordinary text file review can offer **View correction** beside the list of information to send. Choose it to read the current text. To include it for this reply, turn on **Include the correction for this reply** before choosing **Allow and send**. Leaving it off keeps the usual matching rules. The switch starts off on each review.

This requires enabled memory, the same chat and model account, and an unchanged pair of notes. It is unavailable in temporary chats, on device-only models, in research and for image requests. A selected correction goes to the reviewed chat model as context. Vey will not switch accounts or chat models for that reply. The note can influence the visible answer. Its title, relationship and pin stay local. Your draft, attachment and automatic note extraction input are unchanged.

If the correction cannot fit alongside the other selected notes and retained conversation, the send stops with the draft and file intact. Review the notes or reduce the attachment. You can also leave the switch off on the next review. See the [approval and handoff checks](../tests/apple-research-modes/Receipts.swift).

## Correct a note in this chat only on Android and Windows

Use **Notes for this reply → Correct for this chat only** on an eligible shared note. Change its body and save. The local copy and the exclusion are part of the same protected conversation record. Both changes must fit before either can take effect. The original remains available elsewhere. A branch inherits the exclusion and starts without the replacement. A temporary chat, a same-device model chat and a reply without a verifiable saved source cannot create this association.

**Review this chat’s correction** is available from a reply that used either version or from Memory while the same chat is open. Use **View original note** to compare. Earlier messages can still quote an older instruction or show the effect of a past correction.

| Choice | Result here |
| --- | --- |
| Edit correction | Keep the original excluded. Revise the text considered by future lookups. |
| Restore original | Confirm to remove the correction and allow the current matching original. |
| Remove correction | Delete the correction. Keep the original excluded until separately allowed. |
| Unlink correction | Remove an inactive association. Keep the original excluded. |

The local copy depends on the saved source version. A changed, disabled, missing or expired original cannot silently become active again. Check the current entry before separately allowing it. The correction follows its source’s expiry and cannot extend it. Old string-form expiry dates can still be used by ordinary memory. Correcting such an entry requires a verifiable numeric timestamp.

A correction is eligible for retrieval. Its relevance, model permission and the available context budget still determine whether it is used. Editing, comparing or restoring it makes no model request.

### Review a correction while sending a text file

The development version can show **Review notes for this file** within an ordinary attachment approval. Open it to inspect the current correction and any other notes selected by the local planner. A template number can match an unrelated project. To avoid sending a particular note, cancel and adjust the attachment or the note’s eligibility before sending.

If the correction is missing, **Include the correction for this reply** adds it once and keeps the other selected notes. Each review starts with the choice off. If the correction was already selected, the panel reports that instead. A reply can quote anything supplied to the model.

The previous complete reply must have one saved reference to the original or its current correction. Vey checks both revisions, this conversation, the selected service and the existing attachment review. It skips temporary chats, local-only models, changed destinations, research, image input, MCP discovery, extended turns and shortened history. The correction must fit alongside all the selected notes and retained messages. If that check fails, the existing draft and file stay in place. No note, draft, instruction or stored authorization is rewritten by the choice.

See the [renderer checks](../platforms/shared/tests/review-file.cjs) and [native checks](../platforms/shared/tests/chat-corrections.cpp).

## Allow relevant notes on one model

On Android and Windows, open **Memory**, enable **Use relevant notes across chats**, then check the displayed model and host. For an eligible selected route, **Allow notes for this model** lets ordinary messages include relevant notes and the visible replies that used them without a separate model review each time. It starts off on both new and existing installations.

This local permission belongs to the selected service and its route version. Changing the selection or its route, disabling memory, stopping automatic sending or switching on strict review clears it. A one-time approval never enables it. The app saves the permission only on this device. A persistent write failure can prevent a preference change from surviving a restart.

A sensitive match, a recovered excerpt, an attachment, a temporary chat, a different recipient or a research plan still has separate checks. A turn involving the saved notes or their previous replies cannot silently pass their contents to a search engine or page reader. The note setting leaves those tools available with their own review. Disabling one note in this chat still takes precedence. The initial request keeps an empty preflight selection empty. A separately enabled local search can supply a match later in the same reply.

## Choose when Apple devices can search notes

The source after build 24 adds a choice under **Settings → Manage tools → Saved notes**. Enable **Use cross-chat memory** in **Memory** first. Leave **Saved notes** on and switch off **Search saved notes in chat** to keep the first selection and prevent the model from asking Vey for more notes. This preference is local to this device.

| Setting | First selection | Further built-in note search |
| --- | --- | --- |
| Memory off, Saved notes off, or a temporary chat | Off | Off |
| Memory and Saved notes on, Search saved notes in chat off | Eligible | Off |
| All three on | Eligible | Eligible when the model and turn permit tools |

Selecting notes for the first request can already send their contents to the chosen model. A later search runs locally and may send additional matching text to that model. The existing delivery review describes that possibility. Changing the choice retires a pending review. Disabling search during an eligible reply stops that reply. It cannot recall information already delivered.

The narrower setting leaves automatic saving, manually included corrections and earlier messages in an ongoing chat under their own existing controls. The broader **Saved notes** switch still disables automatic use of this library. Existing installations retain their choice, including a disabled library. The new switch starts on and remembers its own setting when you turn the broader switch off and back on.

[Apple preference checks](../tests/apple-settings/Checks.swift) · [Initial and later note checks](../tests/apple-research-modes/Integration.swift) · [Long-context checks](../tests/apple-research-modes/ContextChecks.swift)

## Let the model search during a reply

In the Android and Windows development source after 1.8.0, the model can ask for a saved fact while answering an ordinary question. A user might ask whether to remove a button after discussing a project by name earlier in the conversation. The local matcher can miss that project in the short follow-up. The model can look up the project name with `memory_search` and use the result without asking the user to repeat the details.

- Turn on **Use relevant notes across chats** in **Memory**. With eligible notes and a supported route, **Tools → Search saved notes in chat** starts enabled. Turning off the tool keeps the initial relevance check. Turning off memory prevents both on future turns.
- **Allow notes for this model** covers the same selected account and route in ordinary conversations, including a new chat. Other eligible sends describe the possible search on the existing review sheet. Sending one attachment does not save a grant. A search is local, but matching text goes to the selected model. Each follow-up can add a billed model request and input tokens.
- The switch on an attachment review controls the **first request**. When search is enabled, a later lookup can find the current correction even with that switch off. To keep a particular record out of this conversation, check its eligibility in Memory before sending. To skip this later search for all notes, turn it off in Tools.
- Vey offers no built-in note search on a temporary chat, a local-only model, a research plan, an image turn, a route with automatic fallback or a one-turn model switch. Disabling notes or tools for the current message takes priority. Removing an unrelated tool such as the clock leaves note search available.
- An excluded or expired record, a different chat’s correction and a note marked for separate review cannot be retrieved by this tool. Older text-form expiry dates still work for initial matching. Save a current numeric expiry in the editor before relying on later search.

A search operates on the bounded list of eligible candidates for this send. A pin alone does not make a note match. The local ranker can return up to four complete passages totaling at most 8 KiB per search, subject to remaining context. A matching word can refer to the wrong project. A missing result cannot establish that the notebook is empty. The model can choose to skip a search entirely.

In reply details, **Notes retrieved during this reply** counts distinct records returned by later searches. The initial note list still describes the first request. A number tells you what was available. It cannot establish which facts affected the answer. The app does not save the lookup query or result text in this receipt. Separate sharing checks apply even when an interrupted reply might have included a note. The answer itself may quote the text.

A lookup never calls a web service or an MCP connector. A web tool proposed after the model receives note text goes through its own review. An ordinary approved public search can still start automatically when note search is available but unused and no other personal context requires review.

[Native lookup and withdrawal checks](../platforms/shared/tests/chat-corrections.cpp) · [Shared interface tests](../platforms/shared/tests/note-lookup.cjs) · [Deferred stream tests](../platforms/shared/tests/reply-release.cpp)

## Multiple searches for the same note

The source after build 24 can reduce repeated note text in a single model message. For example, a lookup for a reading room and another for its building may return the very same saved entry. Both searches run, both are checked and both keep their own call IDs. The model can receive one complete passage and a short reference to that passage.

This applies to local note searches. Two records with identical wording and different identities stay separate. A new model message starts without any references from this batch. A new user question can therefore retrieve an edited note. A changed permission or source can still interrupt a pending send. The first selection of notes in the conversation stays unchanged. Web lookups follow their [own refresh rules](web-routing.md#when-the-model-checks-the-same-source-again).

- Apple devices can shorten the second result of an eligible pair after both complete results fit. Each must be a single matching entry with the same identity, revision and body. Short text, incomplete excerpts and mixed tool batches keep ordinary handling.
- On Android and Windows, eligible ordinary requests in one message can refer to a passage from an earlier lookup in that message. The return field `also_matched_1based` gives the lookup number and the position in its visible `notes` array, both starting at one. These are temporary positions. No notebook identifiers are added. A separate passage in the last result may fit where a second copy previously took the available space.

Vey still checks the previous budget charge before allowing another model request. This prevents smaller receipts from enabling another request on a previously exhausted path. A model can still choose a different next action based on the content it receives. The changes offer no guarantee about provider caching, billed input or the quality of an individual answer.

[Apple result checks](../tests/apple-host/NoteChecks.swift) · [Shared client checks](../platforms/shared/tests/chat-corrections.cpp)

## What remains

Existing messages, summaries and copies of the note can still include the same words. Editing the original note preserves its identity. A second note with the same text has a different identity. Removing a match also leaves room for other relevant or distracting entries. Review the next reply’s list if the subject changes.

The exception stays on this device. It is absent from Nearby messages and portable exports. You can still transfer a separately selected note. Directly pasting text into a question supplies that text to the selected model as usual. Previous requests cannot be recalled.

## Implementation and checks

Apple keeps note IDs in a separate SQLite table keyed by conversation. A local change checks the stored conversation, current note snapshot and prior choice in one write transaction. Queries apply exclusions before ranking. Pending evidence is checked again before handoff. A new local branch copies its parent’s choices as the new record is created.

The Apple store also keeps local correction relationships outside the transferable records. The database records both original revisions and storage timestamps, rejects generic restoration while a link exists, and detects later writes even if an edit reverts to the same content. Save and restore each run in a single transaction. The scoped correction cannot be selected for Nearby or portable sharing while it remains chat-specific. Independently selected global notes and visible conversation text still follow their usual sharing rules.

Android and Windows keep IDs in the protected conversation record. The shared client narrows the list before ranking, preview, research and tool dispatch. The native engine enforces its existing record eligibility and revision checks. An unsent first-message branch holds its inherited choices in memory until it is saved. Restoring a choice there does not create a durable draft.

For Android and Windows, [native eligibility checks](../platforms/shared/native/chat-notes.h) verify the active chat, version, source and exclusion before including a correction. The host checks the selection again before each network dispatch. Streaming fragments check a revocation counter and expiry. The original and correction texts are kept out of the receipt and a branch does not inherit the correction ID. See the [record tests](../platforms/shared/tests/chat-corrections.cpp) and [interface checks](../platforms/shared/tests/chat-corrections.cjs).

Use a disposable test profile for the [four-request Apple device test](../tests/apple-ui/README.md). [Navigation checks](../tests/apple-navigation/README.md), [store tests](../tests/store_test.cpp), [Apple recall tests](../tests/apple-host/NoteChecks.swift) and [shared-client checks](../platforms/shared/tests/revocation.cjs) cover persistence, changed entries and branch isolation.


## Include a title in the body

A label such as “Selected design” can distinguish two incompatible notes. The model may receive the passage without that title. To include the label, open a saved note or a note linked to a recent reply and select **Add title to note text**. Read the first line before saving. A title may contain names or details you want to keep local.

The editor copies a bracketed title into the editable text. Undo removes the first line it inserted and keeps changes below it. Closing without saving leaves the stored record alone. Later renames do not rewrite the body. A committed heading follows the same permissions, transfer, export and retrieval rules as the rest of the passage. If an old instruction should never apply, disable the old note or exclude it in that conversation.

## When identical notes compete

Vey first removes unavailable records. For eligible notes with identical text, a pin or a matching label can select one source. When several different notes have equal priority, the winning source keeps its own tie-break position. The [agent library](https://github.com/wxen/agents-sdk/blob/42f34d2c331a18211d80ba88c2ea9d447a47f2c1/docs/integration.md#ranking-and-exact-duplicates) also preserves the full precision of integer revision counters.

The SQLite store in the Apple client admits up to 96 note candidates before the SDK ranks them. When copies could displace distinct bodies, the store rechecks full text within the same read transaction. The 8,192-row and 16 MiB scan bounds and the 1.5 MiB output budget still apply. A second pass can take longer for a collection with many duplicates. The first selection sees a limited set of query terms, so it cannot resolve every tie the same way as a complete scan. Documents keep separate identities for citation purposes.
