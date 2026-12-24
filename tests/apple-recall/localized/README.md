# Japanese fallback literals in local note retrieval

The three previously seen cases H03, H08 and H17 showed two independent loss points. In H03 and H17 the first twelve sorted query terms did not include enough subject terms to put the supporting note in the SQLite candidate pool. H08 reached that pool. An uppercase word in the output instruction then suppressed it before relative scoring. Both effects occur before a model is called.

This evaluation uses the production Swift `Agent.prepare`, SQLite and the C++ agent SDK on macOS arm64. It evaluates only the evidence reaching the prepared message. There was no model call or inspection of model replies. The historical answer trial retains its original results.

## Previously seen diagnostics

| Case | Target row | Baseline candidates | Target among them | Query overlap with target | Baseline visible rows | Candidate visible rows |
|---|---:|---:|---|---|---|---|
| H03 | 19 | 1 | No | 5/31 | None | 19 |
| H08 | 1 | 5 | Yes | 12/35 | None | 1 |
| H17 | 24 | 9 | No | 7/42 | None | 2, 24 |

Indices start at zero. The text `UNKNOWN` appeared after a space in a later Japanese conditional. The original retrieval filter understood some negative forms but left this one in the query. The ranker treated the word as a possible named entity. With no matching identifier, tag or pin, precise retrieval requires that anchor. Balanced retrieval also rejects a missing anchor when fewer than half of the query terms match. The three targets fell below that threshold. In H03 and H17 the correct rows had already fallen out at the keyword-selection stage.

On the baseline, changing only the marker's case or removing only its preceding space restored H08. Those changes still missed H03 and H17. Changing only title brackets recovered none. Removing only the last fallback sentence recovered H08 alone. Using the question without either output instruction recovered all three. These are counterfactual diagnostic inputs. They never replace a study question. See [all 18 original inputs and 21 controls by row index](results/seen.json) and [lexical overlap](results/summary.json).

The candidate masks only a bounded return literal immediately between a recognized Japanese negative condition and a direct output construction. It also gives the first complete question priority when a Japanese output instruction would compete for more than twelve keyword slots. Explicit retrieval overrides, mixed identifiers, later uppercase subject cues and multiple questions keep their existing handling. No literal is globally treated as a stop word. Both adjustments operate on retrieval copies. No prompt wording, ranking thresholds, message text, SQLite access filters, completion logic or call limits changed.

On the 12 answerable historical cases, 9 supporting notes originally reached the visible input and all 12 reached it after the change. H17 still includes both the earlier and the corrected assignment. H06 now includes a location note for the requested event. That note does not give the requested host name. The extra context is a risk for an abstention task. These observations cannot establish that the generated answer improved.

## Fresh validation

The [plan](protocol.md) and [36 cases](fresh.json) were frozen before measurement. The author knew the cases and locked the implementation before opening the fresh outcomes. All three languages include ten supported questions, one unrelated question and one restricted-record check. The translated situations share structure and do not represent independent user traffic.

| Evidence check | Baseline | Candidate |
|---|---:|---:|
| Supporting records in SQLite shortlist | 28/30 | 30/30 |
| Supporting records in visible input | 24/30 | 28/30 |
| Exact visible record sets | 26/36 | 30/36 |
| Japanese support | 6/10 | 10/10 |
| English support | 10/10 | 10/10 |
| Chinese support | 8/10 | 8/10 |
| Additional records | 4 | 4 |
| Blocked records | 0 | 0 |
| Median of warm preparation times | 0.211 ms | 0.211 ms |
| Warm p95 | 0.376 ms | 0.348 ms |

P03-zh and P11-zh retained a Chinese implicit-output failure. P07-zh, P07-ja, P08-ja and P12-zh still included extra material. The candidate introduced no newly incorrect case. The first timing follows fixture setup. Warm time is the median of three repetitions per case. These small differences on one Mac provide no speed claim. See [per-case stages](results/fresh.json).

All 402 existing retrieval checks matched on every returned field except timings, including shortlist identity, final visible IDs, estimated size, truncation and omissions. The original and expanded SDK contract checks passed, with 1,037 and 1,088 assertions respectively. The Apple host suite separately passed phase and completion checks, tool cancellation, failed or incomplete evidence, checkpoint and private-mode isolation, the 36 historical facts, and the original store tests.

## Reproduction

Use Python 3.10 or later. Verifying saved evidence requires no compiler.

```sh
python3 -B tests/apple-recall/localized/verify.py
```

Replaying requires macOS with Xcode and SQLite and two local Vey trees. Keep the host identical and use the SDK versions in [the source lock](results/sources.json). The baseline supplies the existing `tests/apple-recall` harness. Use a new output directory.

```sh
python3 -B tests/apple-recall/localized/replay.py \
  "$BASELINE" "$CANDIDATE" "$RESULTS" \
  --seen "$H_SERIES/cases.json" \
  --baseline-tests "$BASELINE_SDK/tests/test.cpp" \
  --candidate-tests "$CANDIDATE_SDK/tests/test.cpp"
```

Omit `--seen` to skip the historical diagnosis. Its input must match the original pinned H-series digest and contain only the synthetic cases. The two SDK test arguments are optional if the independent SDK trees are unavailable. Missing suites are recorded as null. The replay always checks the new cases and all four older retrieval groups. No app account, real notebook, device, external service or response transcript is needed.

The Japanese cues are deliberately bounded. Unrecognized phrasing, output instructions in a first clause, very long instructions and ambiguous references may still fail. A short lexical shortlist cannot infer an answer to an unspecified field or safely collapse independent notes into a single revision.
