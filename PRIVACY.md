# Vey privacy policy

[English](PRIVACY.md) · [简体中文](PRIVACY.zh-CN.md) · [日本語](PRIVACY.ja.md)

**Effective 24 December 2026 · Published by wxen (Microsoft Store publisher wxhyy)**

Vey is a local-first client. It has no Vey account, central chat server, advertising network or developer analytics service. Vey does not automatically send the publisher your chats, API keys, voice recordings or usage statistics. If you submit an Android content report, the developer receives the information you provide in the form. This policy covers the public Apple, Android and Windows builds. Some features are platform specific.

**Development branch only.** This paragraph describes unreleased changes. The published builds described below retain their existing permission behavior. In a new profile, sending plain text to your selected model can also send the relevant chat history without another confirmation, including in new conversations. A permitted public query can go to the search provider and a public link can go to a reader or the site itself. Results may go back to the model. If only the official DeepSeek API is configured, automatic search and page reading can use that account and its proxy with a limit of two searches and two page reads per message. Those requests may incur tool charges and additional model input charges. Turn off search and reading separately or enable confirmation for every message. Temporary chats, file sharing, changes in recipient and sensitive operations retain additional checks. Previously saved strict settings remain in effect.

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
| Use tools or search | The selected server, site or search engine receives the approved request. A tool result can be included in a later model request. The Apple built-in search uses DuckDuckGo when selected, or in automatic mode when enabled and no active Exa service is configured. In the 1.4 development version, a selected reading service can receive an approved full link. Queries can go to Exa, Tavily or Brave Search. Brave receives its query in a GET URL. The limited Tavily trial also sends data to its service. Built-in search and page reading have separate proxy settings. Eligible tool catalogs can be retained in memory for up to five minutes, scoped to a conversation and credential revision. Private chats skip this cache. Calendar access is requested for actions that need calendar information. |
| Use speech, vision or media | On-device recognition is local where available. If you choose network transcription, voice generation, a live session or media processing, that provider receives the selected audio, text or imagery. Streaming transcriptions send audio as you speak. Discarding the transcript cannot recall audio already sent. |
| Refresh a plugin directory | The configured catalog host receives a request for a static index. The default locations are GitHub and Gitee. Gitee may deliver the public index from its content host. The catalog does not receive your model key or prompt. A configured gateway such as Sub2API can see the requests sent through it. |
| Share with another app or device | A destination you choose receives the selected content. On Apple platforms, nearby discovery advertises a local name. An approved paired device receives only the selected supported data. A paired recipient may keep its copy. One-time encrypted files contain only selected conversation text, notes and basic appearance. Anyone with the file and its separate key can read that copy. File locations, other apps and clipboard history are governed by their own policies. Apple share actions place incoming items into a local review before they can enter a draft. |
| Connect a messaging account | The selected messaging provider receives requests to check or send messages. A separate local inbox retains message and delivery state. |
| Use a per-service proxy | The proxy receives proxy authorization, destination and connection metadata. Direct retry can disclose your source IP to the destination when explicitly enabled. |

Internet services can see network identifiers such as an IP address. Their data retention, processing location, pricing, content controls and use of inputs depend on your agreement with them. Review those policies before connecting. Avoid sending sensitive material you do not intend to share. Results generated by AI may be incomplete, inaccurate or unsuitable.

## Android data and sharing

**Offline tools.** The calculator and offline text demo use local arithmetic and text statistics. They do not contact a model or use saved notes. Standard sessions store your inputs and results on this device. Temporary sessions skip saved history. A report, copy, share or export is a separate action.

**Chats and attachments.** Text shared into Vey opens as a draft. If you attach a text file and send it, its contents become part of the message. They can remain in a saved chat and be included in later requests. For an image, Vey sends a re-encoded JPEG after confirmation. The saved message records the dimensions and byte count. Sending the image again in a later turn requires selecting it again. Saved chats, notes, service credentials and settings remain on the device until you remove or replace them or clear Vey’s app storage.

**Voice.** Dictation asks for microphone access and uses Android’s on-device recognizer where available. Vey places the transcript in your draft. Sending the draft shares that text with the selected model. Read aloud passes the reply text to the installed speech engine using a voice that the engine identifies as available offline.

**Connections.** Android uses HTTPS for model, tool, catalog and proxy connections, including the local text connector. Service and proxy operators may use an API key or proxy username to associate a request with your account. By default, Vey shows the destination and types of data before each message. If you turn off **Confirm every message**, Vey can reuse text approval for the same conversation and service until you close the app. Attachments, research and a proposed change to a model with a larger context window still require confirmation. An enabled tool server can receive a discovery request. Each external tool call, web search or page lookup needs your approval. The selected model can receive the results.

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
