# Vey privacy policy

[English](PRIVACY.md) · [简体中文](PRIVACY.zh-CN.md) · [日本語](PRIVACY.ja.md)

**Updated 27 December 2026 · Published by wxen (Microsoft Store publisher wxhyy)**

Vey is a local-first client. It has no Vey account, central chat server, advertising network or developer analytics service. Vey does not automatically send the publisher your chats, API keys, voice recordings or usage statistics. If you submit an Android content report, the developer receives the information you provide in the form. This policy covers the public Apple, Android and Windows builds. Some features are platform specific.

**Sending a message in Vey 1.6.** With a new profile, tapping Send can send ordinary text and relevant chat history to your selected model without another prompt, including in a new chat. Temporary chats, attachments, changes of recipient and sensitive actions have additional checks. Your existing confirmation preferences remain in effect. Earlier versions may ask more often.

**Search and reading.** With web tools enabled, Vey can send a short public query to the selected search service without asking again. The page reader can receive a public HTTPS link from the current message or that turn’s search results under the same controls. The model can receive the links and excerpts. You can disable search and reading separately or require confirmation for each message and lookup.

**Automatic DeepSeek access.** When you select a model with a saved key at the official DeepSeek API and have no saved search service, automatic search and reading can use that model’s account and network route, including its configured proxy. On this route, each message allows up to two searches and two page reads in total. Requests from parallel research and requests that fail after dispatch count toward those limits. Providers may charge for these operations and for the additional text sent to the model.

**Provider caching in 1.6.1.** For eligible native Messages models, Auto can ask the selected provider to cache built-in instructions and tool definitions briefly. Custom instructions and external tools exclude a request from this automatic policy. You can turn the feature off or explicitly include custom instructions and tools. A separate choice can also include the conversation, such as messages, supplied notes and tool results. Temporary chats skip these Vey cache requests. The provider sets its own retention and billing policies and may cache independently.

**Follow-ups and service tests on Apple devices.** For one follow-up, Vey can tell the same model which supported tools ran, their outcomes and the names of eligible public sites that returned page text. These short receipts stay in memory in the active chat. The receipt does not copy page paths, query text or tool results. Your ordinary chat history and the provider's records are separate. Choosing **Test reply** sends a fixed sample to the configured model without your chat history or attachments. The provider may charge for it.

**Development builds after 1.6.1.** Excluding a saved note in one chat stores its identifier locally. It affects future note lookups in that conversation on this device. A new local branch starts with a copy of that choice. Nearby sharing and portable exports omit the choice. You can still transfer the note separately. Earlier messages, summaries and independent copies can contain the same text. Android and Windows also offer a manual reply test. It sends a fixed sample to the saved remote model without chat history or attachments. The provider may charge for it.

**Automatic notes on Android and Windows development builds.** Cross-chat notes are optional. A separate permission in Memory can allow the displayed model and route to receive relevant notes and replies that used them without another prompt during ordinary chats. This permission starts off. Vey stores the selected service identifier and route version on this device. It never transfers the permission to another model or device. Changing the selection or its route, turning off memory or enabling confirmation for every message clears it. A one-time send does not enable it. Sensitive matches, attachments, previously recovered excerpts and other recipients require separate review. Search and page reading still ask before a lookup on a turn using those notes or replies.

## What stays on your device

Vey saves conversations, settings, saved notes, extracted document text and activity counters under your device account. Windows uses per-user data protection. Android encrypts records using a key managed by Android Keystore. The Apple build uses the app container and SQLite for chat data and the device keychain for service and proxy secrets. Apple chat history is not separately password-encrypted. Protect your operating system account and device.

A temporary chat skips normal chat history and cross-chat memory. Clipboard entries, explicit exports, saved files, provider records and other applications have separate lifecycles. Local usage counters can still change. If you request notifications, a reminder can appear on the lock screen. Operating systems, keyboards, crash reporting, accessible backups and installed speech services may have their own settings and policies.

## Local chat and saved sources

A chat using the local text connector sends selected text and any permitted notes to a process on this device. Vey disables online helper routes and external fallback for the local turn. The local process can make independent network requests. Verify the operator and model installation yourself. Local chats and their branches stay outside the current nearby and encrypted transfer features. You control ordinary copying and file exports.

