# Chat navigation checks on Apple hosts

Vey keeps unsent ordinary text in memory while the current Session lives. A pencil marks a chat with a draft. A draft created before a first send has no stored conversation, so the sidebar shows a separate entry with its time. Opening it restores only that chat's text. Closing the process discards these drafts.

There are 12 slots and a shared limit of 512 KiB of UTF-8 text, with the existing 200,000-byte limit for one draft. The limits exclude the active composer. Switching to an existing draft first frees its slot, so two drafts can trade places at capacity. Leaving a draft that cannot fit requires explicit confirmation. Vey never silently removes another parked draft to make space.

| Situation | Expected behavior |
| --- | --- |
| Saved chat, including a local-only chat, without unsent changes | Switch immediately without a route prompt. |
| Empty new or private chat | Leave immediately. Whitespace alone does not reserve a slot. |
| Ordinary text without an attachment | Restore only when the same chat is reopened. Keep any genuine recipient change for send-time review. |
| Private conversation with content, protected local draft, attachment or special operation draft | Confirm before discarding. Keep it in place on cancellation. |
| Running response, dictation, file load or library validation | Confirm before leaving. Stop only on acceptance. An eligible ordinary draft can still be kept. |
| Search result in the same chat | Scroll to the message without clearing the editor, changing recipient or cancelling a response. |
| Changed chat, route, draft, file or request while a decision is pending | Ignore the stale decision. Failed timeline loads preserve the current draft. |
| Shared selection or reminder | Review shared selections using their existing boundary. Append a reminder to the current text. Neither action sends anything. |

## Reproduce

From the checkout on a Mac with Xcode command line tools and Python 3, run the following commands.

```sh
bash tests/apple-navigation/run.sh
bash tests/apple-share/run.sh
```

The first runner extracts the production navigation, input gating, recipient revision, shared-draft and shortcut code into a command-line host. It uses Vey's actual C++ SQLite store and Swift storage models. Session lifecycle, task cancellation, speech state and app defaults are in-memory substitutes. It never opens the user's profile, runs a provider, accesses hardware, starts a simulator or changes an app setting. The second runner checks the incoming file and text projection independently.

The isolated test host verifies state transitions, stale callback rejection, bounded UTF-8 accounting, history and branch isolation, deletion and a search for synthetic draft-only text. It cannot verify a physical keyboard, a live request cancellation, system presentation ordering or a backgrounded scene. Those need device or platform UI checks.

## Notebook choices during navigation

A saved conversation can own a device-local exception for one note. This includes an empty saved branch created by editing the first message. The command-line host covers inheritance, undo, switching chats, stale edits, temporary profiles and changes while a send or a review is pending. See the [note scope guide](../../docs/note-scope.md) for the on-device test.

## Interactive follow-up

- Type ordinary text in two separate chats, including one with no sent messages. Switch from the sidebar and the search sheet. Verify that each editor recovers its own text.
- Open a private chat and enter a draft. Try a widget or a keyboard shortcut for a new chat. Cancel once, then confirm. No private text should appear in the sidebar.
- With one local-only model, finish a reply and start a new chat. No confirmation should appear. Repeat with an unsent draft or an active response and verify the warning.
- Review a shared item in one window and try to change chats in another. An earlier review must never append to an unreviewed composer.

The system may dismiss a presentation before invoking its selected action. Only the alert's explicit choice consumes the pending transition. An identical keyboard update leaves its revision intact. Editing and restoring the same characters still changes the revision, so an older acceptance cannot clear a newer draft. The device scenario `testUnsentDraftIsolation` checks restoration, cancellation, departure and a fresh launch. Run it with a clean local test profile before configuring a model.

## Inspect a distant search match

Search for a saved message in the library. A match on the newest page keeps the normal jump. The page holds up to 80 messages and can end sooner when the saved payloads reach five MiB. For an older result, the development version first opens a local text excerpt with one neighbor on each side when available. The native reader checks the conversation, match and star filter in one snapshot. It returns at most three excerpts, with no attachment text, hidden notes, usage or account information.

Use Back to return to the query and its existing results. **Open chat** opens the saved conversation normally. **Show this message in chat** checks that the result still exists before using the original jump. That jump loads every newer message and can take time in a long conversation. Inspecting the excerpt alone does not open the conversation, consume the unsent draft, create a branch or change any model input.

On a disposable profile, load another page of matches and preview an older one while an unrelated draft is open. Go back and check the query, star filter and additional results. Return to the preview and test both chat actions separately. Any leave-chat warning still belongs to the normal navigation path. The command-line checks exercise storage and navigation, and do not simulate a physical swipe or measure display latency.
