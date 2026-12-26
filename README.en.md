# Vey

[English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)

Vey is a local-first AI chat client for iPhone, iPad, Mac, Windows and Android. Choose a model service, keep conversations on your device and decide which tools can act on a request. No Vey account is required.

<p align="center">
  <img src="docs/screenshots/android-en-home.png" width="30%" alt="Start a conversation in Vey">
  <img src="docs/screenshots/android-en-calculator.png" width="30%" alt="A calculator tool result in a local demonstration">
  <img src="docs/screenshots/android-en-appearance.png" width="30%" alt="Choose language, theme, text size and spacing">
</p>

These screens come from a physical Android phone. The conversation uses a simulated provider and the real calculator. [Windows layout in a local renderer](docs/screenshots/windows-en-home.png) · [Earlier iPad simulator](docs/screenshots/ipad-en-home.jpg) · [Earlier iPhone icon picker](docs/screenshots/iphone-en-appearance.jpg) · [Mac](docs/screenshots/mac-en-home.png) · [Review an image upload](docs/screenshots/android-en-consent.png)

## Preview · 1.5.0

Start with a question. The model can combine available tools in a normal reply. Open **Tools** beside the composer to see what the current chat can use and turn individual tools off. The model still needs a compatible service. Opening this list starts no model or connector request.

Open **Thinking depth** on Apple devices or **Reasoning effort** on Android and Windows. Select **Sustained thinking** to set an optional budget for a long reply. A finished answer can stop immediately. [Tool availability and limits](docs/sustained-turns.md) explains the cost of continuation and which capabilities each platform supports.

The home screen uses a text heading and a black accent that adapts to white in dark mode. Choose another color in Appearance. The launcher icon and its available alternatives are unchanged.

## Android · 1.4.2

Before connecting a model, try the offline demo to compare the lengths of two texts or send `/total` to count the characters in the current thread. It uses local rules. The separate calculator handles arithmetic such as `18 × 24`.

Open **Settings → Privacy policy** to read the complete policy offline in three languages. Use the flag under an AI reply to [report a problem](PRIVACY.md#android-ai-reports-and-deletion). The form opens only after confirmation and starts blank. You can also [build and verify a Play bundle](platforms/android/PLAY.md).

## Preview · 1.4.1

On Apple devices, **+ → Live voice** works while a draft is present. The speaker under a reply becomes its stop control, including while waiting for a network voice. [Voice and input](docs/voice.md) also offers optional automatic reading.

The new selector can offer multiple media tools for one brief. In [nine paired text tasks](tests/media-routing/README.md), the integrated client reached both correctly addressed permission requests on seven tasks, up from one. Neither client was allowed to execute a media job. See also the [document comparison](tests/document-benefit/README.md) and [failed compression experiment](tests/document-references/README.md).

[Open HTML from ordinary replies](tests/apple-canvas/README.md) or [manage Sub2API gateway keys](docs/provider-sign-in.md) in the Apple client.

## In development · 1.4

[Set a window for each model](docs/context-windows.md) and a separate input ceiling of up to 1,048,576 tokens. Optional routing offers a compatible larger model before history would be shortened. Review the new destination for this turn.

[Choose tools and a sustained thinking budget](docs/sustained-turns.md) in the existing settings. The model can finish as soon as the answer is ready. Supported continuations may incur additional charges.

[Choose search and page reading separately](docs/web-routing.md). Use Exa or Tavily to search or read a link, or use Brave Search in a temporary chat. In the development branch, ordinary chat can use permitted public sources without switching modes. If you set up only the official DeepSeek API, each message can use up to two paid searches and two paid page reads with that account. Disable either operation in web settings. The public application does not include paid credentials.

[Does preserving history help?](tests/context-benefit/README.md) On 18 fictional conversations, DeepSeek Flash answered six correctly under a simulated short window and 18 with the longer route. Supplying the full history manually also scored 18. Qwen3 0.6B answered two correctly in each condition.

## New in 1.3.1

Review the analysis settings and request count before starting research. Apple users can choose up to eight saved documents for a plan and keep follow-up library lookups inside that selection. [Plan a turn](docs/research-plans.md) · [See what was measured](tests/research-attribution/README.md)

## New in 1.3

Use multiple plugin directories side by side. [Connect a model on this device](docs/local-chat.md) with a dedicated key and start a separate chat when returning to an online service. If you change or withdraw a saved note while a turn is waiting, Vey checks again before continuing. See the [retrieval tests](tests/apple-recall/localized/followup/README.md) and [in-flight changes](tests/apple-evidence/README.md).

[Second decision trial](docs/decision-replication.md) · [Six-task comparison of parallel, serial and single answers](tests/research-schedules/README.md)

## New in 1.2

Set one to three questions for a research run and inspect the excerpts that were supplied. Open an answer's saved notes to make a correction or turn off a note. The effort slider previews native settings on supported models. See [how icon selection works](docs/icons.md), the [three-language retrieval study](docs/recall-precision.md) and the [latest blinded client trial](docs/initiative-trial.md). The test results include mistakes and limits.

## Start a conversation

1. Open **Settings → Services** and choose an API format. Supported families include OpenAI Responses and Chat Completions, Anthropic Messages, Gemini and DeepSeek.
2. Enter a trusted API root, a model ID and your own credential. A consumer subscription may not include API access. The app includes no model credits, developer keys or hosted inference endpoint.
3. Leave the proxy field empty for your ordinary network path, or supply an independent HTTPS proxy for that service. Check the connection and select the model in chat.
4. Send a message. Branch at an earlier message to explore another answer. Use a temporary chat to keep a conversation out of local history and saved memory.

Your conversation database stays local. Online providers receive the prompts and context needed for requests you choose to send. A research run can make several requests and cost more than a single reply. Read the [privacy notice](PRIVACY.md) before configuring external services.

## What you can change

- Adjust effort from Auto to Max. The app maps known models to their native controls and uses prompt guidance where needed.
- Enable selected notes, tool servers and research. Tools are matched to the question. Incremental execution is off by default.
- Review proxy assignments, limits and usage. Direct retry after proxy authentication failure is opt-in.
- Choose the language, colors, text and glass treatment. Script is the default mark. Supported launchers can switch to Fold or Bloom.
- Install a declarative connector from the [public catalog](https://github.com/wxen/vey-plugins), its [Gitee mirror](https://gitee.com/wxever/vey-plugins) or another compatible source. The Sub2API connector requires your own gateway.

The Apple client also includes local document and image recognition, peer sharing, a canvas and optional voice and media services. Windows and Android share a C++ coordinator with a packaged WebView interface. See the [platform matrix](docs/platforms.md) for boundaries and OS requirements.

[Agent controls](docs/agent-controls.md) explains how to search earlier notes, filter MCP discovery and choose progress updates on Apple devices. The [research comparison](docs/research-quality.md) measures latency, context size and answer quality separately.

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
