# Compact Chinese fallback instructions

The [first localization study](../README.md) left two supported Chinese cases without their notes. For P03-zh and P11-zh, SQLite found the correct record, but an uppercase fallback word was still treated as a possible entity. On the unchanged first candidate, either lowercasing only that word or removing only its preceding space restored both records. The [diagnostic comparisons](results/controls.json) use the original cases and four single-purpose variants each. These are known examples.

The additional change handles a bare terminal return literal after a compact Chinese consequence and an answer-only directive, for example `不知道就只答 UNKNOWN`. It requires an explicit consequence particle such as `就`, `则` or `时` immediately before the directive, a later clause, and the literal at its end. It masks the literal only on the lexical retrieval copy. A genuine subject earlier in the clause remains available. The first clause, user text, ranking thresholds, prompt construction, scopes, expiry, completion and tool behavior stay unchanged.

## Independent check

The [new protocol](protocol.md) and [30 cases](fresh.json) were frozen before testing the additional change. Each of ten situations has English, Chinese and Japanese variants. Each language has eight supported cases, one access check and one no-match case. This is a small synthetic diagnostic of what reaches the prepared prompt. No inference was requested.

| First capture | Original SDK | Japanese candidate | Combined candidate |
|---|---:|---:|---:|
| Required values in the SQLite shortlist | 24/24 | 24/24 | 24/24 |
| Required values in prepared input | 19/24 | 21/24 | 24/24 |
| English support | 8/8 | 8/8 | 8/8 |
| Chinese support | 5/8 | 5/8 | 8/8 |
| Japanese support | 6/8 | 8/8 | 8/8 |
| Exact visible sets | 24/30 | 26/30 | 29/30 |
| Extra notes | 2 | 2 | 2 |
| Access violations | 0 | 0 | 0 |
| Warm median | 0.198 ms | 0.209 ms | 0.229 ms |
| Warm p95 | 0.236 ms | 0.293 ms | 0.331 ms |

The combined candidate restored Q01-zh, Q02-zh and Q04-zh without losing a previously recovered value or adding an extra note. All three arms still selected the same two unrelated, eligible snippets on Q09-ja. The blocked records themselves remained absent. The timing observations come from one Apple Silicon Mac and should not be generalized to mobile hardware. See the [first measurements](results/first-capture.json) and [per-record stages](results/indices.json).

On the [earlier 36 cases](results/earlier-indices.json), the combined candidate recovered all 30 required records and returned 32 exact sets. Four extra records remained. On the already seen H series, the Japanese and combined candidates included the same records, including the event location on H06 and both the old and new designations on H17. Neither replay predicts what a model would finally answer.

The three SDK test runs passed 1,037, 1,088 and 1,118 checks respectively. All non-timing outputs were identical across the prior 402 app checks. These include evidence identity, estimated context size, omissions, clamping and search-limit flags.

## Reproduction and audit

A first driver invocation completed and saved the 30 fresh and 36 earlier cases for all three builds, then stopped before the optional diagnostic stage. It had passed the diagnostic list without the required top-level `cases` object. Correcting that wrapper required one line in the Python driver. The compiled source, fixtures and scoring stayed frozen. A clean replay produced identical source manifests and identical non-timing fields for all 198 saved observations, then completed the remaining controls and regressions. [The source lock](results/sources.json) records both driver hashes. [The complete replay](results/summary.json) retains the second set of timings separately.

From a Vey checkout, validate the stored results with Python 3.10 or newer.

```sh
python3 -B tests/apple-recall/localized/followup/verify_followup.py
```

For a fresh offline replay, supply three isolated local Vey trees with the same Swift host and the corresponding SDK sources. The original tree must include the base `tests/apple-recall` helpers. The script uses the parent directory's frozen localization probe. Use a new output directory.

```sh
python3 -B tests/apple-recall/localized/followup/check.py \
  "$ORIGINAL" "$JAPANESE" "$COMBINED" "$NEW_OUTPUT" \
  --seen "$H_SERIES/cases.json" \
  --original-tests "$ORIGINAL_SDK/tests/test.cpp" \
  --japanese-tests "$JAPANESE_SDK/tests/test.cpp" \
  --combined-tests "$COMBINED_SDK/tests/test.cpp"
```

The H-series file and SDK test arguments are optional. The independent case bank, earlier 36 cases and older 402 app probes always run. No original model output, credential, browser, network or real notebook is needed. The bounded recognition rule does not cover every Chinese conditional, quoted response, mixed-script name or return marker. Additional data from a different task family would be needed to measure broader utility.
