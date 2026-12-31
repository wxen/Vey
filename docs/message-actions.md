# Select and export chat text

## One message

On iPhone, iPad or Mac, open the message actions or its context menu and choose **Select text**. Use the system handles or drag the pointer to select across paragraphs, list items, code and table cells. The **Copy** button in this view copies the selection. With nothing selected, it copies the complete text in the current view.

- **Plain text** preserves words, paragraph breaks, list markers, code and operators. Table cells are separated by tabs. An ordinary link contributes its visible words.
- **Markdown** shows the original message, including link destinations. Switching views clears the selection. A reply with only one representation opens directly. The user's own message stays literal. Very long or unrecognized regions can use the original markup.
- The copy shortcut below a message continues to copy its original text. The selection view shows a local page-reading notice separately. It does not add that notice to the original message.

The selection belongs to one version of a message in one visit to the chat. It becomes unavailable after a thread switch, removal or edit. Switching away from a temporary chat in the background also closes the view. See [selection checks](../tests/apple-selection/README.md).

## A conversation

On Apple devices, choose an export format and wait for the preview. Copy, share and save use the ready preview. Switching chats or changing format immediately retires the previous preview. A late result cannot replace a newer selection. Retry a failed load before acting on it. If the data changes while a system picker is open, the app can decline a pending read. Reopen the export page and check the new preview.

Text and Markdown conversation exports keep original message bodies. A local search-excerpt notice can appear before the reply. JSON uses the portable message representation and excludes private runtime records. These exports are distinct from transferring a device configuration.

On Android and Windows, an export from history belongs to the menu and chat originally selected. Starting a different action, closing that menu or switching chats retires a pending history read. A late receipt cannot close a new settings panel. Review prompts already in use for local content or possible quotations still apply.

Once content is handed to the system, closing Vey or changing the conversation cannot recall it. A system share-sheet launch does not confirm delivery to a recipient.

## Verification

The [Apple export fixture](../tests/apple-export) controls the order of historical reads and deferred transfers. The [shared tests](../platforms/shared/tests/context.cjs) delay storage callbacks and simulate the system boundary. These checks use synthetic text. The tests do not send messages, alter a real clipboard or select a user's file.
