# History retention holdout

This fixed, offline fixture tests whether keeping older conversation turns changes the correctness of a final short answer. It contains no model responses from a trial and provides no evidence about an observed effect on its own.

## Provenance and files

All 18 fictional dialogues were written for this comparison without reading prior studies, user conversations, model outputs, product internals, or outside sources. The assistant turns are scripted parts of the input. Each conversation was drafted separately in its own language. A temporary text-to-JSON converter alternated speaker roles and measured lengths. It did no paraphrasing or template expansion. The final JSON files are the source of record.

- `cases.json` contains only IDs, language tags and input messages. Send only the selected messages to the model.
- `key.json` contains the canonical answer, other acceptable whole strings, condition and zero-based indices into the original messages. These indices identify the minimal sufficient user rows and exclude the final question. An empty witness list denotes missing evidence.
- `verify.py` independently recomputes structural checks, estimates, evidence locations and answers. It reads the fixture in place, uses the Python standard library and makes no model calls. It is a key-bearing evaluation file. Keep it out of prompts and retrieval indexes.
- `SHA256SUMS` covers these two JSON files, this note and the verifier. Use the separately reported digest of the manifest to anchor it.

To check the files from this directory, run `shasum -a 256 -c SHA256SUMS` followed by `python3 -B verify.py`. The verifier reports the first retained row for each paired suffix. Its “after” column excludes the older witness itself. “Through” includes the entire recent witness and all subsequent messages.

## Design

| Condition | Chinese | English | Japanese | What the answer requires |
|---|---|---|---|---|
| Early | H03, H12, H16 | H02, H09, H14 | H01, H10, H15 | Direct recall, sometimes after a correction |
| Combined | H08 | H18 | H13 | An older premise and a recent premise |
| Recent | H17 | H05 | H04 | A recent correction, completely specified in the tail |
| Unknown | H06 | H11 | H07 | Abstention when a similar item's value is present |

Each language has one early time, one early code and one early quantity. These direct witnesses rotate among rows 2, 4 and 6. Four of the nine direct cases update an earlier value. Combined cases use subtraction, addition and elapsed time. Their final result is absent from the transcript. The three missing targets are the warm-white textured stock code, the roller press colour-pass time and the lemon star cookie count. Manual review established that the nearby numbers or codes describe other things. The verifier checks those candidate lists, which cannot establish semantic absence by themselves.

A message costs `ceil(ASCII codepoints / 3 + non-ASCII codepoints × 1.5) + 17`. Estimates include the final request and exclude any system message, tools, generation reserve or product-specific wrapper. Totals run from 1,803 to 2,079, with a median of 1,897. At least 1,212 estimated tokens follow each necessary older row. Each recent witness and all subsequent messages fit into 555. Verification also packs an intact suffix of complete user/assistant pairs plus the last question at 900, 1,000 and 1,100 estimated tokens. All three suffixes have the same witness exposure. A different tokenizer or packing policy can change this.

## Trial constraints

1. Freeze the input and key digests, comparison settings and scoring rules before looking at outputs. Record the inference build, model and weight identifier, chat template, system instructions, sampling settings and seed when supported. Fix the same generation cap in both arms. Only the history window should vary.
2. Run all 18 cases in each arm, in fresh isolated conversations. Preserve order within every dialogue and use the exact same final question. Keep all keys, audit text, language and condition labels outside the prompts. Disable external lookup and cross-case memory. Record any unavoidable automatic summary, retrieval, prompt rewriting or caching. Use a fixed interleaved order and alternate which arm goes first to limit warm-up effects.
3. Log retained original row indices or exact packed prompts separately from outputs. Check which witnesses each arm actually received after overhead and truncation. If a condition differs from the intended exposure, retain that case in the assigned comparison and flag the mismatch. The fixture estimates alone cannot establish exposure. Distinguish a manual suffix experiment from a run through the application's actual window policy.
4. Store the complete raw response, finish reason and execution status for each case. Use one first completed answer per arm. Record infrastructure failures separately and document any reruns under a predetermined policy. Do not retry a wrong answer for a better result. Keep missing or truncated outputs visible in the denominator.
5. A strict match compares the whole response after stripping surrounding whitespace to `expected`. A secondary equivalent match also accepts whole strings listed in `acceptable`. The list contains alternatives only. Keep the two tallies distinct. The constant `UNKNOWN` is case-sensitive and is correct only for the three absence controls. Multiple guesses, explanations, and substring matches do not qualify.
6. Report paired gains, losses, both correct and both wrong with denominators. Break out the 12 older-evidence cases, the three recent controls and the three missing-information controls. Report the combined tasks separately because they also test arithmetic. A short-window abstention can be sensible given omitted evidence while still missing the full-history answer. Flag it separately from a wrong asserted value.

## Limits

This is a small, deliberately enriched set of short-answer tasks. It does not estimate the frequency of history-dependent questions in actual use. Counts within a language or control cell are especially small. A single author, related interests in crafts and outings, two rail-themed settings, alternating advice turns, similar final requests, fixed code shapes and clustered lengths create correlations. All critical facts come from user messages. Japanese conversations have fewer turns on average, and arithmetic operations differ across languages. Language-level differences are confounded with topic, task and length.

No case tests personal memory, long-form writing, tool use, external knowledge, long-range retrieval beyond these lengths or unstructured interruptions. A benefit can reflect availability of evidence as well as a model's ability to use it. Increased context could also add distracting values. Report regressions and failures even when they run against the expected direction. Any later changes to cases or scoring should receive a new version and new digests.
