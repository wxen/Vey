# Voice calls on Apple devices

## Recover a dictation

These controls describe the current Apple source. On Apple devices, use **Settings → Voice and input**. Choose whether tapping an empty area dismisses the keyboard. In **Hold input field** mode, keep the keyboard at its prior height or let it slide down. Neither action discards existing draft text.

The indicator normally sits above the input field or finger. When a finger reaches the top edge, the indicator can move below it to stay visible. The elapsed duration and bars come from accepted audio. Starting, quiet input, no frames arriving, a stalled source and transcription are separate states. A compatible device can provide feedback on the first actual audio, a slide into discard and the end of capture. Slide back before release to keep the take. File transmission cannot start while you hold at the 55-second limit.

For ordinary chats choose **+ → Dictation recordings** or open the list in **Voice and input**. A retained clip also appears beside the draft, even if the service returned no words. Tap the shortcut for playback and retry. Edit the result and choose **Use in draft**. Retry replaces the last insertion only in the same conversation and an unchanged draft. After sending, accepting a retry starts a fresh draft and leaves the sent message alone. If only tentative words arrived, the review screen labels them as partial. You can edit and accept them. Dictation never sends the chat message. Manual edits or changing chats dismiss the shortcut. Regular recordings remain until you delete them. **Keep recordings** also accepts a custom number of minutes, hours or days. When enabled, the limit applies to existing clips as well. Cleanup runs in the active app or at the next foreground launch. Temporary chat audio stays out of this list.

When retrying a saved recording, compare **My edits** or **Previous text** with **Retry result**. Vey retains one earlier version while you review the clip, giving priority to your edits. Switching versions does not transmit audio. Choose **Use in draft** to keep the words you want. Closing the review, deleting the recording or losing access clears the temporary versions. A request to transcribe again can incur a provider charge.

While holding to speak, wait until the app indicates it has received sound. Releasing during preparation cancels the attempt. A completed recognition and an interruption now have separate labels. At 50 seconds of audio, the indicator shows the 55-second limit.

Before uploading a finished file, Vey checks that the local copy can be opened. If the app closes between writing the final metadata and making it visible in the list, the next launch checks that record against the original file and completes the save. A recording still in progress at a forced quit can be lost. Neither an unconfirmed hold nor a discarded take is restored from an empty reservation.

The built-in [file adapter](voice-language.md) can send a selected recognition language. Use **App language** or choose a specific spoken language. With compatible Nova-3 services, **Show words as I speak** is an explicit per-route choice. While enabled, speech can be transmitted before release. Discarding cannot recall audio already sent. The file path stays the default. A failed stream never triggers another upload. A stored file retry is a separate explicit request and can incur another charge. See the [synthetic checks](../tests/apple-voice/nova/README.md).

On Android, the standard APK and Play build use text-only system dictation. **Record audio and history** saves a separate protected recording. With the [optional Whisper APK](../platforms/android/whisper/README.md), tap the microphone or hold the field in a regular chat to save audio before on-device transcription. Open **Recent recording** to play or retry. Earlier clips survive closing the app and can be reopened from **Saved recordings**. On Windows, local recognition requires a matching installed speech pack. Check the [Windows usage guide](../platforms/windows/README.md) before testing.


## Opening a call and reading replies

With a configured voice or chat route, use the waveform on an empty composer. With a draft, open **+ → Live voice** or **+ → Voice turns**. An empty profile keeps setup under Settings. The call page is also under **Settings → Voice and input → Voice chat**. Opening it leaves the microphone off. A local-only thread offers voice turns instead of a hosted live model. Dictation adds text to a draft and uses its own microphone control.

| Open with a draft | Choose before calling | Manage automatic reading |
| --- | --- | --- |
| ![Live voice in the add menu](screenshots/iphone-en-voice-with-draft.png) | ![Live model or voice turns](screenshots/iphone-en-voice-modes.png) | ![Voice settings](screenshots/iphone-en-voice-settings.png) |

Tap the speaker under a reply to read it. The same control becomes **Stop reading**, including while a remote voice request is pending. Tapping another reply replaces the current one. Automatic playback is optional and starts off. Enable **Read replies aloud** in **Voice and input**. Switching it off stops an automatic reading. A manual reading can still be stopped with its own control. Private and local-only replies use an available installed system voice. A remote speech service can receive the text being read. Stopping a request cannot recall text already sent.

The UI test on an existing iPhone simulator restored the original draft after both entry paths and found the reading switch. No microphone or call was started. [Silent boundary fixtures](../tests/apple-voice/boundary/README.md) check cancellation and replacement. A system synthesizer that reports no start within three seconds can lose the active indicator. Hardware audio quality and interruptions require a separate listening test.

