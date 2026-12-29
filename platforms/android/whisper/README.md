# Optional on-device dictation and retry

In a regular chat, tap the microphone, speak and tap Stop. If you prefer holding the input field, release to save or slide up and release to discard. The first permission request may require a second press. Check for the recording indicator before speaking.

Vey saves up to 60 seconds on the device before running Whisper. A successful result goes into the draft. The app never sends it automatically. **Stop transcription and keep audio** stops recognition without deleting the saved clip. When recording is interrupted, check **Recent recording** for a partial take. If saving fails, use **Retry saving** while the captured audio remains available.

Choose **Recent recording** for playback or **Transcribe on device**. Check the new text, then add it to the draft or replace the matching dictation. You can also find older clips under **Saved recordings** in More options or Settings. This list supports deletion and optional automatic expiry. The default is to keep your recordings until you delete them. Temporary chats do not use this library. Where available, **System dictation · Text only** uses Android's installed recognizer and saves no recording.

Recognition uses the app display language. English, Mandarin Chinese and Japanese are supported. Check names, numbers and wording. Tiny can mishear words or produce text during noise. Chinese output can contain traditional characters. The optional engine only reads saved audio. Recognition makes no network request and downloads no model. Manually sending a draft shares its text with the configured chat route.

## Build a separate APK

Use the [Android APK toolchain](../README.md) with NDK r29. Place the exact files below together in a private input directory outside the checkout. These are the same inputs as the [local voice example](../../../examples/local-voice/whisper/build_whisper.sh). The APK builder takes local files only. It verifies both length and SHA-256 before using them. No external build scripts are run.

| Local file and upstream origin | Bytes | SHA-256 |
| --- | ---: | --- |
| [source.tar.gz](https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/96ec4d9823e9d0211944172da35f9f29134af990) | 10,070,481 | `4d46e659151f31535b3947e322a58b0c604d3cbe93dfb284294e989a19d25ad7` |
| [ggml-tiny-q5_1.bin](https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-tiny-q5_1.bin) | 32,152,673 | `818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7` |

From the checkout root, with `WHISPER_INPUTS` set to that directory, run

```sh
python3 -B platforms/android/build.py --staging --local-whisper "$WHISPER_INPUTS"
```

The staging build has a separate package name. Follow the ordinary development signing precautions. Without `--local-whisper` the build needs neither file and contains neither the model nor the decoder library. Play bundles and symbol-reference builds use the default configuration. The optional APK contains an uncompressed model, a CPU-only `libvey_whisper.so` for each selected ABI and the [MIT notices](../../../THIRD_PARTY.md). No weights, library binaries or extracted sources belong in the checkout.

## Runtime limits

The app checks the [uncompressed asset](https://developer.android.com/reference/android/content/res/AssetManager#openFd(java.lang.String)) on a worker when the recording list first needs availability. It maps the signed APK asset at its recorded offset and verifies the SHA-256 of those exact bytes before native use. Unsupported locales, missing inputs, low-RAM devices and low available memory hide transcription. A 256 MiB margin above the [system low-memory threshold](https://developer.android.com/reference/android/app/ActivityManager.MemoryInfo#threshold) is a conservative eligibility check. It cannot guarantee allocation success.

One worker accepts one recording at a time, with no queue of decrypted clips. Only 16 kHz mono signed 16-bit PCM from the existing recording library is accepted. Clips under 0.2 seconds or longer than 60 seconds fail before recognition. A signal check looks for sustained, changing energy in 20 ms frames. It filters silence and some tones, clicks and noise. It can miss very quiet or brief speech and cannot guarantee that speech is present. Each attempt uses a new model context, two CPU compute threads and a 90-second cooperative deadline. Cancellation, closing the page, leaving the foreground or expiry discards a late result. A native operation can take time to reach its next cancellation point. Recording maintenance runs independently of decoding. The WebView receives the final text for review and no raw audio.

The host tests and cross-builds cannot certify mobile accuracy, thermal load, low-memory behavior or cancellation latency. Check these on supported devices before distribution. A native process failure can still terminate the app. A saved clip already published to the encrypted library can be retried after restart if it has not expired.
