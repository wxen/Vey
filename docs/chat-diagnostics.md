# Check a connection, a tool call or a cache reading

## When a search succeeded but the answer failed

A search and the next model response can fail independently. During a regular chat Vey can show **Search returned results. The model service failed while generating the answer.** with the original HTTP status. This requires evidence of usable excerpts followed by a model service error in the 500–599 range. Ambiguous cases retain their usual error. The additional line is local to the current failure. It is excluded from the next model request. It does not retry, select another route, or claim that Vey read the pages.

In Apple chats using short search references, a page request must match a usable reference from a previously delivered search in the same turn. Sending a URL in the reference field is not sufficient, even if the URL appeared in search results. An unmatched reference issues no page request. A timeout after a valid page request is a different failure.

## Test the configured model

On Apple devices, open **Settings → Services**, select a remote chat model and choose **Check connection**. Reading a catalog shows which IDs the endpoint advertises. A service can still reject a request to generate a reply because the selected model, account or billing plan is unavailable.

**Test reply** sends the fixed sample “Reply with OK.” using the selected API format, model, credential, proxy and streaming setting. It requests an output limit of 128 tokens. The service may charge for the test. Vey omits the transcript, attachments, tools, custom sampling fields and cache markers. It checks for a complete visible answer, discards the text and shows the outcome. It never switches to a backup key, replays an interrupted request or retries a proxy refusal over a direct connection. Some reasoning models can use up this small allowance without producing visible text.

On Android and Windows, open an existing remote model in **Services**. Save the connection, model ID and stream preference first. **Check service** still requests the model list. **Test reply** makes a separate, explicit 128-token check using the saved configuration. The fixed prompt is the same as on Apple devices. A successful result confirms that the service returned a complete visible reply. It does not check the exact wording of that reply.

The test does not call a tool, record a chat, display returned model text or follow a proxy rejection with a direct retry. An existing proxy can still count the request and bytes in its local aggregate totals. Editing the form or closing the panel cancels the check locally. A provider may already have received the request and charged for it.

When a test fails, use the reported category to decide what to check.

| What Vey observed | What to check |
| --- | --- |
| No network connection | On first use, allow the networks you want the app to use in the system dialog. Look at the app’s wireless data permission in Settings. |
| Address could not be resolved | Check the host spelling and the current network. A failed lookup alone cannot establish the cause. |
| Connection refused | Verify the host, port, route and whether the service accepts connections. |
| Key rejected | Confirm the endpoint, API format and access to the selected model. |
| Insufficient credit | Check account billing. A public model list can remain available while credit is exhausted. |
| Rate limit | Consult the provider’s limits and wait before trying again. |
| Timeout or lost connection | The provider may already have received the request. Check activity and usage before starting it again. |

For an ordinary iOS chat without pending evidence validation, a connection can wait briefly for wireless access. The wait belongs to the original task. **Stop** cancels it. Opening a tool, selecting another recipient and retrying a completed action are separate decisions.

## A response can start before text appears

In ordinary streamed chat, Vey can show **Data received. Waiting for reply text.** A successful stream read can carry an initial role, a comment, metadata or part of a message. That does not tell Vey how the model is processing the request or how long it will take. Response headers alone do not trigger this status.

A local delay of 600 ms avoids changing the label on short waits. Text delivery does not wait for that delay. A visible reply, a tool transition, a cancellation or a new turn retires the pending status. The status stays out of the model request, conversation history and exports. Android and Windows can also show this between tool rounds while keeping an existing web outcome. Apple retains the previous tool review during follow-up requests.

In the development version after 1.8.0 the same line can change once more to **More data received. Waiting for reply text.** It takes another nonempty read at least eight seconds after the first accepted data, with no visible reply or completed tool call. A heartbeat can cause the update. Silence cannot. The line records a past observation. It cannot tell whether the connection is still active or how much work remains.

Android and Windows resume the latest eligible notice when the app returns to the foreground. They discard it if text or a new phase superseded it. On Apple devices a pending decision clears this notice. An enabled iOS [Live Activity](widget-integration.md) can distinguish waiting for the first answer text from waiting for a decision. These observations do not appear in saved or exported text.

A response containing only whitespace, invisible format marks or controls can finish without a visible answer. Vey treats it as an empty reply unless a distinct tool or stop outcome applies. For replies with visible text, the original formatting, joiners and variation selectors remain in the message. Apple can keep the progress row visible when the initial indentation spans more than one preview frame.

