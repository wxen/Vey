# Mandarin dictation and Simplified Chinese rendering

A second measurement on 24 December 2026 examined how much of the [original Mandarin character error rate](../README.md) changes when the output uses the same writing system as the reference. This is a post hoc check on the same recordings. Each recognizer decoded each presentation once. We retained its **raw** score and measured the same prediction after local rendering for an explicitly selected `zh-Hans` destination.

## Follow-up set with the current speech gate

Eight test recordings contain a total of 317 normalized reference characters. The paired columns count recordings with a lower, unchanged or higher edit distance after conversion.

| Model | Raw edits and CER | Rendered edits and CER | Net reduction | Lower / same / higher |
| --- | ---: | ---: | ---: | ---: |
| Tiny Q5_1 | 123 · 38.80% | 77 · 24.29% | 46 edits · 14.51 points | 6 / 2 / 0 |
| Small Q5_1 | 65 · 20.50% | 33 · 10.41% | 32 edits · 10.09 points | 4 / 4 / 0 |

Rendering removed 37.4% of the original Tiny edit count and 49.2% of the Small count on this slice. Small still had 33 errors after rendering. A lower score against a Simplified Chinese reference does not establish better acoustic recognition. The effect depends on the intended script, and a correct Traditional Chinese output can incur an edit against a Simplified reference.

For a narrower diagnostic, [align.py](align.py) examines every minimum-cost alignment of the original prediction to its reference. It counts aligned substitutions where the original character differed and its rendered replacement matches the reference character at that position. Depending on alignment, Tiny repaired 43–46 such substitutions and Small repaired 31–32. No matching aligned character became a mismatch in these two slices. The ranges allow ties in the optimal alignments. After rendering, the best alignment can change again. That is why a net reduction and a count of aligned repairs need not be identical. We omit this position-based diagnostic for predictions whose normalized length changed.

The paired follow-up medians were 0.0534 ms for Tiny and 0.0540 ms for Small. They time the Foundation transform only, after startup, in one arm64 macOS run. They exclude audio capture, speech detection, decoding, IPC and rendering the UI.

## Scope and interpretation

[summary.tsv](summary.tsv) retains all ten combinations of model, group and presentation from the [parent evaluation](../README.md). The 12 exploratory clips have whole and original-gate measurements. The eight follow-up clips have whole, previous-gate and current-gate measurements. Across 96 related pairs, 68 improved, 28 tied and none worsened. An independent repeat of the full local command reproduced all 96 raw and rendered edit counts and alignment bounds. There are only **20 distinct recordings**. The table preserves the old convention that the exploration group calls its original gate `gate`. Zero detected fragments count as a deletion of the reference.

Use the result to evaluate an **opt-in** rendering preference. Keep the original prediction available. Do not assume that a generic Chinese locale, automatic detection, Japanese text or a Traditional Chinese destination implies a request for Simplified Chinese. Names, citations, mixed writing systems, punctuation, application vocabulary and regional usage deserve their own review. A conversion can be lossy. The observed absence of regressions does not establish that conversion is always safe or reversible.

## Method

The data are the speech-only test samples from [Google FLEURS](https://huggingface.co/datasets/google/fleurs) by Conneau and colleagues, supplied separately through [FluidInference's pinned test repackaging](https://huggingface.co/datasets/FluidInference/fleurs-full/tree/1cca811bb8ea4d370345f108f00518167040282c) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The [existing manifest](../manifest.json) pins audio and reference file hashes. This directory includes derived numerical results and truncated digests of test sample IDs only. It contains no recordings, transcripts, model files or executable binaries.

* The [existing measurement code](../score_samples.py) verifies the inputs, orders the clips, reproduces the speech gates and supplies the reference units and edit distance. Only Mandarin clips are submitted for recognition. Both multilingual Q5_1 profiles use the same Chinese language hint, CPU settings and [loopback server procedure](../../whisper/README.md).
* For each clip we join the predictions from its fragments with one space. We transform that prediction once. We never convert the reference. Both scores use Unicode NFKC, case folding and removal of non-alphanumeric separators for the Mandarin character measure. CER divides total edits by total reference characters within a group.
* [Convert.swift](Convert.swift) creates `StringTransform(rawValue: "Traditional-Simplified")` and applies it in the forward direction with [NSString](https://developer.apple.com/documentation/foundation/nsstring/applyingtransform%28_%3Areverse%3A%29). If the call returns nil, the fallback uses the [mutable API for ICU identifiers](https://developer.apple.com/documentation/foundation/nsmutablestring/applytransform%28_%3Areverse%3Arange%3Aupdatedrange%3A%29) across the entire UTF-16 range. The [Unicode ICU registry](https://github.com/unicode-org/icu/blob/main/icu4c/source/data/translit/root.txt) maps this identifier to Hant–Hans. The operating system supplies its own ICU data, so recheck the result on other releases.

## Verify without speech or models

From this directory, the first two commands require only Python 3.11 or later. On macOS with Xcode the third also compiles the native transform and runs synthetic text controls in a temporary directory. The sample locale guard is a test policy. These commands do not start a recognition service.

```sh
python3 -IB test_controls.py
python3 -IB summarize.py | cmp - summary.tsv
bash run.sh --test
```

The tests compare [paired.json](paired.json) with the published table, preserve adverse examples, reject inconsistent baselines and independently enumerate short alignments. Synthetic Swift inputs check explicit script selection, disabled conversion, preservation of unrelated text and the mutable fallback.

## Reproduce from authorized local fixtures

Use a macOS Python environment containing the [local bridge dependencies](../../requirements.txt), Xcode, the separately prepared [whisper.cpp build and model pins](../../whisper/README.md), and directories matching the parent corpus manifest. Pass the same corpus directory twice if it holds both groups. Set the variables below to trusted local paths. Supply a previously verified binary digest if your own build differs from the measured executable. The command refuses to overwrite its output.

```sh
PYTHON="$VENV/bin/python" bash run.sh --measure \
  --server "$SERVER" --server-sha256 "$VERIFIED_SERVER_SHA256" \
  --models "$MODELS" --holdout "$HOLDOUT" --exploration "$EXPLORATION" \
  --output new-pairs.json
python3 -IB summarize.py new-pairs.json
```

The measured executable digest is pinned in [measure.py](measure.py). The launcher disables ONNX Runtime telemetry before loading the speech gate. The test server uses a random route and an ephemeral IPv4 loopback port and is checked before receiving input. The script sends no audio to an external service. The conversion subprocess communicates through anonymous pipes with network access denied. Compare edit counts and coverage first. Timing and peak resident memory are machine-dependent.
