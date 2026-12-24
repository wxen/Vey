# Vey research schedules on six multilingual tasks

**Parallel workers finished before serial workers on all six tasks. Single chat matched the parallel score and was faster on four tasks.** The study supports parallel dispatch when a user selects research. It leaves research opt-in.

The study used DeepSeek Flash on 24 December 2026 UTC. Each fictional task had five or six notes and six binary grading criteria. There were two tasks per language in English, Japanese and Chinese. The [frozen Apple harness](harness/README.md) exercises Vey commit `ddd79b9bb2ec4721a819e7f8dafef0a902b90009`. The study tested one model and one sample per task and arm. It cannot establish a general quality or speed advantage.

## Main comparison

A ran three independent research roles concurrently, B ran the same three roles serially, and both synthesized the reports. C used one chat turn with the same question and byte-identical labeled excerpts in an attachment. All final calls used high effort and a 16,384-token limit. After two stopped pilots, the main study disabled thinking for workers only, retained their 2,048-token limit and changed no prompt text. This was a test setting at the delivery boundary.

| Arm | Points / 36 | Full scores | Original flags | Median time | Calls | Input | Output | Final input |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| A parallel | 35 | 5/6 | 4/6 | 24.766 s | 24 | 32,242 | 45,598 | 23,569 |
| B serial | 34 | 5/6 | 5/6 | 43.6505 s | 24 | 32,973 | 49,104 | 24,300 |
| C single | 35 | 5/6 | 0/6 | 22.0845 s | 6 | 3,059 | 36,494 | 3,059 |

The parallel median was 43.26% below the serial median. The median paired saving was 17.449 s. That clears the frozen speed rule of five wins and at least a 15% reduction in median time. Against C, each research arm won one task on points, tied four and lost one. Neither cleared the automatic-use rule requiring higher totals from both judges, more wins than losses, no new flags and no median slowdown.

| Case | Points A / B / C | Seconds A / B / C | A − B | A − C |
| --- | --- | --- | ---: | ---: |
| P01 en | 6 / 6 / 6 | 21.873 / 22.682 / 17.140 | −0.809 | +4.733 |
| P02 ja | 6 / 6 / 6 | 43.941 / 45.541 / 39.766 | −1.600 | +4.175 |
| P03 zh | 5 / 6 / 6 | 22.952 / 41.760 / 24.318 | −18.808 | −1.366 |
| P04 en | 6 / 6 / 5 | 26.580 / 46.150 / 18.213 | −19.570 | +8.367 |
| P05 ja | 6 / 6 / 6 | 22.159 / 40.085 / 19.851 | −17.926 | +2.308 |
| P06 zh | 6 / 4 / 6 | 35.943 / 52.915 / 71.144 | −16.972 | −35.201 |

- **P01–P03** reused the first C answers from the expanded pilot after matching request hashes. A/B/C scored 17/18/18 out of 18, with median times of 22.952/41.760/24.318 s. C was measured earlier.
- **P04–P06** used three new turns per task. A/B/C scored 18/16/17, with medians of 26.580/46.150/19.851 s. P06-C alone explains why A's six elapsed times sum to less than C's despite its higher median.

## What was measured

The unmodified store matched 22 of 31 notes. Direct passage extraction accepted all 31 when given every row. For controlled answering, local document tags held the query's native keywords. This restored all 31 without changing the questions, titles or bodies. It could reorder labels. The comparison tests supplied evidence, leaving ordinary retrieval quality open.

Every synthesis received more input tokens than the corresponding single turn. Final input totaled 7.70 times C for A and 7.94 times C for B. The host shortened reports on P02-A/B, P03-B, P04-A and P06-A/B. Only turn-level shortening was logged. Original excerpts passed the byte checks. Visible answers totaled 13,005/12,743/8,695 Unicode code points in A/B/C order. Provider output tokens measure usage and do not measure visible length. Cached input is included in input. No price is inferred.

