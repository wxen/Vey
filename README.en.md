# Vey

[English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)

Vey is a local-first AI chat app for iPhone, iPad, Mac, Windows and Android. Connect your own models and tools, keep your chats on the device and start with a question. No Vey account is required.

[GitHub releases](https://github.com/wxen/Vey/releases) · [Gitee releases](https://gitee.com/wxever/app/releases) · [Changes](CHANGELOG.md) · [Platform support](docs/platforms.md)

<p align="center">
  <img src="docs/screenshots/mac-en-home.png" width="49%" alt="New chat on a Mac with the light theme">
  <img src="docs/screenshots/ipad-en-160.png" width="49%" alt="The chat and sidebar on a physical iPad">
</p>

Mac and iPad (10th generation), captured on real devices in English. Android examples show a [local calculator conversation](docs/screenshots/android-en-chat.png) and the [tools available in that chat](docs/screenshots/android-en-tools.png). The example model is simulated.

## Vey 1.8.0 Preview

[Choose a package and verify its checksum](docs/release-1.8.0.md) · [GitHub](https://github.com/wxen/Vey/releases) · [Gitee](https://gitee.com/wxever/app/releases)

Select [part of a text attachment](docs/attachments.md) before sending. Find a decision deep in a document, include its conditions and check the excerpt before it leaves your device.

Open [Web sources](docs/reply-sources.md) under the latest eligible reply to see which links appeared in search results and which returned page text. Other public sources sent to the model are listed separately.

Use [View table](docs/reply-appearance.md#work-with-a-reply-table) to filter rows, compare prices or sort dates on your device. Copy and speech keep the original order.

Switch between [saved chats with drafts](docs/message-actions.md#return-to-an-unfinished-message). Unsent text stays in memory until the app closes. Vey also checks [alternative tool arguments](docs/chat-runtime.md#correct-a-tool-call) before asking to run a remote tool.

Choose [In-text emphasis](docs/reply-appearance.md) in Appearance. Standard, Subtle and Headings only change the reading view. Subtle is the default. Nested lists keep related steps together.

A [reply heading](tests/apple-markdown/README.md) now ends at the next line. Lists, prices and powers keep their meaning. On Apple devices, [compare a new transcript with your corrections](docs/voice.md#recover-a-dictation) before adding it to the draft. On Android and Windows, tap the same speaker again to stop reading, or use the stop button at the top of the chat.

[Local reading](docs/voice.md#reading-formatted-replies) uses the words in the reply, including link labels and literal code. Copy still gives you the original Markdown. When an answer cites entries 3 and 7, both numbers stay visible and are read in order.

On Apple devices, [select text](docs/message-actions.md) across paragraphs, lists and tables, or switch to the original Markdown. Chat exports now retire stale reads when you change conversations or formats.

## Vey 1.9.0 · Build 24 in development

[Find an earlier message](docs/history-search.md) by a phrase from the middle of a long reply. View the matching words in context. The search runs on this device.

On Apple devices you can [include a correction with a text file](docs/note-scope.md#include-a-correction-with-one-text-file) for one reply. The reviewed note stays separate from your message. On Android and Windows, [review the notes selected with a text file](docs/note-scope.md#review-a-correction-while-sending-a-text-file) and add the correction for this reply if needed.

On Android and Windows the model can [search permitted notes during a reply](docs/note-scope.md#let-the-model-search-during-a-reply) when a short follow-up leaves out a project name. Switch off **Search saved notes in chat** in Tools to keep only initial matching.

In source after build 24, Apple users can [make the same choice in Manage tools](docs/note-scope.md#choose-when-apple-devices-can-search-notes). Leave **Saved notes** on to keep the initial selection.

In source after build 24, [separate queries that return one saved note](docs/note-scope.md#multiple-searches-for-the-same-note) can share its text in the same message. A later request searches again.

When the model has seen a page and then asks twice for it in the same message, Vey can [check again once](docs/web-routing.md#a-pair-immediately-after-a-successful-read) within the current DeepSeek allowance. This can incur a new read and, on Android or Windows, one additional model request.

If the first words take a while, [the status line](docs/chat-diagnostics.md#a-response-can-start-before-text-appears) can confirm that more data arrived. It makes no prediction about the time remaining.

Type a question, open the attachment and choose [Find from question](docs/attachments.md#find-a-passage-from-your-question). Vey suggests up to three passages on your device. Check the date and exceptions before choosing **Use selection**. If you already selected an excerpt, suggestions stay inside it.

In ordinary Apple chat, [long attachment previews](docs/attachments.md#what-the-model-knows-about-a-long-attachment) can tell the model that text was omitted. A lookup may add paid requests. The app can combine overlapping passages when results from the same file would exceed the budget.

[Correct a saved note in one chat](docs/note-scope.md) without changing the original in other conversations. Open the notes under a later reply to compare or restore the original.

Two identical automatic [web requests](docs/web-routing.md#when-the-model-checks-the-same-source-again) proposed together can share one result. A later request can check the source again within the remaining allowance. Android and Windows also [preserve your reading position](docs/reply-appearance.md#reading-while-the-answer-settles) when supported text finishes formatting.

## Previous preview · Vey 1.7.0

If dictation misses a word, replay the recording and try again. If a streamed reply pauses, the next words keep their place. In ordinary chat, a model can now link directly to the sources it used.

[Choose a download and check its SHA-256](docs/release-1.7.0.md) · [How recordings work](docs/voice.md) · [Search and reading](docs/web-routing.md)

Both Android APKs use a development signature. Choose the standard APK for system dictation or the Whisper APK for local transcription and retry. A Play installation uses a different signature. Keep your existing data when choosing an update. Both portable Windows ZIPs are unsigned and require WebView2. Build the Apple targets with your own signing team.

- On Apple devices, [dictation recordings](docs/voice.md#recover-a-dictation) stay on this device until you delete them or choose a retention period. Replay an unclear take, choose the spoken language and review the new transcript before putting it in the draft. With the supported Nova-3 service, opt in to live text if you want the service to receive audio while you speak.
- Tap empty space to hide the keyboard without clearing the draft. For hold-to-speak, keep the original height or let the keyboard slide down. The recording indicator stays above your finger.
- On Android, the [offline APK](platforms/android/whisper/README.md) saves regular dictation before recognizing speech and lets you retry from **Recent recording**. System dictation returns text only. [Windows](platforms/windows/README.md) can save audio for a local retry with an installed speech pack.
- Ordinary chat can [link the web records it cites](docs/web-routing.md#following-a-cited-record). The app distinguishes an empty DeepSeek search from a response in which no entry was usable.
- If DeepSeek Flash spends the whole output allowance on reasoning, Vey can [show the limit and how to change it](docs/chat-diagnostics.md#no-text-after-reasoning). You decide whether to send again.
- Open the notes attached to a reply and choose **Don’t use in this chat**. To bring a note back, choose **Allow in this chat** there or in the notebook. [How the choice works](docs/note-scope.md)

<details>
<summary>More changes by platform</summary>

- On Apple devices, check the [calendar start and end times](docs/chat-runtime.md#calendar-time-ranges-on-apple-devices) and their UTC offsets before approving a read. The [diagnostics view](docs/chat-diagnostics.md#automatic-memory-on-apple-devices) can distinguish a saved note from a skipped, duplicate or incomplete attempt.
- If two notes have the same subject, [copy the title into the draft](docs/note-scope.md#include-a-title-in-the-body) to make the source visible to a model. Check the copied line before saving. A later rename leaves that line unchanged.
- Android and Windows can [read public pages directly](docs/web-routing.md#read-on-this-device). Paste a public HTTPS article into ordinary chat. A new eligible direct profile needs no reader key. For an existing installation, choose **Tools → Read a web page → Read on this device**.
- On an eligible direct connection without a search service, choose **Tools → [Enable Tavily keyless search](docs/web-routing.md#try-search-without-a-key)**. The limited trial sends search terms to Tavily when you search. You can switch search off and keep reading pages on your device.
- In Android and Windows, **Tools → [Answer from search results if reading fails](docs/web-routing.md#answer-from-search-results-if-reading-fails)** starts on. For eligible first questions the same model can finish from snippets if a hosted read times out or fails DNS lookup. This can cost one extra model request. Vey marks the reply when only search excerpts were available. The notice stays visible after reopening the chat on this device.
- After changing a model, key or proxy on Android or Windows, choose **Save and use** to select that route. A conversation with history still asks once before sending it to a changed recipient.
- On Android and Windows, **Memory → Allow notes for this model** can prevent repeated prompts for the same model and route. This option starts off. It does not grant access to other services.
- [Reply details](docs/chat-diagnostics.md) distinguish tools offered, calls proposed and calls started. With web tools, you can also see how many searches returned a result and how many reads supplied page text. Android and Windows can now test a saved model with a short sample. The provider may charge for the request.
- In Android and Windows [request details](docs/chat-diagnostics.md#locate-a-delay-in-a-completed-reply), compare the first request, any tool proposal and the first retained reply text. These are app timings. The card stays in the open chat.
- On Apple devices the built-in reader can [extract text from a public PDF](docs/web-routing.md) and flag incomplete pages. Editing a saved note checks for newer changes first.

</details>

<details>
<summary>Earlier releases</summary>

## What changed in 1.6.1

- On iPhone, keep typing after a reply without the transcript getting stuck as the keyboard opens. On Apple devices, the current reply renders incoming text in small batches and keeps number ranges intact in Markdown tables.
- Check whether a service can actually generate a reply. In **Settings → Services** on Apple devices, **Test reply** sends a short sample without chat history. The provider may bill it.
- Choose [provider caching](docs/chat-diagnostics.md) on compatible native Messages connections. Auto can reuse built-in instructions and tool definitions. Including chat content requires a separate choice.
- A research answer can cite the original excerpts it receives even when an independent report overlooks one. The activity sheet explains when context limits keep a page from opening.

## More in 1.6

- **Ask in ordinary chat.** A compatible model can [search the web, open a source](docs/web-routing.md) and calculate in a single reply. Use **Tools** beside the composer to inspect or change eligibility. No research mode is required.
- **Give a longer task a budget.** [Sustained thinking](docs/sustained-turns.md) has separate time, output and tool limits. The model may finish early. When space runs short, Vey can shorten a public page, keep its source and ask for a final answer.
- **See what the service charged for.** Usage details distinguish reported cache reads, new writes and ordinary input. The actual price and cache policy depend on the service. [Model windows and routing](docs/context-windows.md) are independent of the app’s input ceiling.
- **Return to your work.** On Apple platforms, an ordinary text draft can be restored in its own chat until the app closes. On Windows and Android, loading older messages preserves your reading position. On Android, reopening a lost renderer does not resend a request.

</details>

[Voice and live sessions](docs/voice.md) · [Research plans](docs/research-plans.md) · [Document references](tests/document-references/README.md) · [Canvas](tests/apple-canvas/README.md) · [Sub2API](docs/provider-sign-in.md)

## Start a conversation

1. Open **Settings → Services** and choose an API format. Supported families include OpenAI Responses and Chat Completions, Anthropic Messages, Gemini and DeepSeek.
2. Enter a trusted API root, a model ID and your own credential. A consumer subscription may not include API access. The app includes no model credits, developer keys or hosted inference endpoint.
3. Leave the proxy field empty for your ordinary network path, or supply an independent HTTPS proxy for that service. Check the connection and select the model in chat.
4. Send a message. Branch at an earlier message to explore another answer. Use a temporary chat to keep a conversation out of local history and saved memory.

Your conversation database stays local. Online providers receive the prompts and context needed for requests you choose to send. A research run can make several requests and cost more than a single reply. Read the [privacy notice](PRIVACY.md) before configuring external services.

## What you can change

- Choose an effort level from Auto to Max. [Check the actual setting](docs/chat-diagnostics.md#check-what-the-effort-slider-changes) for your model. Several positions can use the same API value or the same chat instructions.
- Use the tools you have enabled and connected. Turn off individual capabilities or exclude named MCP methods. Incremental execution is off by default.
- Review proxy assignments, limits and usage. Direct retry after proxy authentication failure is opt-in.
- Choose the language, colors, text and glass treatment. Script is the default mark. Supported launchers can switch to Fold or Bloom.
- Install a declarative connector from the [public catalog](https://github.com/wxen/vey-plugins), its [Gitee mirror](https://gitee.com/wxever/vey-plugins) or another compatible source. The Sub2API connector requires your own gateway.

The Apple client also includes local document and image recognition, peer sharing, a canvas and optional voice and media services. Windows and Android share a C++ coordinator with a packaged WebView interface. See the [platform matrix](docs/platforms.md) for boundaries and OS requirements.

[Agent controls](docs/agent-controls.md) covers memory, explicit MCP filters and progress updates. [Runtime details](docs/chat-runtime.md) explain routing, cache receipts and the end of a tool loop. [Mobile integration](docs/mobile-client-review.md) tracks platform behavior and follow-up work.

[Move a copy between devices](docs/transfer.md) using an encrypted file and a separate key. [Receive files and links](docs/apple-sharing.md) on Apple devices and review them in a draft. Read the [blinded client comparison](docs/paired-clients.md) for the latest measured results and limits.

For optional self-hosted voice, see the [local Whisper and Pipecat companion](examples/local-voice/README.md) and [recognition measurements](examples/local-voice/measurements/README.md). It runs separately from the application. For Simplified Chinese on macOS, compare [the original and converted transcripts](examples/local-voice/measurements/zh-hans/README.md).

An optional [local text service](examples/local-text/README.md) runs Qwen3 0.6B on one Apple Silicon Mac. It uses a separate download and credential. See the [actual notebook answers and limits](examples/local-text/measurements/README.md).

## Build

Open [Vey.xcodeproj](Vey.xcodeproj) in Xcode and choose Vey for iPhone and iPad, or VeyMac for macOS. Select your own signing team for a physical device. The public schemes build without a private preset. Source snapshots are pinned in [vendor](vendor/sources.json). See [Windows](platforms/windows/README.md) and [Android](platforms/android/README.md) for platform builds.

```sh
python3 scripts/vendor_sdks.py --check
scripts/test-store.sh
platforms/shared/tests/build.sh
```

[Architecture](docs/architecture.md) · [Verification](docs/verification.md) · [Client research](docs/client-research.md) · [SDK maintenance](docs/maintenance.md) · [Support](SUPPORT.md) · [Security](SECURITY.md)

## License

Source code is available under the [MIT license](LICENSE), subject to [third-party notices](THIRD_PARTY.md). The Vey name, application icons and artwork are [reserved](brand/NOTICE.md).
