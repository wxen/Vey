# Testing which local facts reach a chat

On the last fresh set, the 1.1.0 source snapshot delivered 73 of 114 requested values. The final candidate delivered **114 of 114**. It also delivered eight unwanted values. Six came from earlier notes that separate, newer notes explicitly corrected. Two were Chinese and Japanese names from a different subject. No denied value reached the measured output.

This is a retrieval result. It cannot establish answer quality or equivalence to any commercial client. The tests ran on macOS arm64 on 2026-12-24 with the actual Swift host, SQLite store, C++ agents SDK and local document tool. No model was contacted. The [source manifest](../tests/apple-recall/results/sources.json) identifies the frozen host and the specific ranking changes.

## What changed

The previous shortlist gave a substring match the same opportunity as a complete identifier. Dozens of newer records beginning with a target's label could fill the 96-note, 16-document or 32-message candidate pool before the agent saw the correct record. An old message could also match too late in its text to survive a prefix cut.

- The SDK now prioritizes whole mixed identifiers in the existing twelve search terms. The store and ranker share boundary checks. A key starts with an ASCII letter, includes a digit and spans 4 to 80 characters. Internal hyphens and underscores join components. Case folds in ASCII. Adjacent Chinese and Japanese text is accepted. Active note pins retain priority. Direct broad-mode SDK retrieval retains its wider lexical policy.
- On the Apple path, the store checks for an exact requested key in the text or permitted labels before spending a shortlist slot. It applies the existing enablement, chat scope and expiration checks first. The agent's precise and balanced rankers apply the same key requirement to unpinned records. One key can be present in more than one relevant record.
- Older user messages share a 4 MiB text-scoring allowance across at most 8,192 records. The first long record triggers a bounded count using the timeline index. A deeper scan is allowed only if the remaining share can cover the former 1,400-character prefix even at four bytes per Unicode scalar. Each inspected row is bounded at 16 KiB, with a lookahead for cut identifiers. The returned excerpt starts close to a hit so a smaller downstream budget can include it. Text-scoring limits do not bound total database page reads.
- For multiple keys, or an explicit conjunction in the sentence naming the key, precise and balanced ranking can retain a lower-scoring entry that adds a missing query term. The original ordering, pin priority and context caps remain. This is a lexical approximation. A term can refer to background rather than a requested attribute.

These changes require no new C ABI or Swift model field. They do not alter worker instructions, research merging or the private-chat policy.

## Three prospective tests

The [plan](../tests/apple-recall/protocol.md) used 24 development cases for diagnosis. Each later set used distinct synthetic material and a fixed digest before its measured run. The same author designed the fixtures and the candidate. The results were held out, with related concepts deliberately repeated in new domains. Each case ran at low effort with a 4,096 input estimate and at automatic effort with 24,576. These two settings and the translated variants are correlated. The three rows below must be read separately.

| First use of a fresh set | Requested values recovered | Precision among visible values | Exact result sets | Previously exact results lost |
|---|---:|---:|---:|---:|
| [78 cases, first candidate](../tests/apple-recall/results/challenge.json) | 102/144 → 139/144 | 102/241 → 139/154 | 72/156 → 136/156 | 1 |
| [51 cases, second candidate](../tests/apple-recall/results/replication.json) | 81/120 → 117/120 | 81/172 → 117/126 | 39/102 → 90/102 | 1 |
| [48 cases, final candidate](../tests/apple-recall/results/symmetry.json) | 73/114 → 114/114 | 73/144 → 114/122 | 30/96 → 88/96 | 0 |

The first candidate lost one Chinese two-field answer at 4,096. Both fields were present in the initial shortlist, but the lower-scoring field was removed at the precise cutoff. The [first follow-up](../tests/apple-recall/followup.md) protected complementary fields in precise ranking. It restored that result and exposed a different loss at 24,576 in balanced ranking. Both candidates failed their predeclared exact-result guard even though their aggregate scores improved.

The [final plan](../tests/apple-recall/symmetry-plan.md) used the same coverage rule in both modes and restricted conjunction detection to the sentence containing the key. The final candidate passed the checks on its fresh set, including no loss of a previously exact case against either release or the preceding candidate. It also restored both previously lost results. The older sets are [known regression cases](../tests/apple-recall/results/regressions.json) for this last comparison. It returned the exact set in 42/48 development checks, 138/156 first-challenge checks and 93/102 first-replication checks.

## Final fresh set

Each scored record has a unique alphabetic value. A value counts only if present in the visible prepared messages or explicit local document result. A complete set includes all required values and no extra ones. Empty expectations count as exact only when no scored value appears. A record selected by the store but clipped before its answer value earns no recall credit.

| Slice | Checks | Baseline recall | Final recall | Baseline precision | Final precision | Exact before → after |
|---|---:|---:|---:|---:|---:|---:|
| English | 32 | 25/38 | 38/38 | 25/49 | 38/40 | 10 → 30 |
| Chinese | 32 | 25/38 | 38/38 | 25/48 | 38/41 | 11 → 29 |
| Japanese | 32 | 23/38 | 38/38 | 23/47 | 38/41 | 9 → 29 |
| Saved notes | 66 | 67/90 | 90/90 | 67/96 | 90/98 | 24 → 58 |
| Stored documents | 12 | 0/6 | 6/6 | 0/42 | 6/6 | 0 → 12 |
| Older chat messages | 18 | 6/18 | 18/18 | 6/6 | 18/18 | 6 → 18 |
| Low, 4,096 | 48 | 33/57 | 57/57 | 33/63 | 57/60 | 15 → 45 |
| Automatic, 24,576 | 48 | 40/57 | 57/57 | 40/81 | 57/62 | 15 → 43 |

