# Select part of a message

On iPhone, iPad or Mac, open a message's actions and choose **Select text**. The read-only field can select words across paragraph breaks, lists, tables and code. Switch to **Markdown** to select the original source. Switching presentations clears the old selection. A message with only one representation opens directly. User-authored text stays literal.

Use the normal system selection menu, or press **Copy**. The button uses the selected text when a range is active and the complete current presentation otherwise. The original copy button in the chat row still copies the raw message. Very long content can use the original source as a fallback. A locally generated page-reading notice appears separately from the selectable text.

The view does not request a keyboard or activate detected links. A different thread, a new visit to the same thread, a removed or edited message and a changed privacy scope invalidate the original selection. Moving a temporary chat to the background closes the view.

## Verification

Run `bash tests/apple-selection/run.sh` on a Mac with Xcode. The fixture compiles the production native views, checks text projection and invalidation, and type-checks the iOS 17 path. Use `bash tests/apple-selection/run.sh --native` in a local macOS GUI session to check a real AppKit selection. The host fails if any code tries to write to the system clipboard.

On a registered iPhone or iPad, use synthetic text with a multi-line list, a table and a combined emoji. Confirm the two views, a cross-row range, keyboard behavior and dismissal when the underlying thread changes. Use a test host to intercept the copy payload without modifying the clipboard.

## Find from a draft question

Open the preview of a text attachment with a question in the composer. **Find from question** runs on this device only when pressed. Check the proposed passage, switch among up to three positions and adjust the selection before choosing **Use selection**. The first result can quote an older rule or an FAQ. The action never sends a message or replaces an attachment. Closing the sheet cancels pending work.

After narrowing an attachment, the question lookup receives only that attached text. Exact **Find in attachment** still searches the entire visible preview for manual reselection. Questions above 1,024 UTF-8 bytes are rejected intact. The existing manual search remains available. Turning off model tools has no effect on the local preview action.

Choose a passage taller than the preview, press **Use selection** and reopen the attachment. The full excerpt should stay selected with the matching line in view. Adjust the selection to exclude the match and reopen again. The preview should now show the adjusted selection. Restoring the full text or choosing a new file clears the scroll target.

The selection fixture links the in-process tools library. Set `VEY_MCP_TOOLS_SOURCE` to an isolated SDK implementation while checking a candidate before adoption. The tests compare byte excerpts against UTF-16 ranges, cover complete graphemes and combined emoji, and reject oversized, malformed and overlapping suggestions. The optional native pass checks selection changes, duplicate passages, excluded text and cancellation. The test session is synthetic and its send and attachment write paths are unavailable.