## Locate a delay in a completed reply

On Android and Windows, open **Request details** in the current conversation. Vey can show elapsed times for a completed ordinary reply. They start after the initial local send checks and any initial approval. They include work in the app and any later pauses for tools or review.

- **Preparing the first model request** records the first preparation event received by the renderer. This can happen before opening a connection.
- **First tool request received** requires a complete set of proposal events matching the native receipt. A request can still be declined.
- **Preparing the final model request** can appear after tool work. This line is omitted for an ordinary single request and when a later continuation retained earlier text.
- **First text of the final reply received** uses the first nonblank text from the retained reply. A draft discarded during a tool call does not set this time. An unstreamed response can arrive in a single event.

These are cumulative app times. Do not add the rows together or interpret them as separate estimates of server, network, rendering or inference time. The card will be absent if the event sequence is incomplete or conflicts with the final reply. It stays out of history, synchronization, clipboard contents and exports. The existing overall duration is separate.

On Apple platforms, enable diagnostics to inspect request timing, including any available transport intervals. Missing connection metrics leave that part of the delay unknown.

## The same route keeps asking for review

On Android and Windows, open the saved chat model in **Services**. Changing a key, model or proxy can invalidate the earlier selection. Choose **Save and use** to select the updated route. If you already saved the changes, select that model again at the top of the chat or follow the prompt in **Settings → Tools**. With eligible official DeepSeek settings, this can restore automatic search and page reading. Tools you turned off stay off.

**Save** keeps the existing selection. Confirming one send covers only that send. An older conversation still needs a review before its history goes to a different recipient. A current-message-only send leaves that history restriction in place. Strict confirmations and other sensitive operations retain their own checks.

## Check what the effort slider changes

Open the effort slider in an ordinary chat. The preview is a local example. A reply can use different settings after context routing, a custom output cap, a sustained-turn limit or a change of service. For the actual first request, check the field and value in the reply diagnostics on Android and Windows. On Apple platforms, enable diagnostics and inspect **API effort** during a turn. An emitted setting cannot tell you how much reasoning occurred.

- **Auto** selects a planning level at send time. A planning level can affect context selection even when the provider has no dedicated field.
- **Low, Medium and High** share the ordinary chat instructions. On a supported model they can select different API parameters. Some levels map to the same value. On other profiles the output limit or the notes chosen for the turn can still change.
- **Max** adds a request to consider the strongest alternative explanation and what would change the conclusion. It can also use a native parameter when supported. A longer answer does not establish better judgment.

For example, the bundled Vey Local Text profile with its default settings, no attached context and no saved notes uses a fixed output cap of 2,048. A short first question can produce identical requests at Auto, Low, Medium and High. If the model cannot check an external fact, verify the source separately. The optional local service keeps network tools offline.

The separate Apple Model Lab tests isolated requests. With its instruction option on, it uses the comparison prompt and a fixed output budget. For a production chat, inspect the actual chat receipt and [the local adapter checks](../tests/apple-effort/README.md).

For explicit levels in ordinary chat on Apple devices, a local preview can also show the output limit. The first request may differ after a change of route, an explicit override or a separate task budget. The preview omits the figure for Auto, sustained turns and ambiguous or unavailable limits. A service can expose the same reasoning parameter at two different output limits.

### No text after reasoning

In an ordinary chat with the official DeepSeek Flash profile, a reply can exhaust the output allowance before any text appears. When the service confirms that every output token went to reasoning, Vey checks whether **High** would leave enough room for the input. If it would, the local explanation gives the two limits.

1. Choose **Edit** below the question. The original stays in the previous branch.
2. Open **Thinking depth** next to the message box and choose **High**. This choice persists. Switch it back after the reply if you only need it once.
3. Review the draft before sending. The next request can take longer and cost more. Vey never resends it from this notice.

Auto and High may use the same provider reasoning setting. In that case, the change gives the response more room. It cannot guarantee a complete or more accurate answer. Only the reported counts appear in the explanation.

Vey keeps the usual error for uncertain cases. A missing usage field, a partially received tool request, an earlier tool round, a temporary conversation or an incompatible custom limit can all suppress the suggestion. Partial text remains available. The explanation is local to that failure and never becomes a message to the model.

## Automatic memory on Apple devices