Changing a note can stop a request that still needs it. On Apple platforms this also applies to saved document excerpts. Vey cannot retrieve a request already handed to a provider or remove quotations in earlier messages, exported copies or independent records. Delete any earlier messages and exports separately. A catalog refresh can retain a copy of the directory and its display text on this device for offline access.

## When information leaves the device

| Action | Recipient and purpose |
| --- | --- |
| Add or test a service | The endpoint you specify receives its own authorization information and the request needed to discover or test capabilities. A connection test can use a small example query. Review the destination before sending. Image uploads require a new confirmation. Removing metadata does not hide people, text or other information visible in an image. |
| Send a chat or run research | Your configured provider receives your request and relevant conversation text, instructions, selected memory, attached data and tool results. Research can send several requests. If you turn on provider fallback, a failure can route the request to another configured provider. |
| Use memory or a second model | Relevant saved notes may be included in future requests. On Apple devices, optional automatic memory can send the current user message to a separate model after a completed chat reply. References to notes included with an answer stay on the device. A reply can repeat their contents. An optional progress model can receive public tool outcomes and counts. On Apple devices it does not receive your question, tool arguments or raw results. |
| Use tools or search | Search terms can go to DeepSeek, Exa, Tavily or Brave Search. Brave receives them in a GET URL. The keyless Tavily trial also sends queries to Tavily. The chosen reading service receives the full approved URL. Apple’s built-in tools can send a query to DuckDuckGo or open a page from the device, with independent proxy settings. An enabled tool server can receive a request for its tool list and, after approval, the arguments of a tool call. Vey can pass the results to the selected model. On Apple devices, a non-temporary chat can reuse a validated tool list in memory for up to five minutes for the same conversation, service and credential settings. Calendar tools can include authorized event information. |
| Use speech, vision or media | Where available, on-device recognition processes speech locally. If you choose online transcription, voice synthesis, a live session or media generation on a supported platform, that provider receives the selected audio, text or imagery. Streaming transcription sends audio as you speak. Discarding a transcript cannot recall audio already sent. Android voice input and playback are described below. |
| Refresh a plugin directory | The configured catalog host receives a request for a static index. The default locations are GitHub and Gitee. Gitee may deliver the public index from its content host. The catalog does not receive your model key or prompt. A configured gateway such as Sub2API can see the requests sent through it. |
| Share with another app or device | A destination you choose receives the selected content. On Apple platforms, nearby discovery advertises a local name. An approved paired device receives only the selected supported data. A paired recipient may keep its copy. One-time encrypted files contain only selected conversation text, notes and basic appearance. Anyone with the file and its separate key can read that copy. File locations, other apps and clipboard history are governed by their own policies. Apple share actions place incoming items into a local review before they can enter a draft. |
| Connect a messaging account | The selected messaging provider receives requests to check or send messages. A separate local inbox retains message and delivery state. |
| Use a per-service proxy | The proxy receives its own authentication information, the destination and connection metadata. If you enable direct retry after proxy authentication fails, eligible requests can go directly to the destination, revealing the source IP address it sees on that connection. |

Online services can see connection details such as IP addresses. They may infer an approximate location or process browser or device identifiers to deliver and protect their services. Fees, retention periods, processing locations and handling of your inputs depend on the service. Check its policies before connecting. Avoid sharing sensitive details and verify important AI answers.

## Android data and sharing

**Offline tools.** The calculator and offline text demo use local arithmetic and text statistics. They do not contact a model or use saved notes. Standard sessions store your inputs and results on this device. Temporary sessions skip saved history. A report, copy, share or export is a separate action.

**Chats and attachments.** Text shared into Vey opens as a draft. If you attach a text file and send it, its contents become part of the message. They can remain in a saved chat and be included in later requests. For an image, Vey sends a re-encoded JPEG after confirmation. The saved message records the dimensions and byte count. Sending the image again in a later turn requires selecting it again. Saved chats, notes, service credentials and settings remain on the device until you remove or replace them or clear Vey’s app storage.

