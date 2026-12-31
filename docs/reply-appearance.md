# Adjust the emphasis in a reply

In **Settings → Appearance**, find **In-text emphasis** under Reading on Apple devices or below Text size on Android and Windows. The example reflects the selected style. Changing the setting updates the display of existing messages and new replies.

| Style | Intended appearance |
| --- | --- |
| Standard | Semibold emphasis, as in the preceding preview |
| Subtle | Medium weight. This is the default for a theme or local preference with no explicit choice |
| Headings only | Body emphasis uses the normal weight. Headings and column labels remain distinct |

Different installed fonts can map two weights to the same face. Links retain a visible underline. This preference does not rewrite the source, alter the model's instructions or limit its tools. The original copy shortcut, text selection, local speech and exports keep their respective behavior.

The [AppUI theme](https://github.com/wxen/app-ui-sdk/blob/26503088121098866560143e7eff4880526feee3/docs/replies.md) and shared client's local settings use the values `standard`, `subtle` and `plain`. The portable cross-platform appearance record remains limited to its existing fields. Review the local preference after moving to a different device.

## Grouped lists

An indented step can belong to the item immediately above it. Mixed numbered and bulleted replies display up to three levels with bounded indentation. The reader handles every item once, and the original copy retains literal numbering and spaces. A very deeply indented fragment can be left literal. Markdown fragments split in the middle of a list may settle as the rest arrives.

## While a reply is arriving

Android and Windows can format a completed single-line heading or emphasized paragraph after its blank line arrives. This preview follows the newest text only. Scrolling up or selecting an active passage keeps that passage in place. A live link or code sample remains text. The completed view handles tables and active links.

Each display frame tries at most six closed paragraphs in the active text run. The shared renderer stops adding formatted sections when the live node count reaches its limit. Large bursts, code fences and a replaced preview can keep the remaining stream literal until the reply settles. After a reset the next preview starts independently.

## Recheck

Use the Apple markup and selection tests and the shared inline, read-aloud, controls and browser tests. Check a narrow window with large type, a single parent with multiple children, a numbered item following a sublist, a code example, a signed amount, a heading and a link. Confirm that previously selected theme values survive a restart.