When both automatic memory and diagnostics are on, **Details** can show the result of a background extraction for the active conversation. A saved entry, an existing note, a model decision to propose no note, an unusable response and an explicitly reported output limit are different outcomes. An existing note is reported only when a local lookup confirms the same text. The inspector receives fixed, localized labels. It receives neither the message nor the note body through this diagnostic.

These entries are kept in the local inspector, separate from the transcript. They can be included when you choose to share the inspector. Changing the active turn or destination, withdrawing permission, cancelling the task or disabling diagnostics can suppress a late diagnostic. A missing line does not establish whether the provider received a request or a note was saved. The app makes no additional model call to determine the outcome.

## Distinguish an absent report from a cache miss

In the development source after 1.8.0, **Input not read from cache** is the input count minus the number of tokens read from cache. Cache writes can be part of this difference. Do not add writes to it again. The figure alone cannot tell you how a service charges for the request.

Open **Request details** on Android or Windows. Expand **By model request** to inspect the first send and later tool or continuation requests separately. **Numeric fields** contains the recognized usage counters. A provider may omit some of them. An absent usage report stays **Not reported**. An explicit zero with a positive input count gives a 0% hit rate.

For example, suppose a first request reports 100 input tokens with zero reads and a second reports 900 input tokens with 900 reads. The full reply has 900 reads out of 1,000 input tokens, or 90%. If the first reading is absent, the full percentage is unavailable. The new summary on Apple devices and the shared client can show how many requests supplied both counts. Existing stored Apple summaries keep their original text.

The details for an eligible ordinary reply can also explain a change in request layout. An official DeepSeek turn can finish with the tool results and no function list. This changes the input prefix. The note describes the final request, without assigning a cause to any individual cache reading. It lives only in the local details for the matching reply. On Apple devices this is limited to the latest eligible reply. Android and Windows also require the directly selected, versioned official route without a proxy or backup. A failed or declined operation by itself cannot produce the note. No decision depends on it, and it does not create a usage reading.

A streaming service can send the text and report usage in a final event with an empty list of choices. A stopped stream may have delivered the text before those counters arrived. The client does not guess a read ratio or start another request to fill in missing data.

