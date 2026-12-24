# Checking live voice and video availability

A model listing establishes discovery. An HTTP 101 response establishes a WebSocket transport. A voice connection is ready only when the service acknowledges the selected session, and a successful media request requires its own entitlement and usage budget.

| Service | Readiness signal | What to check |
| --- | --- | --- |
| Gemini Live | `interaction.created` or `interaction.connected` on Live Interactions | Confirm the selected model, billing status and quota. Duplex 1 requires [Live Interactions](https://aistudio.google.com/docs/live-api/live-interactions). |
| GPT-Live | `session.started` | Check the model and [primary WebSocket protocol](https://developers.openai.com/api/reference/resources/live/primary-websocket). Opening an active call can incur [voice charges](https://developers.openai.com/api/docs/guides/voice-latency-cost). |
| Deepgram Flux | `Connected` with the expected model family | Use [the v2 endpoint](https://developers.deepgram.com/reference/speech-to-text/listen-flux) for streaming. Nova file transcription has a separate request format. |
| ElevenLabs speech | A completed synthesis request that returns playable audio | A voice or [model listing](https://elevenlabs.io/docs/api-reference/models/list) does not establish synthesis quota. |

For video, use the [current Gemini video guide](https://aistudio.google.com/docs/video). The retired Gemini API preview identifiers differ from the [Google Cloud Veo models](https://docs.cloud.google.com/gemini/platform/models/video/generate-videos-from-text), which use project and region scoped resources. Only configure a compatible gateway for a media operation that it explicitly supports.

When a service rejects a live session before microphone capture begins, review the destination, billing and permissions. A prepaid account can affect multiple models simultaneously. Do not retry a charged video job solely because a later status check failed. Never send an existing call transcript or audio buffer to another account automatically.


## A bounded readiness check

On 24 December 2026 UTC, Vey's native Apple transport opened one GPT-Live 1.2 primary WebSocket through an explicitly configured proxy. The SDK sent the session configuration without user instructions, tools, microphone data or pictures. The provider returned `session.started`, which the deployed codec decoded as ready. The test immediately requested closure. The complete local probe took about 3.8 seconds. It made no direct retry.

This check can incur a provider initialization or duration charge. It demonstrates setup acceptance on that account and route at the recorded time. It does not measure audio quality, acoustic echo, barge-in, transcription, service uptime or future entitlement. A standalone test is deliberately absent from normal CI.