**Voice.** Dictation requests microphone access and uses Android’s on-device speech recognizer when available. Vey puts the transcript in your draft. Sending it shares the text with your selected model. Vey does not send microphone audio to a remote transcription service on Android. Read aloud passes reply text to an installed speech engine and selects a voice marked for offline use. Optional automatic reading applies to completed replies while the chat is on screen and skips temporary and local chats.

**Android connections.** Vey uses HTTPS for model, tool, directory and proxy connections on Android, including the local text connector. A service or proxy can associate requests with an account through its API key or proxy username. On Android, automatic DeepSeek web requests stop if the configured proxy rejects authentication. The optional reporting form uses a separate connection described below.

**Android confirmation settings.** To review routine sends and web lookups, open **Settings → Sharing with AI services** and enable **Confirm every message and lookup**. Vey still asks before including saved notes, sending attachments, sharing history with a new recipient, starting parallel research or switching to a model with a larger context window. An enabled MCP server may receive a tool list request after you approve the message. Each MCP invocation requires separate approval.

**Copies you make.** Copy, Share and Export Markdown give readable text to the clipboard, the app or the file provider you choose. Vey does not encrypt these copies. Recipients may retain or sync them under their own policies. **Export encrypted copy** protects the selected data with a separate key. Deleting a chat leaves independent copies intact.

**Local text checks.** Android checks some request and reply text, selected context, tool arguments and results on the device for signs of restricted content. These checks can miss content or block text by mistake. They do not inspect image pixels, send text to a moderation service or file reports automatically. A partial reply may appear before a block. Vey clears that preview and omits the blocked reply text from saved history. The original question and an error may remain in a saved chat. A block cannot recall earlier requests.

## Android AI reports and deletion

**Opening the form.** Reporting is optional. Choose **Report AI content** in Settings or use the flag under a reply. Only after you choose **Open form** does Vey open Google Forms in a separate view inside the app. This HTTPS connection goes to Google outside Vey’s model proxy, even from a temporary or local chat. Google receives your IP address and browser information when the form opens, even if you close it without submitting. [Google’s privacy policy](https://policies.google.com/privacy?hl=en) describes its processing of connection data.

**Submitting a report.** The public form requires no sign-in and does not request or automatically record your email address. Vey leaves the fields blank and attaches no chat, file, key or user identifier. Choose a category and optionally describe the problem. Google Forms stores your response and submission time. The Vey developer is the sole person with access to the responses as form owner and uses them to review reports and improve safeguards. A description can identify you. Leave out personal details, quoted messages, links and credentials.

**Retention and deletion.** Reports stay in Google Forms until the developer deletes them. Vey has no automatic expiry for reports. Deleting a chat or uninstalling Vey does not remove a submitted report. For Android privacy questions or to request deletion, email [wxshyys@gmail.com](mailto:wxshyys@gmail.com). For deletion requests, give the category, approximate submission time and time zone. The developer may be unable to identify an anonymous report from those details. The developer receives your email address and message to handle the request. That correspondence is kept separately until deleted. Data held independently by Google or your model provider is subject to that service’s own retention and deletion procedures.

## Reading the App Store privacy label

An online service can keep a request and associate it with the account that supplied a key or signed in. The App Store label includes seven possible categories for these functions. They are messages, photos or videos, audio, other user content, browsing history, search history and user IDs. Other user content can include the instructions and notes used to personalize an answer. Browsing and search refer to pages and queries sent through the tools you choose. Vey does not read another browser's general history. The label covers optional connections. A particular request may use none of them.

## Your controls

- Choose a provider, inspect the destination and disable unused services. Remove saved service keys in the service editor. Revoke a compromised key with the provider.
- Turn off memory or remove individual notes. Delete chats, exported copies and external files separately. A local deletion does not delete an independent provider or recipient copy.
- Turn off microphone, camera, photos, calendar, network, Bluetooth or notification access using system settings where supported.
- Remove a trusted device to prevent automatic trust on future connections. Delete local application data through the platform’s controls. Keychain items can outlive an app installation, so remove the credentials first.
- Contact the publisher through [Vey support](https://github.com/wxen/Vey/issues). This is a public forum. Include only a short, redacted description. For a private security report use the [security policy](SECURITY.md).

Vey does not sell personal information or track activity across other applications. The publisher cannot retrieve local chat data or delete content held independently by another service. If this policy changes, the revised date and notice will be published here.