Vey 1.7.0 requests this event for ordinary Chat Completions on the [official OpenAI endpoint](https://developers.openai.com/api/reference/resources/chat/subresources/completions/methods/create/) and the bundled **Vey Local Text** sample with its original name, address and port. Other compatible relays and arbitrary loopback endpoints can reject the option, so they retain their existing settings. The local sample disables prompt reuse. A reported zero is expected there.

If a chat containing notebook references repeatedly asks to send, check [the Android and Windows model-specific note permission](note-scope.md#allow-relevant-notes-on-one-model).

### Reusing a longer follow-up

An eligible Apple chat can include a short record of which tools ran in the preceding exchange. In the development version after 1.8.0, Vey puts this temporary record after your current message. When the message comes back from history, its text can still match the start of the earlier request. The local record itself stays out of saved text.

This leaves more shared text when you paste a long brief. A service can still report no gain, particularly on a short exchange. An earlier tool result and a saved answer can differ. Counts for one request and the total across every call in a turn may move in different directions.

## Prompt caching on native Messages

Use a remote chat service with the Anthropic Messages API format. Select the cache setting in its editor. A short-lived cache entry can carry a separate write price. Services can impose size thresholds and vary their own retention rules.

| Setting | What Vey asks the service to cache |
| --- | --- |
| Auto | The built-in instructions and tool definitions on selected Claude families using a recognized API or relay. Custom instructions and attached external tools disable this automatic request. |
| Off | Vey adds no cache marker. The service may still operate its own cache. |
| System and tools | The current system block and earlier tool schemas, including any custom content. |
| Include chat history | The prefix and eligible messages, including prior replies, supplied notes and tool results. |

These controls apply to ordinary supported chat requests. Private chats, separate research workers and connection checks do not request these markers. Review the setting again after changing an account or destination. Other protocols use their own caching mechanisms.

Open the reply’s **Message actions → Details** on Apple devices. The input count for a Messages request includes ordinary input, cache reads and cache writes when the service reports all three. A first request may write a new prefix and read zero tokens. The next model request can reuse that prefix, including after a tool returns. A changed menu, system block, endpoint or cache lifetime can cause another write. A missing count stays unknown. The reported read percentage uses input tokens as its denominator. It is not a percentage discount on the invoice.

### When a relay reports two sets of counts

In the development version after 1.8.0, native Messages counters take priority over generic compatibility fields in the same response. A later native correction, including zero, still applies. A relay that reports no cache information leaves it unknown. The change affects how Vey displays usage. The outgoing request, provider cache and billing are unchanged. See the [decoder contract](https://github.com/wxen/ai-providers-sdk/blob/5dc3c6b1d0bd04e9e5686f029f8bbbf9df11f2e1/docs/providers.md#conflicting-usage-counters).

## Check a citation

Use [Web sources](reply-sources.md) below a recent reply to compare the URLs in it with the material supplied to the model. The source list is separate from the numerical call details and requires no extra model or page request.

## Check what actually ran

Open **Tools** beside the composer to inspect the configured menu. Compatible models can combine calculations, searches and public page reads in ordinary chat. Keep the services enabled and check the individual tool switches. A request to exclude a capability for one message can narrow the menu.

For an eligible, completed chat, open **Message actions → Details** on Apple devices or the reply diagnostics on Android and Windows. Vey shows three numbers from the client.

| Reading | Meaning |
| --- | --- |
| Tools in the first request | Tool definitions supplied to the first model request, after applying this turn's settings and limits. |
| Tool calls proposed | Requests decoded from the model during the reply. A proposal can name an unavailable tool. |
| Tool calls started | Calls that entered the local handler or began an approved request. A started call can still fail or return no useful information. |

When no tool starts, Vey distinguishes three cases in the reply details. A first request with no tools points you to the model and tool settings. If tools were offered and no call came back, the model answered without a structured request. A name or a JSON example in the reply is just text. If a call was proposed but no tool started, availability, argument validation and permission are worth checking. Missing counts produce no diagnosis.

**Calls skipped without approval** appears only when a request reached a local review and did not get approval. One reply can contain both a started tool and a skipped request. This count does not include an unknown tool name, an invalid argument rejected before review or a service outage. On Android and Windows, an expired approval also counts. The number stays local and disappears with the live details.

A reply showing 2, 1 and 1 might be a calculator call with two tools available. With the calculator disabled, a proposal for that unavailable operation can instead leave the started count at zero. These numbers refer only to Vey tools. They cannot establish what a provider did on its own servers.

The numbers stay in memory. On Apple devices the latest eligible exchange must still match the conversation, message content and model recipient. Additional context, including attached material or selected notes, can make that receipt unavailable. On Android and Windows leaving the conversation clears the live counts. Temporary chats, separate research runs, interrupted responses and restored history have no such summary. Missing data is not evidence of zero calls. Opening details never dispatches a tool.

On Android and Windows, a failed **Read on this device** can say whether the site name failed to resolve, a connection timed out, a secure connection failed, the site returned an HTTP status or no readable text was available. An eligible complete reply retains the last failed read category until the user leaves the conversation or a new read in the same reply succeeds. That local label and HTTP status omit the URL and page text. They are not part of the saved conversation or its export. A shortened source can still have valid tool counts when the model finished its reply.

When a hosted reader fails and [the model finishes from search excerpts](web-routing.md#answer-from-search-results-if-reading-fails), Android and Windows keep a short notice above the reply. If you leave and reopen the chat, the notice still says that the model lacked the page text. The error category and live counts disappear. A search excerpt cannot establish what the full article says.

On Apple devices, expand **Activity** below a reply. A completed search can produce excerpts without a separate page read. A page read can return a partial document. Only a limited set of verified public site names can appear with the latest reply. A listed site does not guarantee that every line was read or that a particular claim was supported.

The next message can carry a small in-memory record of supported tool outcomes for the same conversation and recipient. Vey excludes raw arguments, source paths and tool response bodies. Cutting the previous exchange out of context, changing the recipient or leaving the chat invalidates the corresponding evidence. A missing receipt cannot prove that a tool was never used.

To review every send or lookup, keep the strict confirmation switch on. For routine public lookups on Apple devices, check the separate privacy preference for public searches and page reads. An explicit opt-out from an earlier version is preserved. Vey still checks sensitive operations independently. See [web routing](web-routing.md), [research plans](research-plans.md) and the [privacy policy](../PRIVACY.md).

## A saved note appeared in the wrong conversation

Open the saved notes on the reply and choose **Don’t use in this chat** on the relevant note. The [scope guide](note-scope.md) explains how to restore it, which lookups it affects and why the previous answer can still mention it.

## When a lookup asks for confirmation

A previous version may have saved a choice to review public requests. On Apple devices, open **Settings → Privacy** and check **Allow public searches and link reads without asking**. The setting **Confirm each model request** takes precedence. An existing choice remains in effect after an upgrade.

The lookup sheet can explain which setting is active, whether a private chat or extra context is involved, or whether the service, address or query needs a closer check. Read the exact destination and arguments before deciding. Allowing one transfer does not change later permissions.

A direct page request may return HTTP 200 without a readable article. On Apple devices, the local activity view distinguishes invalid UTF-8, empty extracted text and a recognized browser check. It also preserves an HTTP failure status when available. A failed read tells the model to keep any search excerpts separate and cannot create a page receipt. A short page with usable text can still count as a successful read.

An HTTP response can contain a browser verification screen instead of the requested document. The built-in Apple reader recognizes one specific English verification notice when its title, entire message and host agree. Vey reports no article text in that case. It does not attempt to solve the challenge, retry it or switch readers. Other access pages may still need manual inspection.

## Local verification

Run the following from the repository root on a Mac with Xcode and the pinned SDK sources.

```sh
bash tests/apple-service-check/run.sh
bash tests/apple-research-modes/run.sh
bash tests/apple-markdown/run.sh
bash tests/apple-page-budget/run.sh
python3 -IB tests/apple-transport/run.py --require-cache-split
```

The shared native and renderer suites exercise the Android and Windows code paths against in-memory services.

```sh
sh platforms/shared/tests/build.sh
node platforms/shared/tests/message-cache.cjs
node platforms/shared/tests/numeric-markdown.cjs
node platforms/shared/tests/orchestration.cjs
```

The [runtime stress suite](../tests/runtime-stress/README.md) covers cancellation, queue pressure, long histories and sustained work. These checks use synthetic data. Live availability, real cache hits and device behavior require separate verification on a user-configured endpoint.

### Search succeeded but the reading service timed out

On eligible Android and Windows routes, the reply can still arrive from the same model with a local warning. **Reads with page text** will be zero. Treat information from a snippet accordingly. An unresolved reading service address says nothing about the availability of the original article. Review the [extra request and its opt-out](web-routing.md#answer-from-search-results-if-reading-fails) under **Tools**. An account, provider or HTTP failure remains a separate error.

### Search results and page text

A completed reply with a recognized web operation can show two extra counts. **Searches with results** counts search calls whose returned list contains a usable result. Five links in a single search count once. **Reads with page text** counts page calls that supplied text after Vey applied the model’s input budget. Two reads of the same page count separately. A shorter excerpt can count.

If the first count is one and the second is zero, the model may have received a link or a snippet. The app has no page text from a Vey read for that reply. A denied call, an empty search or a known failure contributes no successful calls. If Vey cannot account for the operation, it leaves these counts out. Temporary chats, research runs and legacy web result formats do not get this readout.

The counts describe what the client passed forward in a request. They cannot tell you which passages the model used, how complete a page was or whether the answer is accurate. These two numbers live beside the existing tool activity for the current reply only. Opening the details adds no model request or tool permission.

### A local notice for an unread page

On Apple devices, Vey can show a short notice above a completed answer, even with **Activity** collapsed. Vey received a usable search result and the page reader returned no usable text. This can happen when a server sends a verification page, or when a PDF has no readable text layer. A result may be just a title or a link. Check the source before relying on a claim about the full document.

The development version accepts one or two searches with usable results and one or two verified failed reads, with no successful page. Every proposal must be accounted for after fitting the results into the model input. This includes two overlapping result lists followed by a single failed read. When the app has already dispatched both automatic DeepSeek searches, it can identify another search blocked locally by that limit. The earlier unread-page notice remains eligible. The skipped search adds no result or permission decision. An unapproved action, an empty search, a tool from another source, an incomplete reply or a mismatched result cannot establish the notice. A later successful read in the same turn rules it out. Vey 1.8.0 uses the narrower one-search and one-read condition.

A single flag on the completed reply retains the notice when the conversation is reopened, branched locally or shown in a different language. It does not store the live tool counts or the reason for failure. Share, plain text, Markdown and on-device speech include the notice. Copy, JSON, saved note text, device transfers, model input and a configured remote speech service use the original answer. A transferred copy has no local receipt. Older messages without a flag keep their previous presentation.
