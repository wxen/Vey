# Select part of a message

On iPhone, iPad or Mac, open a message's actions and choose **Select text**. The read-only field can select words across paragraph breaks, lists, tables and code. Switch to **Markdown** to select the original source. Switching presentations clears the old selection. A message with only one representation opens directly. User-authored text stays literal.

Use the normal system selection menu, or press **Copy**. The button uses the selected text when a range is active and the complete current presentation otherwise. The original copy button in the chat row still copies the raw message. Very long content can use the original source as a fallback. A locally generated page-reading notice appears separately from the selectable text.

The view does not request a keyboard or activate detected links. A different thread, a new visit to the same thread, a removed or edited message and a changed privacy scope invalidate the original selection. Moving a temporary chat to the background closes the view.

## Verification

Run `bash tests/apple-selection/run.sh` on a Mac with Xcode. The fixture compiles the production native views, checks text projection and invalidation, and type-checks the iOS 17 path. Use `bash tests/apple-selection/run.sh --native` in a local macOS GUI session to check a real AppKit selection. The host fails if any code tries to write to the system clipboard.

On a registered iPhone or iPad, use synthetic text with a multi-line list, a table and a combined emoji. Confirm the two views, a cross-row range, keyboard behavior and dismissal when the underlying thread changes. Use a test host to intercept the copy payload without modifying the clipboard.
