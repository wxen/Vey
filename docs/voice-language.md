# Dictation language on Apple devices

For short phrases, choose the language you plan to speak in **Settings → Voice and input**. With the Deepgram preset (`nova-3`), **App language** uses the current Vey interface language. An English interface selects English, a Chinese interface selects Mandarin, and a Japanese interface selects Japanese. Choose Cantonese explicitly for Cantonese speech. A manual choice takes precedence even if you change the interface language.

## Recorded clips

Vey sends the finished recording to the configured service using [Deepgram’s file transcription API](https://developers.deepgram.com/reference/speech-to-text/listen-pre-recorded). For `nova-3`, `nova-3-general`, `nova-2` and `nova-2-general`, the request uses one of these [supported language codes](https://developers.deepgram.com/docs/models-languages-overview).

| Spoken language | Apple selection | Deepgram `language` |
| --- | --- | --- |
| Mandarin, Simplified Chinese | `zh-CN` | `zh-CN` |
| Cantonese, Traditional Chinese | `zh-HK` | `zh-HK` |
| English | `en-US` | `en-US` |
| Japanese | `ja-JP` | `ja` |

[Selecting one language](https://developers.deepgram.com/docs/language) limits recognition to that language. If a clip returns no words, check the spoken language and the microphone input before recording again. Vey does not resubmit the clip to guess a different language or try another provider.

## Retrying with a local service

The recording detail view separates system recognition from a configured file service. **Retry with system speech recognition** uses the installed recognizer and the selected language. **Retry with the local service** sends a copy to the displayed loopback address. Check the local service's own language setting and any further processing it performs. A remote adapter shows its destination and potential cost before retry.

The bundled Mac launcher uses the model name `whisper-local` and the root `http://127.0.0.1:PORT`. When this direct service returns HTTP 422 after decoding a recording without recognized words, the composer and replay screen explain that no speech was recognized. The original clip remains available. Other HTTP failures and other adapters keep their normal error handling. No request is repeated automatically.

## Other configurations

- Specialized models, unknown adapters and the [local Whisper companion](../examples/local-voice/README.md) retain their original request format. The companion’s operator controls recognition with the server’s language setting.
- [Flux](https://developers.deepgram.com/reference/speech-to-text/listen-flux) streams audio while you speak. Only multilingual models accept `language_hint`. English and Japanese are available in multilingual v1.0 and v1.5. Mandarin and Cantonese require `flux-general-multi-v1.5` on a compatible endpoint. Check the [language table](https://developers.deepgram.com/docs/flux/language-prompting) and [model versions](https://developers.deepgram.com/docs/flux/model-versions) before relying on the unversioned alias.

## Implementation and verification

Dictation resolves **App language** before calling [MediaEngine](../platforms/apple/Media/MediaEngine.swift). A lower-level caller that omits the locale or passes unresolved `auto` preserves the SDK’s `detect_language=true` behavior. The SDK omits that flag when Vey supplies a language because [detection would override the selection](https://developers.deepgram.com/docs/language-detection).

A successful file response with an explicitly blank transcript and an empty or absent word list yields `speech_empty`. A missing transcript, malformed payload, rejected request, permission error or timeout follows its own error path.

Run [the offline media checks](../tests/apple-media/run.sh) on macOS with Xcode. They inspect requests built by the vendored SDK and exercise response handling with synthetic data. Measuring recognition accuracy requires a separate listening test.