## Reading formatted replies

The speaker under a message and the automatic reading preference use the same local text. For a recognized Markdown link the local voice reads its label. A visible bare URL remains text. Heading markers, emphasis delimiters, code fence controls and table rules are omitted from speech. The words in a heading, ordered list numbers, code bodies, operators and table values remain. Rows and list items get separate lines. Copy, share and model context keep the original source.

On Apple devices, [AppUI](https://github.com/wxen/app-ui-sdk/blob/26503088121098866560143e7eff4880526feee3/docs/replies.md) prepares the reading outside the UI thread. Stopping or changing messages invalidates the pending reading. A search excerpt notice stays local and comes before the reply. Local projection uses the original string for inputs over 65,536 UTF-8 bytes. Rendering limits can leave individual blocks literal. A recognized link with no visible words does not trigger playback by itself.

A configured Apple speech service still receives the first 8,000 characters of the original reply, subject to the existing request normalization. This may include Markdown and URLs. A local-only notice is never added to that request. If the service fails and local fallback is permitted, the local reading uses the full reply. Cancelling skips fallback. This change leaves live audio, voice turns and explicit speech generation separate.

For Android and Windows, see [the local reader](../platforms/shared/README.md#read-replies-aloud).

## Call modes

Open **Voice chat** and choose a mode before starting. **Live model** opens first when a compatible live service is ready. If only a working chat model is available, Vey opens **Voice turns**. A compatible live model can listen while speaking. **Voice turns** uses a chat model, a transcription step, and optional speech output. The microphone is off while the answer is generated or read. Switching modes never sends an existing transcript to another service.

| | Live model | Voice turns |
| --- | --- | --- |
| What starts capture | The user starts a call and the provider accepts the session. | The user starts the session, then taps or holds the microphone. |
| Transport | A provider-specific WebSocket with continuous microphone audio during the call. | A text request for each submitted turn. Optional recognition and speech services have their own routes. |
| Interruption | The live protocol controls overlapping audio. Some models are full duplex. | Stop the answer or start speaking again. This cancels the preceding request or playback first. |
| Images | Supported Gemini Live models can accept one user-selected still image after local preview and confirmation. | Text only. No images, attachments, tools or linked documents. |
| Context | Provider-managed live session state and a rolling local transcript. | Up to six completed question/answer pairs in this call. No existing conversation history, custom instructions, saved memories or retrieved notes. |

## Using voice turns

1. Choose the chat model and review its destination. The selected model can be a compatible local service on a loopback address or an authenticated remote service. The configuration screen displays the model, host, selected proxy and any direct-retry setting.
2. Choose **On device · Quality** or **On device · Performance** for local recognition. Both require a language that supports on-device recognition. The quality profile asks for punctuation. The performance profile uses larger capture buffers. A remote transcription service is available only when explicitly selected.
3. Choose **System voice**, **Text only** or a configured speech service. System speech is the initial choice, including when a network speech service is configured elsewhere. Private conversations offer local recognition and system speech or text only.
4. Select **Start voice turns**. This checks the chosen settings and credentials. It does not start the microphone or contact an endpoint.
5. Tap **Speak**, wait for the listening indicator and tap again to finish. With **Hold to speak**, press and hold, then release to submit or slide up to discard. A release while the device is still preparing cancels the turn. VoiceOver uses explicit buttons.
6. In a private conversation or with per-request review enabled, edit or discard the transcription before choosing **Allow and send**. The review applies to the text submitted to the chat model. A remote recognizer needs audio before it can produce a transcript.
7. Use **Interrupt** to stop an answer without starting capture. To interrupt and speak, use the microphone control directly. Finishing a reply never reopens the microphone. **Use transcript** appends the retained pairs to the current draft for editing. **End call** clears the in-memory transcript without posting it to a chat.

The selected chat route is fixed for one session. The client does not automatically try a second model, another speech service or a different transcription provider. A proxy route still follows the explicit transport policy selected for that service. A missing remote credential prevents the session from starting. A chat endpoint on localhost, 127.0.0.1 or ::1 may use a blank key when no proxy is configured. Running such an endpoint is the user's responsibility.

## Audio and text boundaries

| Choice | What can leave the device | What discard does |
| --- | --- | --- |
| Local recognition | The submitted text goes to the selected chat route. Vey requests on-device recognition. | Releases capture and drops the tentative transcript. |
| Deepgram Nova | After the user finishes, the recorded clip goes to the selected transcription endpoint. The temporary file is removed on cleanup. | Before finishing, the clip is discarded without upload. An in-flight transfer cannot be retracted. |
| Deepgram Flux | Raw microphone audio streams to the selected endpoint while recording. | Stops additional capture and transmission. Bytes already delivered remain subject to the service's retention policy. |
| System voice or text only | Vey sends no reply to a network speech service. | Stops playback or leaves the text visible. |
| ElevenLabs | The completed assistant answer goes to the selected voice and endpoint. No audio, user question, tool history or credential from the chat route is attached to that request. | Cancels the in-flight request or stops playback. Sent data cannot be retracted. |

Providers may process and retain what reaches them, and their own rates apply. The local traffic counters track transport volume and status. The voice-turn controller does not write chat history, audio or transcripts to persistent storage. The temporary file used for file-based transcription is managed by the recorder. Copying a transcript into a draft is a separate user action.

## Implementation

[LivePage](../platforms/apple/Voice/LivePage.swift) owns mode selection. [VoiceTurnsView](../platforms/apple/Voice/VoiceTurnsView.swift) shows the routes and controls. [VoiceTurns](../platforms/apple/Voice/VoiceTurns.swift) orchestrates the existing [dictation coordinator](../platforms/apple/Voice/Dictation.swift), chat transport and an interruptible [reader](../platforms/apple/Voice/TurnReader.swift). The library does not require an additional server, Python runtime or SDK package.

A generation counter invalidates old audio callbacks, text deltas and playback completions after interruption. Only a complete answer becomes future context. A truncated reply can be read on screen while the turn is visible. It is excluded from speech and future model input. A failed speech request leaves the completed answer readable. The history drops older whole pairs above six exchanges or a 32 KiB target, preserving the newest pair. Input and reply text are bounded separately. Closing the page, changing the current chat or moving into the background ends the session.

For live voice, [Gemini Live Interactions](https://aistudio.google.com/docs/live-api/live-interactions) and the [GPT-Live primary WebSocket](https://developers.openai.com/api/reference/resources/live/primary-websocket) use distinct event formats and input rates. A screen or camera image is held in memory for review. Only a matching, active Gemini connection can receive it. The macOS window picker grants access to a user-selected source for [one screenshot](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager). A reconnection invalidates pending image authorizations.

## Alternative voice frameworks

[Pipecat](https://docs.pipecat.ai/pipecat/learn/pipeline) composes input, recognition, model, speech and output processors around a stream of frames. It is useful for custom processing or provider-specific media adapters. Its [standard quickstart](https://docs.pipecat.ai/pipecat/get-started/quickstart) runs a Python service and WebRTC endpoint.

[LiveKit Agents](https://docs.livekit.io/agents/start/voice-ai/) supports agent processes and realtime rooms. Its [turn-management guide](https://docs.livekit.io/agents/logic/turns/) describes explicit push-to-talk, endpoint detection and adaptive interruption. Those features are relevant to a future user-operated media service. Integrating either framework into this release would add a separate runtime, transport lifecycle and credential boundary. The current MIT-licensed Apple implementation uses the existing app components and system speech APIs. Neither framework is bundled or required.

## Optional local companion

The [local voice example](../examples/local-voice/README.md) runs on an operator-managed computer. It exposes either the recorded-clip interface for local Whisper transcription or the voice session interface for a Pipecat pipeline. The pipeline uses native resampling, a speech detector, whisper.cpp, a local model endpoint and a local PCM speech service. Conversation history is bounded within a single call. The phone sends its microphone stream to the selected computer when the bridge is used over a LAN. A trusted certificate and an independent credential are required for that route.

The [recognition study](../examples/local-voice/measurements/README.md) compares CPU time, memory use and transcription errors on short recorded test inputs. It does not measure live echo, real-time conversation quality or service response on the user's own devices.

## Validation

Run these commands on macOS with Xcode. Each suite uses disposable fixtures.

```sh
tests/apple-voice/run.sh
tests/apple-voice/turns/run.sh
tests/apple-media/run.sh
```

The [turn tests](../tests/apple-voice/turns/Checks.swift) inspect a provider request built by the real chat transport and C++ adapter with a local connector fixture. Other cases exercise late replies, denied permission, interrupted speech, rapid release, edited transcripts, endpoint selection, context bounds and end-of-call cleanup. They do not access a microphone, camera, screen, keychain, speaker or live service. Real hardware remains necessary to measure latency, permission UI, acoustic echo and speech quality.


For the optional Mac helper, [Simplified Chinese rendering](../examples/local-voice/README.md#optional-simplified-chinese-on-macos) is enabled only by the operator. It leaves automatic recognition, other languages, the built-in speech recognizer, live calls and third-party services unchanged. Compare the [raw and rendered results](../examples/local-voice/measurements/zh-hans/README.md) before changing a deployment.
