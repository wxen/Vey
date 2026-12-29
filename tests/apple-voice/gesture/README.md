# Apple dictation gesture and feedback checks

Run `bash tests/apple-voice/gesture/run.sh` on a Mac with Xcode. It executes the production hold logic and status view calculations with an in-memory microphone state, then checks the same sources against the iOS SDK. The fixture never opens the app, a microphone or a connection.

The checks cover short taps, selection drags, invalidated contacts, releases during preparation, the 55-point discard threshold, reversals, coalesced final drag events, and a keyboard moving under a stationary finger. They also cover the difference between missing frames and quiet samples, clip timing, meter segments, actual interim text, file transcription, incomplete audio, and the transition from the 55-second pause to transcription.

## Device checks

On a test device with recording permission, verify these interactions separately.

- Type a draft in a new chat. Tap blank space, then tap the field again. Verify that the text remains intact. Turn off blank-tap dismissal and repeat. Check the suggestion chips and model controls with both settings.
- Try holding the empty field and a populated field with the keyboard both closed and open. With the default setting the keyboard should remain where it was. With lowering enabled it should close without ending the hold. A short tap should enter editing, and dragging text should stay native.
- With the keyboard moving, keep the finger still. Check that the status remains above the finger. Slide up, slide back, then release. Repeat with a final upward release and verify the draft stays unchanged.
- Verify a single start pulse on the first captured frames, a distinct pulse on entering discard and one stop pulse when capture ends. Releasing before permission completes should produce no start pulse.
- Check small landscape windows, larger text, dark appearance and Reduce Motion. With VoiceOver, use the microphone, Finish and Discard buttons without holding the field.
