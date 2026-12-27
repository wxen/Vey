# Choose a search engine and a page reader

A search sends words to a search engine. Reading a page sends a full link to a reading service or opens that site from the device. Select each one independently. A keyless lookup still leaves the device. A saved notebook can be searched offline.

These controls apply to Vey 1.6.1. Older builds can use different defaults. [API contracts](https://github.com/wxen/ai-providers-sdk/blob/main/docs/web.md) and the [provider comparison](web-capabilities.md) cover available operations and possible future work.

## Supported operations

| Source | Chat search | Read a specific page | Research search |
| --- | --- | --- | --- |
| Selected official DeepSeek model | Search | Fetch | Shared search budget |
| Exa with a key at its official address | Yes | Contents | Yes |
| Existing Exa-compatible gateway | Legacy search | No | Yes |
| Tavily with a key | Basic Search | Basic Extract | Yes |
| Tavily keyless trial | Basic Search subject to limits | Basic Extract subject to limits | Yes, subject to the current review policy |
| Brave Search | Temporary chats only | No | No |
| Built-in Apple tools | DuckDuckGo HTML when enabled | Device contacts the website | A tool in synthesis when eligible |
| Same-device model conversation | No | No | No |

The clients register at most one canonical `web_search` and one `page_read`. Both names are reserved even when an operation is disabled. A custom MCP tool with a different name is a separate capability and can still require its own permission. Source availability does not force a model to call a tool.

## Automatic use and controls

A new profile sends ordinary text and relevant chat context to the selected model without a separate route confirmation. This also works in a new chat. A short public search can run without another prompt. A related public link can be read when it was supplied by the user or returned by a search in this turn. Sensitive input, attachments, saved material used in the request, temporary sessions, unknown recipients and untrusted operations keep separate checks. Previously saved strict settings remain effective. To review ordinary sends, enable the per-message confirmation preference.

For a link to qualify, its original address must still be present in the current question or the current turn’s usable search results. A public article can have a long numeric record number. Vey recognizes complete PMC article paths on the official archive and a limited set of dated institutional publication paths. The article classifier never changes the address sent to the reader. A recognized article number in a URL does not make a bare number in a search query public. Private pages, action links and opaque identifiers may need a separate review or be unavailable to the selected reader.

When the current model is explicitly configured with the DeepSeek adapter, a saved key and an official address, and there is no saved web service, an automatic web operation can use the same account and proxy. The host recognizes the official HTTPS origin with optional /v1 and chat completion resource paths. A compatible gateway, plugin or model name alone does not qualify. A different selected provider, a disabled operation, an explicit built-in choice and a local-only conversation take priority. A tool error cannot authorize a new recipient.

One message has a shared DeepSeek ceiling of **two searches and two page reads**. These are upper bounds. Workers, synthesis, failed dispatch attempts and application retries share them. Opening a new chat does not reset an in-flight turn. A new user message has its own allowance. At the [Search](https://api-docs.deepseek.com/guides/search/) and [Fetch](https://api-docs.deepseek.com/guides/fetch/) rates checked on 26 December 2026, four successful requests cost USD 0.003 altogether. Model input for the resulting text and all generated tokens are billed separately. This is a request-count limit, not a spending guarantee. Check the provider for current rates.

These calls use the standalone [Search](https://api-docs.deepseek.com/guides/search/) and [Fetch](https://api-docs.deepseek.com/guides/fetch/) APIs. DeepSeek also documents [server-run web tools](https://api-docs.deepseek.com/guides/web_tools/) with different token accounting. The server controls those steps. Vey uses the standalone endpoints so it can reserve a slot before each action across all workers, check the receiver, and verify delivery of a page body.

A public search result can carry a short reference on the automatic DeepSeek path. The client resolves it only against results already supplied to this model for this message. It still sends the full checked HTTPS address to Fetch. Typed URLs, distinct providers and separately confirmed sources keep their exact-address flow. A link on a results list is distinct from a successfully read page. See [source checks](chat-runtime.md#from-a-search-result-to-a-source).

## Apple devices

1. Open **Settings → Services → Add service → Web search**. Pick the API format, enter a dedicated key or explicitly enable the Tavily trial and save. Keep a proxy on this service if you use one. A connection test is a live query that can consume quota.
2. Expand **Web tools** in Services. Choose **Chat search**, **Read a link** and **Research search** independently. A saved service becomes a choice. Adding Tavily or Brave alone does not send requests to it.
3. Use **Disabled** for an operation you do not want. If a pinned account, service or endpoint changes, check and reselect it. If its proxy is missing the request stops.
4. For a research turn, inspect **Plan**. Search before analysis and access to tools during synthesis are distinct. Allow follow-up tools and **Allow reading links during synthesis** to make the reader available. Both are enabled in new plans. Automatic research does not send an advance search. Manual research can share an initial search among workers.

Automatic mode retains Exa priority for existing profiles. If the DeepSeek and Exa paths do not apply, enabled built-in search may use DuckDuckGo. Explicit built-in reading goes from the device to the approved site. These two built-in routes have separate settings in **Proxies**. An explicit binding to a built-in route takes precedence over automatic use of a chat key. A multi-line research question is converted to a bounded, single-line search phrase. The full user question remains in the analysis.

The [iPhone test screen](screenshots/iphone-en-web-tools.png) shows a keyless reader after relaunch, with search and research still on automatic. The screenshot predates the separate context switch.

### Direct reading of a public PDF on the development branch

The built-in Apple reader can use the text layer of a public PDF returned by the same approved HTTPS request. It uses [PDFKit](https://developer.apple.com/documentation/pdfkit/pdfdocument) and checks [copy permission](https://developer.apple.com/documentation/pdfkit/pdfdocument/allowscopying). It does not follow embedded links, run OCR, unlock protected files or send the document to another reader. A successful excerpt can enter the reply context of the chosen chat model just like web page text.

The existing download limit is 1,400,000 bytes. The reader examines up to 32 pages and returns up to 12,000 UTF-8 bytes of text including page labels. It marks a partial read when a page lacks usable text or an input was shortened. Cancellation is checked between pages. A large download, a scan with no usable text, missing copy permission or an invalid file can leave the link unread. The activity record and source list distinguish those cases from a returned excerpt. Text-layer order can differ from the visual order of columns, tables or footnotes. Check the page against the original before relying on a disputed number.

The connector selected for hosted reading retains its own file format limits. Direct reading will not silently replace it.

### A successful response can omit the article

On the development branch, the Apple built-in reader handles a duplicate quote in an icon attribute, comparison operators in a script and nested navigation without losing later article text. Unfinished markup can leave the earlier text available as a partial result. Neither a successful status code nor the absence of a truncation marker guarantees that a requested fact was present. The [local MCP Tools operation](https://github.com/wxen/mcp-tools-sdk/blob/main/docs/integration.md#local-execution) consumes supplied text and never opens another address.

## Windows and Android

Use **Settings → Tools** to choose a connector or turn off each operation. Eligible DeepSeek accounts offer automatic lookup without saving a second key. A plan can opt out of reviewer searches. See the [shared client instructions](../platforms/shared/README.md) for per-operation limits and what a user can inspect before allowing a request.

If you add a key to an existing official DeepSeek profile in the Android or Windows development build, choose **Save and use**. Plain **Save** preserves the earlier selection. You can reselect the edited model to activate its eligible tools later. A review for one send never selects the changed route permanently.

## What to check before sending

A provider can see your query or link. The selected model may receive titles, dates, addresses and excerpts. Queries derived from a message, an attached file or a private note can reveal its contents. Brave uses a GET request whose URL contains the encoded query. Keep the approved destination and its logging practices in mind. A model response can repeat an excerpt even when raw tool output is not retained.

Use a short public HTTPS link without a query string, fragment, custom port, private token or escaped path for a third-party read. A request is bound to a single link. A changed URL or reported extraction failure can yield no usable page, even if the HTTP response was successful. A page reader is not a crawler. Search and reading do not sign in to websites using your browser cookies. Some interactive pages contain no usable text.

Hosted responses can be shortened. The clients display partial results and reject failed or unrecognized reads. Vey never switches a keyless trial to a paid key to avoid a limit. The [Tavily guide](https://docs.tavily.com/documentation/keyless) documents the trial. On 24 December 2026, a single public documentation query returned HTTP 429 before extraction was attempted. The service can impose limits at any time.

## Verification

The [Apple integration fixture](../tests/apple-research-modes/WebChecks.swift) and [shared client tests](../platforms/shared/tests/web.cjs) cover routing, keys, consent and failures. They exercise the production provider code with in-memory responses or a simulated bridge. Results establish request construction and the declared boundaries in those cases. Paid access, live content quality and latency require separate checks.

In a separate [live Apple check](../tests/apple-built-in-web/README.md) on 24 December 2026 UTC, both built-in web tools received HTTP 200 and passed content checks. No paid search API or chat endpoint was used. Public sites can still be unreachable or return a challenge. For the separate question of when tools reach the model, see the [multilingual selector study](https://github.com/wxen/mcp-tools-sdk/tree/0f6dc3b60eec6761260c4c63cf3c97b04e500f87/tests/selection).
