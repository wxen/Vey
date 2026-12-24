# Vey privacy notice

[English](PRIVACY.md) · [简体中文](PRIVACY.zh-CN.md) · [日本語](PRIVACY.ja.md)

**Effective 24 December 2026 · Published by wxen (Microsoft Store publisher wxhyy)**

Vey is a local-first client. It has no Vey account, central chat server, advertising network or developer analytics service. The publisher does not receive your chats, API keys, voice recordings or usage statistics from the app. This notice covers the public Apple, Android and Windows builds. Some features are platform specific.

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

## Reading the App Store privacy label

An online service can keep a request and associate it with the account that supplied a key or signed in. The App Store label includes seven possible categories for these functions. They are messages, photos or videos, audio, other user content, browsing history, search history and user IDs. Other user content can include the instructions and notes used to personalize an answer. Browsing and search refer to pages and queries sent through the tools you choose. Vey does not read another browser's general history. The label covers optional connections. A particular request may use none of them.

## Your controls

- Choose a provider, inspect the destination and disable unused services. Remove saved service keys in the service editor. Revoke a compromised key with the provider.
- Turn off memory or remove individual notes. Delete chats, exported copies and external files separately. A local deletion does not delete an independent provider or recipient copy.
- Turn off microphone, camera, photos, calendar, network, Bluetooth or notification access using system settings where supported.
- Remove a trusted device to prevent automatic trust on future connections. Delete local application data through the platform’s controls. Keychain items can outlive an app installation, so remove the credentials first.
- Contact the publisher through [Vey support](https://github.com/wxen/Vey/issues). This is a public forum. Include only a short, redacted description. For a private security report use the [security policy](SECURITY.md).

Vey does not sell personal information or track activity across other applications. The publisher cannot retrieve local chat data or delete content held independently by another service. If this policy changes, the revised date and notice will be published here.