The initial shortlist recovered 96/114 values on the baseline and 114/114 on the final candidate. Empty expectations were correct in 6/18 and 18/18 respectively. The baseline's perfect precision on older chat messages came with only one-third of the required values. This illustrates why both measures matter.

The app preserved the original question and its budget in every run. No scored value appeared in a privileged prompt. Eligibility checks used expired, disabled, deleted, scoped and private records, as well as old non-user, unfinished and attachment-only content. A separate clock check rejected expiration exactly equal to query time. Three timed repetitions selected the same values as the first call.

## Cost and scan boundaries

| Final fresh set | Baseline | Final |
|---|---:|---:|
| Median of per-case warm medians | 0.221 ms | 0.240 ms |
| 95th percentile of warm medians | 8.073 ms | 9.334 ms |
| Initial call median after setup | 0.244 ms | 0.267 ms |
| Initial call 95th percentile | 8.153 ms | 9.331 ms |
| Host process peak resident memory | 39.98 MiB | 40.48 MiB |
| SDK omissions from loaded pages, summed over checks | 942 | 972 |
| Maximum SDK omissions in one check | 106 | 116 |

Restoring older evidence used room that would otherwise hold recent filler. The result is a measurable trade-off. The test did not measure the downstream value of the displaced text. Timing includes Swift request preparation and the local document call where applicable. It excludes database population, scoring and network requests. These are single-machine test builds. The timing increase is within the predefined tolerance. It should not be used to claim a speedup.

The [storage probes](../tests/apple-recall/results/scans.json) time the first lookup after reopening SQLite and the median of nine warm lookups. Open time is recorded separately. The OS file cache remained active.

| Synthetic stress case | Baseline first / warm | Final first / warm | Final behavior |
|---|---:|---:|---|
| 1,600 old messages with nearby IDs | 1.46 / 1.07 ms | 1.20 / 0.78 ms | Target recovered, one result instead of 32 decoys |
| 3,900 notes with nearby IDs | 6.39 / 6.03 ms | 6.13 / 5.67 ms | Target recovered, one result instead of 96 decoys |
| 288 files with nearby IDs | 3.94 / 3.89 ms | 3.59 / 3.69 ms | Target recovered, one result instead of 16 decoys |
| 380 messages with 14 KiB of filler each | 10.96 / 10.88 ms | 12.12 / 12.53 ms | Oldest prefix retained, 380 rows clamped at a total of 4,194,304 scored bytes |
| 28 messages, target after 8,120 bytes | 0.47 / 0.40 ms | 0.67 / 0.56 ms | Target recovered |
| 18 messages, target after 21,300 bytes | 0.53 / 0.41 ms | 0.65 / 0.52 ms | Still missed, 18 clamped rows reported |
| 8,200 old messages | 3.43 / 3.04 ms | 3.49 / 2.95 ms | Still missed beyond the 8,192-row cap, limitation reported |

An early design spent up to 16 KiB per message in newest-first order. It stopped after 292 of the 380 crowded records and lost an older prefix that release recovered. A two-pass alternative recovered it but took 26.7 ms warm. The final bounded share retained that prefix in a single pass. The additional time for long histories remains visible.

## Remaining limits

A new note with a different ID can correct only one field or add an independent fact. Newer timestamps alone cannot distinguish these operations. For each ID the SDK checks the latest revision within scope. If that revision is disabled, it omits the note. Distinct IDs remain independent. An explicit replacement relationship would allow selective suppression without silently dropping compatible facts.

Names without mixed identifiers still depend on lexical overlap. The earlier challenge also retained three low-effort misses in which a quantity appeared only in the question. Short IDs, alternate spellings, purely numeric references and non-ASCII identifiers lack the new whole-key guarantee. A product name with a digit can resemble an identifier and narrow retrieval too far. Title- or tag-only matches can produce values with limited visible attribution.

The final comparison used a small, deliberately difficult synthetic sample. It does not assess model reasoning, real user relevance, memory across all languages, or Windows and Android host integration. The [test guide](../tests/apple-recall/README.md) describes reproduction and the exact inputs required.


## Follow-up in 1.3

Three previously unseen Japanese prompts exposed missing records at two different stages. The shortlist could fill up with words from an output instruction, or a return word could act as a required name. A [first experiment](../tests/apple-recall/localized/README.md) separated the causes. An additional [independent check](../tests/apple-recall/localized/followup/README.md) found 24 of 24 required records with the combined correction, compared with 19 before the change. The selected set was exact in 29 of 30 cases. One Japanese question still admitted two extra records. None of these counts represent model answer scores.

The [local and hosted notebook measurements](../examples/local-text/measurements/README.md) report answer quality separately. After the retrieval revision, the small local model included more expected values but produced fewer exact responses on that task bank. Treat the original 1.2 measurements as historical.
