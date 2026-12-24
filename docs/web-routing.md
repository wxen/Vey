# Choose a search engine and a page reader

A search sends words to a search engine. Reading a page sends a full link to a reading service or opens that site from the device. Select each one independently. A keyless lookup still leaves the device. A saved notebook can be searched offline.

The published 1.3 builds have a smaller selection. The controls described here are in the 1.4 development tree. [API contracts](https://github.com/wxen/ai-providers-sdk/blob/main/docs/web.md) and the [provider comparison](web-capabilities.md) cover available operations and possible future work.

## Supported operations

| Source | Chat search | Read a specific page | Research search |
| --- | --- | --- | --- |
| Exa with a key at its official address | Yes | Contents | Yes |
| Existing Exa-compatible gateway | Legacy search | No | Yes |
| Tavily with a key | Basic Search | Basic Extract | Yes |
| Tavily keyless trial | Basic Search subject to limits | Basic Extract subject to limits | Yes, with confirmation |
| Brave Search | Temporary chats only | No | No |
| Built-in Apple tools | DuckDuckGo HTML when enabled | Device contacts the website | A tool in synthesis when eligible |
| Same-device model conversation | No | No | No |

The clients register at most one canonical `web_search` and one `page_read`. Both names are reserved even when an operation is disabled. A custom MCP tool with a different name is a separate capability and can still require its own permission. Source availability does not force a model to call a tool.

## Apple devices

1. Open **Settings → Services → Add service → Web search**. Pick the API format, enter a dedicated key or explicitly enable the Tavily trial and save. Keep a proxy on this service if you use one. A connection test is a live query that can consume quota.
2. Expand **Web tools** in Services. Choose **Chat search**, **Read a link** and **Research search** independently. A saved service becomes a choice. Adding Tavily or Brave alone does not send requests to it.
3. Use **Disabled** for an operation you do not want. If a pinned account, service or endpoint changes, check and reselect it. If its proxy is missing the request stops.
4. For a research turn, inspect **Plan**. Search before analysis and access to tools during synthesis are distinct. Page reading in synthesis starts off. To enable it, allow follow-up tools and turn on **Allow reading links during synthesis**. Each research search and each page request needs its own approval.

Automatic mode retains Exa priority for existing profiles. If there is no active Exa service, enabled built-in search may use DuckDuckGo as a tool. Built-in reading goes from the device to the approved site. These two built-in routes have separate settings in **Proxies**. The ordinary automatic search confirmation preference does not waive review of an explicitly selected service or a research query. A multi-line research question is converted to a bounded, single-line search phrase. The full user question remains in the analysis.

The [iPhone test screen](screenshots/iphone-en-web-tools.png) shows a keyless reader after relaunch, with search and research still on automatic. The screenshot predates the separate context switch.

## Windows and Android

In **Settings → Tools**, save a connector. Select search and page reading separately. Both start off in a new installation. A research request has an independent one-turn source choice and an unchecked permission. An eligible Exa or Tavily service can be chosen for its reviewers. Synthesis does not inherit the ordinary page reader. See the [shared client instructions](../platforms/shared/README.md) for per-operation limits and what a user can inspect before allowing a request.

## What to check before sending

A provider can see your query or link. The selected model may receive titles, dates, addresses and excerpts. Queries derived from a message, an attached file or a private note can reveal its contents. Brave uses a GET request whose URL contains the encoded query. Keep the approved destination and its logging practices in mind. A model response can repeat an excerpt even when raw tool output is not retained.

Use a short public HTTPS link without a query string, fragment, custom port, private token or escaped path for a third-party read. A request is bound to a single link. A changed URL or reported extraction failure can yield no usable page, even if the HTTP response was successful. A page reader is not a crawler. Search and reading do not sign in to websites using your browser cookies. Some interactive pages contain no usable text.

Hosted responses can be shortened. The clients display partial results and reject failed or unrecognized reads. Vey never switches a keyless trial to a paid key to avoid a limit. The [Tavily guide](https://docs.tavily.com/documentation/keyless) documents the trial. On 24 December 2026, a single public documentation query returned HTTP 429 before extraction was attempted. The service can impose limits at any time.

## Verification

The [Apple integration fixture](../tests/apple-research-modes/WebChecks.swift) and [shared client tests](../platforms/shared/tests/web.cjs) cover routing, keys, consent and failures. They exercise the production provider code with in-memory responses or a simulated bridge. Results establish request construction and the declared boundaries in those cases. Paid access, live content quality and latency require separate checks.

In a separate [live Apple check](../tests/apple-built-in-web/README.md) on 24 December 2026 UTC, both built-in web tools received HTTP 200 and passed content checks. No paid search API or chat endpoint was used. Public sites can still be unreachable or return a challenge. For the separate question of when tools reach the model, see the [multilingual selector study](https://github.com/wxen/mcp-tools-sdk/tree/0f6dc3b60eec6761260c4c63cf3c97b04e500f87/tests/selection).
