# Apple reply tables

Run `bash tests/apple-markdown/run.sh` with Xcode on macOS. The fixture compiles the production view for Mac, iOS 17, iOS 18 and the installed iOS SDK. It exercises the parser on the Mac and checks link destinations, numeric ranges, fenced blocks, escaped delimiters, selection source and column labels.

## Window-level regression

A selectable table cell with an accessibility label override could repeatedly resolve that label when the third streamed answer settled into a scrolling chat on macOS 27.2.1. Rendering the table by itself did not reproduce this. The Mac accessibility representation now supplies a separate non-selectable attributed value with the column name. Selection stays enabled in the visible grid. Only the cell's links are actionable in its representation.

1. Run an isolated Mac profile with a scripted local responder. Return two long paragraphs in each of the first two answers, then a third answer containing paragraphs before and after a two-column Markdown table. Keep all three turns in one scrolling chat.
2. Expand the first two message details. Read the chat's accessibility elements throughout streaming and after it stops. Repeat with collapsed details and a faster stream.
3. Check that all ten data cells in a five-row table announce the correct column. Verify both column headers, the Copy table button, and the actual link target inside an additional linked cell. Do not request the link during an offline test.
4. Check normal text selection and copy formatting with a test clipboard. Reopen the saved chat and inspect the complete table again.

The command-line parser tests do not drive a visible window, control the clipboard or activate a screen reader. The window exercise is separate.
