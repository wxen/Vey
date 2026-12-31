# Review a text attachment before sending

Attach a file with the plus button. Select the attachment label for a read-only preview on this device. The separate remove button drops the attachment. Previewing a file makes no model request. Sending the whole attachment as before requires no extra step.

## Share only the necessary passage

1. Enter a word, name or identifier in **Find in attachment**. Use the arrows to move to the next or previous occurrence. You can also select text directly.
2. Adjust the native selection to include the decision, its date and any qualifications. Choose **Use selection**. The composer shows **Attachment excerpt** and the size of the selected text.
3. Open the attachment again to check the selected passage in context. A change to the selection takes effect only after choosing **Use selection**. Choose **Restore full text** to attach all of the available text again.
4. Review the destination and send. Cancelling the review keeps both the typed question and the attachment. On Apple, a single connection used for chat, search and page reading can appear once with all three purposes. Different models, service records or proxy routes remain separate.

The file stays unchanged. Selecting a passage changes what is attached to this message. The unsent original is available in the current composer only. The message, subsequent file lookup, branch and export have no reference to the omitted parts of this copy. Previously sent messages, saved documents, clipboard contents and copies imported independently retain their own scope.

## Find a passage from your question

In the development version after 1.8.0, type a question in the composer and open the attachment. Choose **Find from question**. For example, if you ask which gate the evening team should use, review the suggested passages for a newer notice, a different team or an exception. Move between suggestions with the arrows. The viewer brings the matching words into view while selecting their surroundings. When you reopen an unsent excerpt, the viewer returns to the match if it is still inside your selection.

Review and adjust one passage, then choose **Use selection**. Closing the preview without using a selection leaves the question and the attachment unchanged. You still choose when to send.

- The lookup runs locally. It makes no model request, grants no new tool access and saves no new copy of the document.
- It considers the currently attached text. If you have already selected an excerpt, the suggestions stay inside that excerpt. The ordinary phrase search can still inspect the full local preview. You can choose a different passage or restore the available text.
- This is word matching. It can miss a paraphrase or highlight a superseded decision. A matching phrase alone cannot establish the effective date.
- The question can use up to 1,024 UTF-8 bytes. Shorten a longer draft or use the separate phrase search. Up to three passages share a 3,000-byte limit. The local matcher returns positions and the viewer checks the selection against the original text.

## What the preview contains

| Device | Available text | Initial request |
| --- | --- | --- |
| iPhone, iPad, Mac | Local extraction of supported documents. The usual reader keeps up to 48 KiB of UTF-8, including any omission marker. | Ordinary chat can include the first 12,000 characters of the attached text. When permitted, local document search can use more of that attachment. |
| Android, Windows | A selected UTF-8 text file up to 256 KiB. The native picker checks size and the transfer marker. | The current attached text is part of the message. A smaller excerpt can fit where the full document would exceed the available context. |

A preview can omit original document content, layout, formulas or graphics. **Restore full text** restores the extracted text available to Vey. Use the original file to check missing pages. For an ordinary text file with line endings, selection uses the original character boundaries. Invalid ranges cannot fall back to sharing the whole file.

With automatic reading enabled, a parsed reply may be read aloud after completion. The attachment viewer itself starts no speech or microphone capture. Encrypted transfers use their separate import path in Settings.

### What the model knows about a long attachment

After 1.8.0, when an ordinary Apple chat includes more than 12,000 characters from a text attachment, Vey can tell the model that the preview ends early. It describes local search only if the built-in document tool is available. A search still needs a decision from the model and can add paid follow-up requests. No search is required. Turning off document lookup leaves only the omission notice.

This short note uses space left after model selection and history preparation. If there is no room, the original input takes priority. The note never enters saved messages. A later clause can be a correction, a historical proposal or a rule for a different group. Check the cited wording before acting on it.

## When an earlier file no longer fits

In the development version, if an older file message falls outside the chat budget, Vey can flag the omission and skips that message when choosing an automatic opening or related excerpt. A file can start with a proposal and end with a different decision. The old prefix alone could present the proposal as the final terms.

On Android and Windows, optional older-message retrieval also checks the stored position of the file in the original message. If only the question or its answer matched, Vey leaves out the unrelated file body. If a phrase in the file matched, a small excerpt can still return. A short query without a match skips the usual fallback to the opening of a known file. Imported or older messages without reliable positions retain their previous behavior.

The new question stays intact. Reopen the source and attach the relevant passage if the answer depends on missing details. Same-chat retrieval, recent document tools, separately saved notes and earlier assistant answers each have their own scope. Skipping an automatic prefix does not withdraw text already sent or guarantee that another source is up to date.

## How local document search chooses a passage

The Apple document tool and local research lookup use the optional [match-based excerpt selection](https://github.com/wxen/mcp-tools-sdk/blob/74287469a863fb4b7a1ca4a98dc1b8fd44b0b463/docs/integration.md#anchoring-document-excerpts). The model's tool definition is unchanged. The host finds literal matches in the source and then fits their surroundings into the existing budget. It can also find terms in a different order. Exact excerpts refer to positions in the original UTF-8 bytes. Repeated text at different positions may still matter.

The ordinary tool can return up to three passages per document within 3,000 bytes. The separate research lookup uses 3,200 bytes and may have to shorten material further to fit other inputs. An explicitly attached document can also contribute its beginning and ending without a search term. A match is evidence from the selected material. Vey cannot infer that no later amendment exists.

## Several searches in one attached file

If several local searches would exceed the remaining budget in an ordinary Apple chat, the app can fit results from the single current attachment on an eligible primary DeepSeek or OpenAI Responses route. This applies only to a batch made entirely of built-in document lookups, with saved-document retrieval off. A result that already fits keeps its original text. No other account receives the file.

The client first checks that the original passage positions reproduce every successful result exactly. It can then present overlapping parts of this file once, keeping a reference in later results from the same batch. Two identical paragraphs at different file positions stay distinct. No text from a gap between excerpts can be added.

If the result is still too large, Vey can shorten the surroundings of a match. It keeps the matched interval and at least 48 characters on each side when available. An ellipsis marks a cut. The app reports when passages were combined or shortened and uses the remaining answer step without offering more tools. If even the minimum will not fit, the turn stops. Select a smaller excerpt or increase the input budget before trying again. The [attachment budget fixtures](../tests/apple-page-budget/README.md#current-attachment-near-the-input-limit) cover buffered and streamed calls.

## Reproduce the checks

- [Apple selection tests](../tests/apple-selection/README.md) cover local suggestions, passage boundaries and focus. [Apple history tests](../tests/apple-host/Checks.swift) and [shared context tests](../platforms/shared/tests/context-window.cjs) cover file messages that fit or drop out of the budget.
- [Apple navigation](../tests/apple-navigation/Checks.swift) covers invalid ranges, repeated text, changing recipients, restoration, the stored message and loss of attachment scope.
- [Apple request preparation](../tests/apple-research-modes/Review.swift) examines the serialized requests of the chat model, a follow-up after a document call and two research workers.
- [Shared-host tests](../platforms/shared/tests/attachment-review.cjs) cover large files, mixed line endings, Unicode text, delayed file pickers, declined sends, branches, retries and local export.