Two masked AI judges agreed on 107/108 criterion marks and 18/18 flags. X scored A/B/C at 35/34/34 and Y at 35/34/35. A third masked judge awarded P04-C's disputed S2 point because the selected names and inclusive cutoff entailed the 18:00 switch. The remaining misses concerned the family comparison on P03-A, Sunday marks on P04-C and conflicting one-machine advice on P06-B. X saw A first on five tasks. Style and references could also reveal the workflow.

**Flag limitation.** Both judges flagged the same nine answers. Eight flags concerned statements about other analyses. The synthesis model received three generated reports that were absent from the judges' packets. The packets alone cannot establish whether those statements accurately described the reports. The ninth flag, P05-B, concerned how broadly the photo log applied. All original flags remain in the table, with no extra point deductions. The [post-unmasking classifications](ratings.tsv) provide context and do not establish a fabrication rate.

## Pilot stops and accounting

| Trial | New turns | New calls | Input | Output | Outcome |
| --- | ---: | ---: | ---: | ---: | --- |
| Original high, 2,048 | 1 | 3 | 1,461 | 6,144 | P01-A stopped before synthesis |
| Expanded high, 8,192 | 8 | 19 | 19,041 | 92,693 | Six complete turns, two failed groups |
| Rapid workers, 2,048 | 15 | 51 | 66,743 | 114,818 | All new turns complete |
| Unique traffic | 24 | 73 | 87,245 | 213,655 | Three C turns counted once |

All three original workers reached 2,048 output tokens without an accepted response. Their finish reasons were unavailable. The series stopped with 17 turns unattempted. In the expanded pilot, role 2 ended with `length` at 8,192 tokens on P02-B and P03-A. Serial execution stopped on its first worker. Parallel execution had two other completed workers. The second failure stopped the pilot with ten turns unattempted. P02-A reported shortening. The harness required all three reports, while the app can use a nonempty subset. A failed attempt earns zero under the design. Unattempted cases have no score. Pilot worker episodes were excluded from primary grading.

The expanded and rapid runs used 19/54 and 51/51 new requests, respectively, within their 230,000 and 225,000 combined-token ceilings. Three reused calls bring the matched set to 54 observations and 199,470 tokens. A preliminary offline simulation counted baseline placeholders against the 51-call limit and stopped at P06-A. The corrected dry run handled 54 placeholders. Dry timing and overlap were excluded.

Elapsed time includes host startup, document placement, dispatch and synthesis. The recorded P05-A start precedes the calculated P04-A end by 2 ms. Their recorded request intervals are 54 ms apart. Every parallel group reached three overlapping requests. Serial and single turns peaked at one. Independent outputs, different synthesis prompts, caching, service variability and pilot exposure limit causal interpretation. The A/B worker request hashes match within each case. Only dispatch varies by design between A and B.

## Verify offline

Run `python3 verify.py` in this directory with Python 3.10 or later. It requires no credentials, compiler or network. It checks the frozen fixtures, source coverage, receipt hashes, schedule, stops, caps, overlap, reuse, grades, thresholds and derived tables. It cannot independently authenticate provider usage or regrade withheld responses.

- [Per-call measurements](calls.tsv) use millisecond offsets from each [turn](turns.tsv). Reused C rows point to the earlier expanded calls. [Paired deltas](paired.tsv) subtract right from left. [Cohort totals](summary.tsv) include full scores, three grading axes, worker span and visible lengths.
- [Judgments](ratings.tsv) preserve X and Y marks in F1, F2, S1, S2, I1, I2 order. [Provenance](provenance.json) records the tie ruling and original locks. Response text, live transport code and credentials are excluded.
- [Original protocol](protocol/original.md) follows each [expanded](protocol/expanded.md) or [rapid](protocol/rapid.md) addendum when reconstructing its frozen digest. The adjacent JSON indexes contain request hashes. The [task design](design/README.md) and [offline harness](harness/README.md) retain their original manifests.
