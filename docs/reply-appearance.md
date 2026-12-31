# Adjust the emphasis in a reply

In **Settings → Appearance**, find **In-text emphasis** under Reading on Apple devices or below Text size on Android and Windows. The example reflects the selected style. Changing the setting updates the display of existing messages and new replies.

| Style | Intended appearance |
| --- | --- |
| Standard | Semibold emphasis, as in the preceding preview |
| Subtle | Medium weight. This is the default for a theme or local preference with no explicit choice |
| Headings only | Body emphasis uses the normal weight. Headings and column labels remain distinct |

Different installed fonts can map two weights to the same face. Links retain a visible underline. This preference does not rewrite the source, alter the model's instructions or limit its tools. The original copy shortcut, text selection, local speech and exports keep their respective behavior.

The [AppUI theme](https://github.com/wxen/app-ui-sdk/blob/69956fdcc73f2f24330a63bbfe93c1bd598ac7e2/docs/replies.md) and shared client's local settings use the values `standard`, `subtle` and `plain`. The portable cross-platform appearance record remains limited to its existing fields. Review the local preference after moving to a different device.

## Grouped lists

An indented step can belong to the item immediately above it. Mixed numbered and bulleted replies display up to three levels with bounded indentation. The reader handles every item once, and the original copy retains literal numbering and spaces. A very deeply indented fragment can be left literal. Markdown fragments split in the middle of a list may settle as the rest arrives.

## Work with a reply table

Choose **View table** beside a completed Markdown table with at least two data rows. Type part of a visible value to filter the rows. Choose a column to sort and tap the direction control for descending order. **Reset order** preserves the current filter. Clear the filter to see the complete original set.

The first column stays visible as you move across a wide table. Vey tries to show the selected column and keeps headers in view while scrolling down. Very long numbers and large accessibility fonts can wrap. Filtering uses the visible labels, including the text of a link. It never searches a hidden link destination.

The type is chosen from the entire column before filtering. Plain signed decimal strings compare digit by digit, including large integers beyond floating-point precision. Valid calendar dates written as YYYY-MM-DD sort chronologically. A leading zero in an identifier, a currency symbol, a unit, an ambiguous date or a mixed column keeps text order. Text compares Unicode scalar values. Empty cells come last in either direction. Equal values stay in their original order.

The view changes no messages, exports, speech, model context or copied table source. Closing the sheet discards the filter and sort order. Unsupported or oversized Markdown can remain plain text. The [AppUI table index](https://github.com/wxen/app-ui-sdk/blob/69956fdcc73f2f24330a63bbfe93c1bd598ac7e2/docs/replies.md#inspect-a-table) documents its bounds.

## Quoted text and comparisons

A line such as `> Check the dates first.` can appear as a quotation. Numeric comparisons such as `> 10 kg`, `> -2` and `>= 7` retain their operators. Code samples remain literal. Copying the original Markdown preserves the quote markers.

## While a reply is arriving

Android and Windows can format a completed single-line heading or emphasized paragraph after its blank line arrives. This preview follows the newest text only. Scrolling up or selecting an active passage keeps that passage in place. A live link or code sample remains text. The completed view handles tables and active links.

Each display frame tries at most six closed paragraphs in the active text run. The shared renderer stops adding formatted sections when the live node count reaches its limit. Large bursts, code fences and a replaced preview can keep the remaining stream literal until the reply settles. After a reset the next preview starts independently.

### Reading while the answer settles

The current Android and Windows source keeps existing message rows when a send adds a question to an unchanged history. Earlier table positions survive. The composer also checks whether you were following the latest reply before a new line changes its height.

When the final answer preserves the streamed prefix, the renderer looks for a visible selection in a single text node or a visible character near one third of the way down the screen. It maps that point through the final Markdown layout once. The map belongs to this rendering only. It never goes to the model or into history.

A changed answer, an off-screen selection, a selection across lines or styles, or text inside a code block, link or table cell may have no reliable match. The renderer then keeps the previous container position. The same fallback applies past 180,000 UTF-16 units, 8,192 lines or a selection longer than 4,096 units.

## Recheck

Use the Apple markup and selection tests and the shared inline, read-aloud, controls and browser tests. Check a narrow window with large type, a single parent with multiple children, a numbered item following a sublist, a code example, a signed amount, a heading and a link. Confirm that previously selected theme values survive a restart.
