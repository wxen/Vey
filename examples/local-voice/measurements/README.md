# Local recognition check · 24 December 2026

**Use Small Q5_1 when a computer has enough memory.** Tiny Q5_1 responded faster in this run and used less memory, with substantially higher error rates on the Mandarin and Japanese samples. Neither configuration should send an unchecked transcript as a consequential instruction.

A separate [Mandarin script check](zh-hans/README.md) measures how changing only the visible writing system affects the character score. The optional [same-machine adapter](../README.md#optional-simplified-chinese-on-macos) preserves a second original alternative when a transformation changes the text. For the complete M4A path see the [recorded clip check](recorded-clips.md).

## Independent follow-up set

Each language contributed eight previously untested clips. The two models saw the same audio. Each error rate sums edits across that language and divides by its total reference units. English uses word error rate. Mandarin and Japanese use character error rate. Compare values *within* a language. The per-clip median includes local HTTP and inference for the detected fragments. It excludes microphone time, voice activity detection, chat generation and speech synthesis.

| Language | Reference units | Tiny, new gate | Small, new gate | Tiny median | Small median |
| --- | ---: | ---: | ---: | ---: | ---: |
| English | 175 words | 25 edits · 14.3% | 11 edits · 6.3% | 184 ms | 1,055 ms |
| Mandarin | 317 characters | 123 edits · 38.8% | 65 edits · 20.5% | 217 ms | 1,300 ms |
| Japanese | 393 characters | 161 edits · 41.0% | 59 edits · 15.0% | 210 ms | 1,283 ms |

The recognition server peaked at 122.4 MiB for Tiny and 369.6 MiB for Small. Separate processes hosted the benchmark, the resampler and the speech gate. No application-wide memory total is implied. This was a CPU-only run with two recognition threads and one processor on an arm64 Mac. There was no GPU acceleration, live microphone or external transcription service.

## Why the speech gate changed

The first 36 clips included eight cases where the initial settings detected no speech, including six in English. The volume threshold was 0.60, minimum confidence 0.70, speech onset 160 ms, end delay 480 ms and pre-roll 300 ms. Moving to a less restrictive volume gate recovered all 36 exploratory inputs in four candidate configurations. The final settings were fixed before downloading the new 24 clips. They use a volume threshold of 0.35, minimum confidence of 0.60, 128 ms onset, 704 ms end delay and 560 ms pre-roll.

On the 24 follow-up clips the previous gate missed four English clips. The revised gate detected speech in all 24. Zero detected segments count as full deletions. A genuinely unavailable HTTP response would remain missing. Both profiles received the same detected segments. Segments within a clip were transcribed in sequence and concatenated for text scoring. This measures recognition, not the effects of interruption on conversation flow.

The new gate does not always improve on an intact recording. With Small, the whole-clip and gated error rates were both 6.3% in English, 22.4% and 20.5% in Mandarin, and 13.5% and 15.0% in Japanese. Word or character error can exceed 100% because insertions count as edits. Tiny produced long repetitions on individual recordings. Explicit language selection was used for this study. Automatic detection, ambient noise, short interjections, speaker overlap and unfamiliar accents need additional testing.

A separate [three-clip local check](streaming.json) delivered one English, Mandarin and Japanese example over a TLS WebSocket to the bridge. It used real voice activity detection and Small recognition, with deterministic local substitutes for chat and synthesized audio. The recorded times start at the first input packet and include speaking time. A separate silent-input regression found that the raw recognizer could produce nonempty text for zero-valued audio. The production bridge withholds silence before recognition.

## Corpus and scoring

We used the speech-only test data from [Google FLEURS](https://huggingface.co/datasets/google/fleurs), described by Conneau and colleagues in [FLEURS](https://arxiv.org/abs/2205.12446). Samples came from [FluidInference's repackaged test files](https://huggingface.co/datasets/FluidInference/fleurs-full/tree/1cca811bb8ea4d370345f108f00518167040282c), distributed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Only path IDs, hashes, derived counters and observations are stored here. The original audio and text are not included.

Within each language folder, order the WAV paths by the SHA-256 of the UTF-8 relative path. Use the first twelve for exploration, then the next eight as the follow-up set. The sets contain 368.56 and 283.28 seconds of speech respectively. The [input manifest](manifest.json) pins each WAV and the three reference tables. We resampled 16 kHz input to the client's 24 kHz format, processed 100 ms packets and appended 1.2 seconds of silence. The gate converts the stream back to 16 kHz for Whisper. The whole-clip condition submits the 16 kHz original.

Normalize text with Unicode NFKC and case folding. Replace non-alphanumeric characters with spaces. Split words for English and remove whitespace for the two character measures. No digit substitution, simplified/traditional conversion or synonym folding is applied. Small datasets and language-specific conventions can materially affect these scores.

## Verify or rerun

Run the first two commands in this folder to check the stored observations without audio, dependencies or network access.

```sh
python3 -B summary.py
python3 -B summary.py | cmp - summary.txt
```

For a fresh local run, prepare the [pinned recognizer and both models](../whisper/README.md) and a local copy of the licensed corpus matching the manifest. The script checks file hashes before use. It uses an ephemeral, verified local recognizer and never contacts a chat service. Model and timing results can vary. Use a new output file to preserve previous results.

```sh
python -IB score_samples.py --corpus "$FLEURS_ROOT" \
  --server "$WHISPER_ROOT/build/bin/whisper-server" --models "$WHISPER_ROOT" \
  --group holdout > new-results.json
```

The [exploratory observations](exploration.json) use the original gate. The [follow-up observations](holdout.json) compare whole input, the previous gate and the revised gate. A second pass with the delivered binaries and runtime telemetry disabled reproduced the segment counts, reference lengths and edit counts of all 144 follow-up items. The unit of evidence is a clip, with three related presentations under two model profiles, not 144 independent utterances.
