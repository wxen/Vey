# Common tools and local output

This is a research backlog. It records open questions separately from the [implemented platform matrix](platforms.md).

[Web operations and providers](web-capabilities.md) compares service capabilities and fallback behavior. [Documents and interactive outputs](on-device-documents.md) covers editing, local execution, previews, animation, licensing and mobile limits. Both studies distinguish the development tree from future work.

## Web and document tools

Design the actions around a user's task. A model should see one small operation for each job and receive the same result fields across compatible implementations. The service picker should let the user choose a different default for each operation. Preserve the service, permission, proxy, fallback and usage records for each actual network request.

| Task | What to investigate | How to compare implementations |
| --- | --- | --- |
| Find sources | Keyword and semantic search, date, language and domain filters, similar pages, summaries and follow-up discovery | Rank relevant originals, deduplicate, retain date and URL, show unavailable filters and credit usage |
| Read a page | Fetch a specific URL, select article text, keep headings, cited links, tables and structured data | Compare text fidelity, redirects, script requirements, truncation, privacy and time to first excerpt |
| Explore a website | Link mapping, bounded traversal and change checks | Compare scope, page count, depth, cancellation, pacing and explicit cost limits |
| Read a document | Local text, PDF, Office, images, OCR, spreadsheets and archives | Preserve sections, cells, page locations and source excerpts. Measure peak memory on a phone. |
| Edit a document | Select text, comment, revise a copy, preview and export | Preserve original files, styles, formulas and metadata. Verify round trips in the target reader. |

Review Exa, Tavily, Brave and built-in options operation by operation against their official documentation. Check which are available on the chosen plan, which need network access and which can run wholly on the device. Fetching public web content directly from the device still uses the network. Include a genuine offline test using saved pages and imported documents.

## Artifacts and interactivity

Inventory common client workflows for running code, editing a canvas, viewing interactive pages and animations, saving multiple files and reopening an artifact after a restart. Compare a bounded on-device execution environment, isolated previews and explicitly configured remote tools. Test stopping, resource ceilings, file access, network permissions and the transition between a local preview and an exported file.

Each feasibility result should identify the supported hosts, human entry point, model operation if needed, privacy impact, measured limits, output format and a repeatable acceptance case. Keep disabled or unavailable features out of the model's tool list. Use the existing provider and tool SDKs for shared implementations.
