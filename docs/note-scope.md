# Exclude a saved note from one conversation

This guide describes the development branch after 1.6.1.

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

## Allow relevant notes on one model

On Android and Windows, open **Memory**, enable **Use relevant notes across chats**, then check the displayed model and host. For an eligible selected route, **Allow notes for this model** lets ordinary messages include relevant notes and the visible replies that used them without a separate model review each time. It starts off on both new and existing installations.

This local permission belongs to the selected service and its route version. Changing the selection or its route, disabling memory, stopping automatic sending or switching on strict review clears it. A one-time approval never enables it. The app saves the permission only on this device. A persistent write failure can prevent a preference change from surviving a restart.

A sensitive match, a recovered excerpt, an attachment, a temporary chat, a different recipient or a research plan still has separate checks. A turn involving the saved notes or their previous replies cannot silently pass their contents to a search engine or page reader. The note setting leaves those tools available with their own review. Disabling one note in this chat still takes precedence. A lookup that selected nothing in preflight stays empty at handoff.

## What remains

Existing messages, summaries and copies of the note can still include the same words. Editing the original note preserves its identity. A second note with the same text has a different identity. Removing a match also leaves room for other relevant or distracting entries. Review the next reply’s list if the subject changes.

The exception stays on this device. It is absent from Nearby messages and portable exports. You can still transfer a separately selected note. Directly pasting text into a question supplies that text to the selected model as usual. Previous requests cannot be recalled.

## Implementation and checks

Apple keeps note IDs in a separate SQLite table keyed by conversation. A local change checks the stored conversation, current note snapshot and prior choice in one write transaction. Queries apply exclusions before ranking. Pending evidence is checked again before handoff. A new local branch copies its parent’s choices as the new record is created.

Android and Windows keep IDs in the protected conversation record. The shared client narrows the list before ranking, preview, research and tool dispatch. The native engine enforces its existing record eligibility and revision checks. An unsent first-message branch holds its inherited choices in memory until it is saved. Restoring a choice there does not create a durable draft.

Use a disposable test profile for the [four-request Apple device test](../tests/apple-ui/README.md). [Navigation checks](../tests/apple-navigation/README.md), [store tests](../tests/store_test.cpp), [Apple recall tests](../tests/apple-host/NoteChecks.swift) and [shared-client checks](../platforms/shared/tests/revocation.cjs) cover persistence, changed entries and branch isolation.


## Include a title in the body

A label such as “Selected design” can distinguish two incompatible notes. The model may receive the passage without that title. To include the label, open a saved note or a note linked to a recent reply and select **Add title to note text**. Read the first line before saving. A title may contain names or details you want to keep local.

The editor copies a bracketed title into the editable text. Undo removes the first line it inserted and keeps changes below it. Closing without saving leaves the stored record alone. Later renames do not rewrite the body. A committed heading follows the same permissions, transfer, export and retrieval rules as the rest of the passage. If an old instruction should never apply, disable the old note or exclude it in that conversation.
