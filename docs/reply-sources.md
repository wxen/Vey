# See which web sources reached the model

Open **Web sources** below the latest eligible answer in ordinary chat. A link in the answer can be a search result, a page read, or a URL typed by the model. The panel compares addresses locally. Opening the panel itself sends no request.

## Read the two groups

**Links in this reply** lists recognizable public links in order of appearance. An identical address appears once. A matching page read takes priority over a search hit.

| Label | What the client observed |
| --- | --- |
| Page text received | A completed read supplied nonempty text for this exact address. The page can still be incomplete. |
| Page excerpt received | The page was marked partial or shortened to fit the input window. |
| Search result only | The address appeared in search results. Vey has no matching page text for this URL. |
| No exact match this turn | The address did not match the eligible results for this exchange. A redirect, a different path or an unlisted source can explain the difference. |

When the development version recognizes a link it cannot list, a short note points back to the original reply. This can happen with a query string, a fragment, an opaque identifier or more than 16 distinct links. Only a local flag reaches the panel. A skipped address never becomes a request. Code examples and duplicate links alone do not trigger the note. A list without the note is still limited by the supported link syntax.

**Other sources sent to the model** lists additional eligible URLs from automatic public lookups. When the answer has no recognized links, the title is **Sources sent to the model**. An address in that group means the model received a result with that URL. It need not have used the material. Copy a link explicitly to check the source yourself.

The panel can tell you which materials were delivered. It cannot establish that a sentence is supported by a passage, that a source is correct or that the model read every word. In particular, distinguish a decision date from the date a change actually takes effect.

## What stays on this device

Vey considers the fitted results from standard web tools and a completed model reply. It excludes failed reads, arbitrary MCP output, progress messages, hidden model content and claims written by the model about which tools it ran. Eligible addresses must match exactly. The client does not follow a redirect, strip a query or reconstruct a link to obtain a match.

The panel handles up to 16 distinct links in replies of at most 65,536 UTF-8 bytes. It handles common Markdown destinations and bare public HTTPS addresses, including addresses next to Chinese and Japanese punctuation. Code spans and fenced examples do not count as citations. Sensitive paths and ambiguous addresses can be omitted. An address shown only in a code example can still appear as a separate public result if it was supplied by an eligible tool.

This list belongs to the latest eligible exchange in memory. Changing chats or reopening a saved conversation clears it. Private chats, research workers, extra context, changes of destination and an incomplete or ambiguous response can prevent it from appearing. Research has its own [source review](research-plans.md). The original answer, including any links in it, still follows the normal rules for history, sync and export. Vey never inserts the panel into the next request.

## When a page cannot be read

A 404 from the official DeepSeek Fetch operation means that the service did not obtain usable page content. The destination, site policy, document format or extraction can all affect that result. It does not establish that the original page is missing. [DeepSeek Fetch error guide](https://api-docs.deepseek.com/guides/fetch/)

The app keeps the status and does not forward an error body as source text. Other model and search errors retain their own descriptions. See [web routing](web-routing.md) for which failures can still be followed by an answer from search excerpts.

## Check the behavior

The [bounded scanner](../platforms/shared/native/reply-links.h) is shared by the native clients. The [Apple projection tests](../tests/apple-page-budget/Checks.swift) cover fitted excerpts, rejected input, edited replies, private chats and a response without a printed address. The [shared renderer checks](../platforms/shared/tests/progress.cjs) exercise the native engine and the interface in all three languages, including missing flags, partial replies and stale controls.
