# Choose a search engine and a page reader

A search sends words to a search engine. Reading a page sends a full link to a reading service or opens that site from the device. Select each one independently. A keyless lookup still leaves the device. A saved notebook can be searched offline.

These controls apply to Vey 1.7.0. Older builds can use different defaults. [API contracts](https://github.com/wxen/ai-providers-sdk/blob/main/docs/web.md) and the [provider comparison](web-capabilities.md) cover available operations and possible future work.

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
| Built-in Android and Windows reader | No | Public HTTPS HTML and plain text | No |
| Same-device model conversation | No | No | No |

The clients register at most one canonical `web_search` and one `page_read`. Both names are reserved even when an operation is disabled. A custom MCP tool with a different name is a separate capability and can still require its own permission. Source availability does not force a model to call a tool.

## Automatic use and controls

The current source also handles explicit follow-ups such as “No need to search again” and “别再联网”. The first excludes ordinary web search and reading. The second excludes external tools for that request. The selected chat service still receives the question. Local tools can remain available. The next turn uses the saved menu. To make a persistent choice, change the tool settings. Separate connectors may define their own methods.

A new profile sends ordinary text and relevant chat context to the selected model without a separate route confirmation. This also works in a new chat. A short public search can run without another prompt. A related public link can be read when it was supplied by the user or returned by a search in this turn. Sensitive input, attachments, saved material used in the request, temporary sessions, unknown recipients and untrusted operations keep separate checks. Previously saved strict settings remain effective. To review ordinary sends, enable the per-message confirmation preference.

Android and Windows recognize a short question repeated verbatim as a search query even if its final question mark switches between “?” and “？”. Only the local comparison ignores that mark. The search service still receives the exact proposed query. This exception is limited to matching plain questions and does not cover a domain filter, a URL, embedded parameters or a numeric code. The normal checks for sensitive text, context and recipients still apply.

For a link to qualify, its original address must still be present in the current question or the current turn’s usable search results. A public article can have a long numeric record number. Vey recognizes complete PMC article paths on the official archive and a limited set of dated institutional publication paths. The article classifier never changes the address sent to the reader. A recognized article number in a URL does not make a bare number in a search query public. Private pages, action links and opaque identifiers may need a separate review or be unavailable to the selected reader.

When the current model is explicitly configured with the DeepSeek adapter, a saved key and an official address, and there is no saved web service, an automatic web operation can use the same account and proxy. The host recognizes the official HTTPS origin with optional /v1 and chat completion resource paths. A compatible gateway, plugin or model name alone does not qualify. A different selected provider, a disabled operation, an explicit built-in choice and a local-only conversation take priority. A tool error cannot authorize a new recipient.

One message has a shared DeepSeek ceiling of **two searches and two page reads**. These are upper bounds. Workers, synthesis, failed dispatch attempts and application retries share them. Opening a new chat does not reset an in-flight turn. A new user message has its own allowance. At the [Search](https://api-docs.deepseek.com/guides/search/) and [Fetch](https://api-docs.deepseek.com/guides/fetch/) rates checked on 26 December 2026, four successful requests cost USD 0.003 altogether. Model input for the resulting text and all generated tokens are billed separately. This is a request-count limit, not a spending guarantee. Check the provider for current rates.

These calls use the standalone [Search](https://api-docs.deepseek.com/guides/search/) and [Fetch](https://api-docs.deepseek.com/guides/fetch/) APIs. DeepSeek also documents [server-run web tools](https://api-docs.deepseek.com/guides/web_tools/) with different token accounting. The server controls those steps. Vey uses the standalone endpoints so it can reserve a slot before each action across all workers, check the receiver, and verify delivery of a page body.

A public search result can carry a short reference on the automatic DeepSeek path. The client resolves it only against results already supplied to this model for this message. It still sends the full checked HTTPS address to Fetch. Typed URLs, distinct providers and separately confirmed sources keep their exact-address flow. A link on a results list is distinct from a successfully read page. See [source checks](chat-runtime.md#from-a-search-result-to-a-source).

### Correcting a reference

In a reference-only chat, a result can appear first in a list and still have the reference `p2`. The number belongs to the exact result in this turn. Its position in a subsequent search can change.

In the development version, if the model supplies only the exact public URL of an already delivered and still eligible result, a local rejection can include the correct short reference. Vey opens no page for the rejected call. A new proposal goes through the normal permission and budget checks. The hint does not repeat a URL or grant access to any other page.

A search can also return useful leads with no link the app can read automatically. If the model tries a reference in that case, Vey can explain that it sent no page request. This differs from a reader service returning HTTP 404. The notice cannot establish whether a page exists or whether the links would open in a browser.

On Apple devices, the explanation can accompany the rejected reference after the model receives these results. A later search with a usable reference can still lead to a read. On Android and Windows, a single rejected reference after one verified automatic DeepSeek search can show the explanation on the current error. It disappears when the failure or permission changes. Neither path adds a request or changes a link.

## When the model checks the same source again

In the current development source, two identical automatic read requests in **one assistant message** can share one observation. The first call gets the evidence. The other gets its own brief receipt. That receipt identifies a shared observation and does not claim that the site confirmed the result twice.

As soon as the model has seen the result, it can ask again. The next message starts with no stored lookup results. The host checks the current route, permissions, time and remaining allowance before making a fresh request. For instance, if the model proposes the same timetable twice together and then asks again, it can receive both versions. Each independent check still uses one of the two DeepSeek read attempts.

This applies to eligible ordinary chats with official DeepSeek search and result references or supported standard Exa and Tavily services. It skips incomplete and empty results, manual approvals, temporary chats, research, direct device reads and private connectors. The host records the IDs of [confirmed shared siblings](https://github.com/wxen/agents-sdk/blob/b766c3b1f06be0510ddc95076cf291399ca00677/docs/integration.md#account-for-a-shared-read). It clears that ledger at the next user message.

### Before sending a group of lookups

In an ordinary Android or Windows chat with automatic DeepSeek result references, Vey can check a group of built-in web proposals before sending the first one. A malformed argument or a reference absent from the earlier delivered results can already make the entire group unusable. Rejecting that group locally saves an earlier search or read that would otherwise be discarded. A search in this same group cannot supply a reference to a sibling proposal.

This check adds no model request. It leaves valid groups, including a new read of an earlier page, under their normal permissions and turn limits. Changing connection or permission settings and pressing Stop can still interrupt a later handoff.

### A pair immediately after a successful read

Suppose the model has seen the timetable and then asks for it twice in its next message. On an eligible ordinary DeepSeek turn, Vey can spend the second and last page attempt on one new Fetch. It retains both new call IDs. The second ID has no separate network path. After a complete read it gets a sharing receipt. If the result is incomplete it can only get a skipped status. A fresh request can still return unchanged or cached content.

This requires the same approved automatic account, a public reference returned to this model, an intact previous page, two matching proposals without other text or calls, and room for both results. The [agent decision](https://github.com/wxen/agents-sdk/blob/b766c3b1f06be0510ddc95076cf291399ca00677/docs/integration.md#one-fresh-read-for-two-new-proposals) counts every ID against the original proposal limit. A third independent read, revoked settings, Stop or a full allowance cannot trigger a new request through this rule.

On Apple devices this uses the existing answer-only step. If the reader cannot confirm the update, the host reports the gap and marks the earlier information as potentially stale. Android and Windows previously stopped at this repeated pair. After a usable new read they can issue one additional, potentially billable answer request without tools. A transport failure still ends that path. The ordinary [answer from search results](#answer-from-search-results-if-reading-fails) preference covers a different case where no page text was received.

On Android and Windows the refresh also works through a fixed proxy with direct fallback disabled. The search, both reads and the last answer use the same route. A changed or disabled proxy, a revoked approval or an authentication failure stops the handoff. The setting for answering from search snippets on a failed first read still requires a direct connection. The optional local cache note also stays limited to direct connections.

The [Apple](../tests/apple-research-modes/WebChecks.swift) and [shared client](../platforms/shared/tests/engine.cpp) fixtures check the earlier and current editions, the number of calls and the outcome after a failed refresh.

## Following a cited record

In ordinary chat, Vey asks the model to copy the exact URL returned with a cited record. This sentence is present when the attached menu includes a trusted search tool or page reader. Turning off both removes it from the next request. It does not initiate a lookup. Research synthesis keeps its own labels.

A model can still give an incomplete or incorrect address or cite a source beyond its scope. Check whether the page supports the specific claim. Search excerpts can establish less than the full document. The app never reads a site just because the model has displayed its address.

A proposed search with a long number marked as an order, registration or similar personal identifier can require review, including numbers split into groups. A separate lookup without the digits still follows the ordinary policy. Vey passes the approved query unchanged.

### When all entries are unusable

A normal empty list means the search returned no matches. The official DeepSeek adapter can also receive entries but accept none, for example when each entry lacks a usable HTTPS address or excerpt. The app distinguishes these cases when its decoder can confirm the latter. An unusable result does not establish that the underlying record is absent. Vey keeps the address checks and does not automatically change HTTP links to HTTPS.

This diagnostic leaves the current call and spending limits in place. On Apple devices the existing tool response tells the model that no evidence was delivered. On Android and Windows, the live error explains why the search failed. Reopening the conversation shows the original stored failure. A failure to read a page after a successful search has its own [completion option](#answer-from-search-results-if-reading-fails).

## Apple devices

1. Open **Settings → Services → Add service → Web search**. Pick the API format, enter a dedicated key or explicitly enable the Tavily trial and save. Keep a proxy on this service if you use one. A connection test is a live query that can consume quota.
2. Expand **Web tools** in Services. Choose **Chat search**, **Read a link** and **Research search** independently. A saved service becomes a choice. Adding Tavily or Brave alone does not send requests to it.
3. Use **Disabled** for an operation you do not want. If a pinned account, service or endpoint changes, check and reselect it. If its proxy is missing the request stops.
4. For a research turn, inspect **Plan**. Search before analysis and access to tools during synthesis are distinct. Allow follow-up tools and **Allow reading links during synthesis** to make the reader available. Both are enabled in new plans. Automatic research does not send an advance search. Manual research can share an initial search among workers.

Automatic mode retains Exa priority for existing profiles. If the DeepSeek and Exa paths do not apply, enabled built-in search may use DuckDuckGo. Explicit built-in reading goes from the device to the approved site. These two built-in routes have separate settings in **Proxies**. An explicit binding to a built-in route takes precedence over automatic use of a chat key. A multi-line research question is converted to a bounded, single-line search phrase. The full user question remains in the analysis.

The [iPhone test screen](screenshots/iphone-en-web-tools.png) shows a keyless reader after relaunch, with search and research still on automatic. The screenshot predates the separate context switch.

### Direct reading of a public PDF

The built-in Apple reader can use the text layer of a public PDF returned by the same approved HTTPS request. It uses [PDFKit](https://developer.apple.com/documentation/pdfkit/pdfdocument) and checks [copy permission](https://developer.apple.com/documentation/pdfkit/pdfdocument/allowscopying). It does not follow embedded links, run OCR, unlock protected files or send the document to another reader. A successful excerpt can enter the reply context of the chosen chat model just like web page text.

The existing download limit is 1,400,000 bytes. The reader examines up to 32 pages and returns up to 12,000 UTF-8 bytes of text including page labels. It marks a partial read when a page lacks usable text or an input was shortened. Cancellation is checked between pages. A large download, a scan with no usable text, missing copy permission or an invalid file can leave the link unread. The activity record and source list distinguish those cases from a returned excerpt. Text-layer order can differ from the visual order of columns, tables or footnotes. Check the page against the original before relying on a disputed number.

The connector selected for hosted reading retains its own file format limits. Direct reading will not silently replace it.

### A successful response can omit the article

The built-in reader on Apple devices handles a duplicate quote in an icon attribute, comparison operators in a script and nested navigation without losing later article text. Unfinished markup can leave the earlier text available as a partial result. Neither a successful status code nor the absence of a truncation marker guarantees that a requested fact was present. The [local MCP Tools operation](https://github.com/wxen/mcp-tools-sdk/blob/main/docs/integration.md#local-execution) consumes supplied text and never opens another address.

## Windows and Android

Use **Settings → Tools** to choose a connector or turn off each operation. Eligible DeepSeek accounts offer automatic lookup without saving a second key. A plan can opt out of reviewer searches. See the [shared client instructions](../platforms/shared/README.md) for per-operation limits and what a user can inspect before allowing a request.

If you add a key to an existing official DeepSeek profile on Android or Windows, choose **Save and use**. Plain **Save** preserves the earlier selection. You can reselect the edited model to activate its eligible tools later. A review for one send never selects the changed route permanently.

### Try search without a key

On Android and Windows, open **Settings → Tools → Enable Tavily keyless search**. It appears for a selected, directly connected remote model in ordinary chat when no web service is saved, automatic DeepSeek lookup is unavailable and you have not explicitly turned off search. If you already use a search service or a proxy, set up a connector in Services and select it in Tools.

Setup saves and selects a limited [Tavily keyless trial](https://docs.tavily.com/documentation/keyless) on this device. It sends no query. When the model searches, Tavily receives the search terms and the model can receive excerpts. No paid key is attached or substituted if the trial reaches its limit. The selection also applies to future conversations. To stop search, set **Web search** to **Off**.

The reader has a separate control. A working automatic device reader becomes **Read on this device** so you can keep using it after adding a search connector. An explicit **Off** stays off. Setting up search does not activate Tavily Extract. If setup stops after saving the connector, check both selections in **Tools**. Select the saved keyless service for **Web search** to finish setup.

### Answer from search results if reading fails

Apple can label a [completed reply with no page text](chat-diagnostics.md#a-local-notice-for-an-unread-page) using the existing response. The additional model request and its switch below apply to Android and Windows.

On Android and Windows, open **Settings → Tools → Answer from search results if reading fails**. It starts on. Switch it off to keep ordinary search and page reading while ending a failed hosted read without an extra answer request. A later opt-in applies to new sends. A change made after an answer request has left the device cannot recall it.

For example, the model searches for opening hours and receives links and excerpts. It tries to read a result, but the reader service address cannot be resolved. Vey can ask the original model once to finish using the available evidence and identify what it could not verify. It supplies a missing-page notice and no new tools, without retrying the website or selecting a backup service. The reply and its details identify the service failure. A successful search and a failed read show **1** search with results and **0** reads with page text.

While the reply streams, Vey keeps a short notice above it. A completed reply can retain **Only search excerpts were available** through a local branch, a restart or a language change. The chat stores a single flag for this notice. The individual failure reason and tool counts stay in the open view. The client requires a matching completion receipt from the native engine. It cannot reconstruct this flag for older messages from a phrase in the answer or an incomplete progress event.

Reading aloud, sharing an answer on Android and exporting a chat as Markdown include the qualification. **Copy** keeps the exact reply, including code. The flag and notice stay out of the model history, saved note text and device transfer format. A copy imported on another device therefore lacks the local notice.

This can cost one more model request compared with stopping at the failed read. Search material already in the request can count as input again. An attempted page read may still incur charges at the reader even when Vey received no body. The operation stays within the original turn and context limits.

This limited path covers the first ordinary text question on a direct, explicitly saved route. It supports official OpenAI Chat Completions with the same official Tavily or Exa service for search and reading, or official DeepSeek with its paired Search and Fetch tools and a verified result reference. In the single-search case the automatic search must already have delivered usable, unshortened results to the same model. The next proposal must be a single automatic read of a link from that list. A timeout or DNS failure can qualify when the reader returned no bytes or HTTP status.

Automatic DeepSeek Fetch can also qualify after a confirmed HTTP 404 from the official Fetch endpoint. The read must use an exact reference from the search delivered in this turn, with the current setting confirmed at preview. The original page may still exist. The model receives a fixed notice that no page text was returned and a request to distinguish the available search excerpts from unverified claims. The service error body stays out of the conversation. The [native checks](../platforms/shared/tests/engine.cpp) cover cancellation, unexpected response metadata and a tight budget. The [renderer checks](../platforms/shared/tests/grants.cjs) cover the switch and the local notice. The live status identifies DeepSeek Fetch and HTTP 404. After reopening the conversation, only the general excerpt notice remains.

After 1.8.0 the same switch can also apply when the first response proposes two distinct official DeepSeek searches together. Both must complete automatically and deliver intact results in the next model request. Only a single automatic read of a verified result reference followed by an official Fetch 404 qualifies. Different searches can return the same URL. It retains one reference. Partial, skipped, duplicated or ambiguous lookups do not qualify. A timeout or DNS error after two searches follows the original failure path.

Use native progress, standard conversation length, an unchanged model and route, no prior messages, no supplied links, attachments, memory, custom instructions, MCP selection, manual review or research workers. A proxy, fallback route, temporary chat, stale settings, stop, rate limit, billing or credential error, any other HTTP response, malformed data, unexpected target or partial transfer prevents the extra request. A 404 from a search, model request, different reader or the website itself also stops this path. Device reading retains its separate handling of unavailable text. This switch cannot enable any web tool or add a new recipient.

### Read on this device

On Android and Windows, paste a public HTTPS article link into an ordinary conversation. The model can ask to read that precise link. On a fresh setup with an eligible directly connected model and no saved web service, **Auto** offers the built-in reader. Official DeepSeek Search and Fetch take precedence. Creating a new conversation never resets a previous preference. Existing profiles can choose **Settings → Tools → Read a web page → Read on this device**. Choosing **Off** removes the tool.

This choice is independent of search. To combine a configured search service with local reading, keep the search selection and explicitly select the device reader. If using official DeepSeek search, only the search uses its tool API. Excerpts sent back to the model may count as input. Direct reading needs internet access. It does not provide a search index or use a browser login. The site receives a GET request from the device without a model key or cookies.

The device reader accepts up to two distinct public page attempts per reply. Use an exact HTTPS link from the typed question or a previous search result delivered to the main model in the same turn. A guessed link, a worker report and a link generated alongside a search do not qualify. The client does not follow redirects. Use simple URLs without a port, query, fragment, encoded path or credentials. The connector does not activate on local-only chats, a model with a proxy or direct fallback, an unavailable model route or a one-turn switch. Vey will not use direct requests to get around a failed hosted read.

This reader supports complete UTF-8 or ASCII HTML and plain text responses up to 1,400,000 bytes. It requests at most 20 seconds per read, extracts at most 12,000 UTF-8 bytes before the turn budget is applied and marks excerpts. JavaScript, PDF and other file formats are outside this path. A failed read reports unavailable evidence to the model. An HTTP success alone cannot confirm a specific claim.

Use strict confirmation if you want to inspect the website, exact link and model before each page request. A temporary chat or a turn carrying notes or extra private context retains its own review. Review of an individual destination does not grant automatic permission for a later address.

The transport checks the address before connecting. It uses the OS resolver and refuses non-public destinations according to the [IPv4](https://www.iana.org/assignments/iana-ipv4-special-registry/iana-ipv4-special-registry.xhtml) and [IPv6](https://www.iana.org/assignments/iana-ipv6-special-registry/iana-ipv6-special-registry.xhtml) special-purpose registries. Some networks use local address translation for public sites. That can make direct reading unavailable. On Windows, [the socket callback](https://curl.se/libcurl/c/CURLOPT_OPENSOCKETFUNCTION.html) sees the address selected by libcurl. On Android the host checks and uses the same resolved address. The ordinary provider and proxy paths remain separate.

## What to check before sending

A provider can see your query or link. The selected model may receive titles, dates, addresses and excerpts. Queries derived from a message, an attached file or a private note can reveal its contents. Brave uses a GET request whose URL contains the encoded query. Keep the approved destination and its logging practices in mind. A model response can repeat an excerpt even when raw tool output is not retained.

Use a short public HTTPS link without a query string, fragment, custom port, private token or escaped path for a third-party read. A request is bound to a single link. A changed URL or reported extraction failure can yield no usable page, even if the HTTP response was successful. A page reader is not a crawler. Search and reading do not sign in to websites using your browser cookies. Some interactive pages contain no usable text.

Hosted responses can be shortened. The clients display partial results and reject failed or unrecognized reads. Vey never switches a keyless trial to a paid key to avoid a limit. The [Tavily guide](https://docs.tavily.com/documentation/keyless) documents the trial. On 24 December 2026, a single public documentation query returned HTTP 429 before extraction was attempted. The service can impose limits at any time.

### Offline transport checks

Use `python3 -IB platforms/android/tests/public-page.py` with a JDK and C++17 on macOS or Linux. Use `sh platforms/windows/tests/public-page.sh` with a current libcurl development package to check the shared policy, media handling and socket callbacks. On Ubuntu the [libcurl4-openssl-dev package](https://packages.ubuntu.com/noble/amd64/libcurl4-openssl-dev/filelist) supplies the headers and link library. Both runners use synthetic data. The shared engine and renderer tests cover the menu, ordinary and strict consent, restart, host routing and the returned text.

## Verification

The [Apple integration fixture](../tests/apple-research-modes/WebChecks.swift) and [shared client tests](../platforms/shared/tests/web.cjs) cover routing, keys, consent and failures. They exercise the production provider code with in-memory responses or a simulated bridge. Results establish request construction and the declared boundaries in those cases. Paid access, live content quality and latency require separate checks.

In a separate [live Apple check](../tests/apple-built-in-web/README.md) on 24 December 2026 UTC, both built-in web tools received HTTP 200 and passed content checks. No paid search API or chat endpoint was used. Public sites can still be unreachable or return a challenge. For the separate question of when tools reach the model, see the [multilingual selector study](https://github.com/wxen/mcp-tools-sdk/tree/0f6dc3b60eec6761260c4c63cf3c97b04e500f87/tests/selection).
