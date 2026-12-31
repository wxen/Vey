# Apple reply typography and tables

Run `bash tests/apple-markdown/run.sh` with Xcode on macOS. The fixture compiles the production view for Mac, iOS 17, iOS 18 and the installed iOS SDK. It exercises the parser on the Mac and checks link destinations, numeric ranges, fenced blocks, escaped delimiters, selection source and column labels.

## Line boundaries

Use the same bounded paragraph layout in the active stream and the completed reply. A [hash-prefixed heading](https://spec.commonmark.org/0.31.2/#atx-headings) ends at the physical line break. A following sentence or list keeps its body font even without a blank separator. Unordered text items get a hanging bullet. A recognized amount or arithmetic line retains its original sign. Keep the untouched message for copy, export and history.

The fixture links the same pinned AppUI sources used by the three Apple targets. The focused parser checks all growing prefixes of a heading followed by a list. They also cover CRLF and CR, numeric ranges, multiplication and exponent notation, CJK emphasis, links, fenced examples and fallback rendering. An unusually large prose fragment falls back to selectable literal text. An active fragment has a 12,000-byte rich-text budget and completed prose a 65,536-byte budget. Tables and code blocks have separate limits.

A long answer can straddle a display block. A mid-line boundary never creates a Markdown heading or list item. The [streaming tests](../apple-reply-stream/run.sh) exercise the production buffer and its 1 KiB tail target, including pauses in the middle of a link, operator, label or heading. A genuine newline restores block recognition. Completed replies use the original text, so very long inline spans split between display blocks may still settle on completion.

## Inline appearance

Emphasis in prose, headings and tables uses the selected typeface at semibold weight. A thin underline distinguishes live citations from ordinary text even with a monochrome accent. The tests check that link targets, inline code, italics, strong emphasis ranges and visible words survive styling.

## Window-level regression

A selectable table cell with an accessibility label override could repeatedly resolve that label when the third streamed answer settled into a scrolling chat on macOS 27.2.1. Rendering the table by itself did not reproduce this. The Mac accessibility representation now supplies a separate non-selectable attributed value with the column name. Selection stays enabled in the visible grid. Only the cell's links are actionable in its representation.

1. Run an isolated Mac profile with a scripted local responder. Return two long paragraphs in each of the first two answers, then a third answer containing paragraphs before and after a two-column Markdown table. Keep all three turns in one scrolling chat.
2. Expand the first two message details. Read the chat's accessibility elements throughout streaming and after it stops. Repeat with collapsed details and a faster stream.
3. Check that all ten data cells in a five-row table announce the correct column. Verify both column headers, the Copy table button, and the actual link target inside an additional linked cell. Do not request the link during an offline test.
4. Check normal text selection and copy formatting with a test clipboard. Reopen the saved chat and inspect the complete table again.

The command-line parser tests do not drive a visible window, control the clipboard or activate a screen reader. The window exercise is separate.
