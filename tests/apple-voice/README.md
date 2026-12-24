# Dictation lifecycle and Flux checks

Run `tests/apple-voice/run.sh` from the project root on a Mac with Xcode. The test links the actual Swift dictation coordinator, speech capture implementations, Flux session and provider SDK. Settings, permissions, input devices and the transport are replaced with local fixtures. It never requests microphone access, opens a real connection, renders audio or calls a model.

## Cases

* Release before setup begins or while authorization is pending. A denied or delayed grant must not start a recorder in another conversation.
* Repeated start, repeated finish, cancellation before upload and late completion from a finished turn.
* A native recognizer ending before the user's finger lifts. The text stays tentative and an upward discard can still clear it.
* Holding past the capture limit. The microphone stops and the file path waits for an explicit release before upload.
* [Deepgram Flux](https://developers.deepgram.com/docs/flux/quickstart) framing of opaque, synthetic bytes into 80 ms binary chunks. Reassemble and compare the full payload, including the final short chunk.
* Turn replacements, resumed turns, stale sequence IDs, natural endings, [manual finalization](https://developers.deepgram.com/docs/flux/force-end-turn) and the no-active-turn warning. Confirm only one editable transcript reaches the composer.
* Cancellation before connection acknowledgment and during a stream. No extra application-level command is sent on cancellation. A stream cannot retract bytes already delivered to its configured service.

The tests establish lifecycle and wire behavior. Measure latency, recognition accuracy, echo control, route changes and capture quality separately on available hardware with the user's consent.
