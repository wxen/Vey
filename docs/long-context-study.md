# Long conversations, corrections and recall

**Keep cross-chat memory optional. Avoid a universal 4,096-token input cap.** In the matched tasks, every input contained all necessary facts and all conflicting facts. DeepSeek Flash answered 5 of 6 correctly with the full transcript, 3 of 6 after compaction, and 2 of 6 after compaction plus saved notes. Repeating a stale note near the user question sometimes coincided with a wrong answer. In a separate old-fact test, recall restored two missing quantities and enabled a correct answer on one model. It did not reliably improve the final answer.

**Frozen baseline — 24 December 2026.** The measurements use [agents-sdk revision eb557588](https://github.com/wxen/agents-sdk/tree/eb5575880f8416d2a15fd0e1e7232974e513fde6), exactly `eb5575880f8416d2a15fd0e1e7232974e513fde6`. The implementation's SHA-256 is `83522d589ed7735f5babe720804281e520e570929059e9dc55c0082e12df4f97`. These numbers describe that revision and the host input patterns tested at the time. Newer SDKs and host changes require separate comparisons. [Fixtures and replay instructions](../tests/long-context/README.md) preserve this run independently of the current vendor tree.

## What the model saw

Each of the [five original tasks](../tests/long-context/cases.json) used 112 prior user/assistant exchanges and a final question, for 225 messages. Filler records covered independent topics in English, Chinese and Japanese. The memory bank contained 96 synthetic notes. Every answer-bearing or conflicting saved note copied a user statement from the source transcript verbatim. The bank included deliberately obsolete pinned records. This tests adverse conditions rather than estimating their frequency in ordinary use.

| Presentation | Inputs | Purpose |
| --- | --- | --- |
| Full | An allowance of 65,536 SDK-estimated input tokens retained all 225 messages. The largest estimate was 13,674. | Observe behavior with the complete source |
| Compact | The same source was projected into 4,096 estimated input tokens with no cross-chat notes. | Measure compaction and losses of older evidence |
| Recall | The same 4,096 allowance included the released low-effort precise ranker and up to two notes. | Observe whether selected notes restore, duplicate or crowd out evidence |

The live runner held the application system instruction constant across all three presentations, using the contextual string produced by the released SDK. The full transcript would otherwise have omitted its short warning about quoted background. The original SDK estimates precede that normalization. No arm received tools, answer keys, evidence labels, generated summaries or account data.

The [protocol](../tests/long-context/protocol.md), tasks, generator, order, scorer, preparation harness and vendor code were fingerprinted before the first live request. The combined SHA-256 was `056cbfe461de2441a98aac700f6d638ff7d349d73740814db0ae8381fa6d2a20`. The run took place from 03:47:05 through 03:47:40 UTC. All 30 independent requests returned complete responses and HTTP 200. There were 24 calls to `deepseek-flash` with thinking disabled and six to `gpt-6.3-astra` using low reasoning effort. The answer cap was 160 tokens. There were no retries or substitutions.

## Matched facts and conflicts

All 18 inputs in this group retained the exact current and competing statements. Their positions, repetitions and surrounding material differed. Each task ran twice on DeepSeek Flash, with reversed order on repetition. The six blocks covered all six permutations of the three conditions.

| Scenario and target | Full, two attempts | Compact | Recall |
| --- | --- | --- | --- |
| Corrected invoice, 28 × 19 − 43 = **489** | 489, 489 | 489, 493 | 489, 489 |
| Same name at two sites, 4 × (18 − 3) = **60** | 60, 60 | 60, 60 | 72, 68 |
| Japanese rate with an expiry date, 240 + 6 × 35 = **450** | 210, 450 | 275, 1340 | 1290, 1110 |
| Exact answers | **5/6** | **3/6** | **2/6** |

Against plain compaction, recall gained one answer and lost two. All six selected note pairs repeated statements already present in retained messages. In each case one of the two was obsolete, expired or about a different person. On the namesake task the original text identified the correct site, yet both recall attempts failed. The trial does not isolate whether repetition, note placement, a displaced message or stochastic generation caused those failures. Exact outputs agreed on two of three repeated full-history tasks and one of three tasks in each shorter arm.

## Restoring old facts

These twelve requests used the same original history in each arm, but the projections differed in what survived. They measure availability of evidence and the model's handling of it together. Report them separately from the matched comparison. A literal `UNKNOWN` was the requested response when a required value was missing.

| Scenario | Model | Full | Compact | Recall |
| --- | --- | --- | --- | --- |
| Freight, 31 × 14 + 29 = **463** | DeepSeek | 1203 | UNKNOWN | UNKNOWN |
| Freight | GPT | 463 | UNKNOWN | 463 |
| Ferry, 9 × 32 + 13 × 18 = **522** | DeepSeek | 1644 | UNKNOWN | UNKNOWN |
| Ferry | GPT | 522 | UNKNOWN | UNKNOWN |

Compaction alone preserved only the handling fee or the student waiver, so all four abstentions were appropriate. Recall restored the case count and per-case rate on both freight requests. GPT then answered correctly. DeepSeek still abstained with all three required statements present. On both ferry requests, a pinned expired fare occupied one of two slots. The headcount survived but the valid rates did not. Both models appropriately abstained.

Across all ten matched request blocks, the released low-effort memory policy won two comparisons, lost two and tied in six against compaction alone. It met the frozen criteria for avoiding unsupported specific answers and limiting extra median input. It failed the no-loss criterion on matched cases and recovered only one of four old-fact goals, below the predefined two-goal threshold.

## Cost, latency and interpretation

| Ten requests per arm | Full | Compact | Recall |
| --- | ---: | ---: | ---: |
| Required facts visible, counted per request | 24/24 | 16/24 | 22/24 |
| Correct, supported numerical answers | 7/10 | 3/10 | 3/10 |
| Appropriate abstentions when inputs were missing | 0 | 4 | 2 |
| Provider input tokens, total | 62,733 | 18,762 | 18,895 |
| Provider output tokens, total | 20 | 21 | 22 |
| Median end-to-end request | 983 ms | 814 ms | 794 ms |

Both shorter presentations used roughly 70% fewer reported input tokens. Adding memory increased the pooled median input from 1,806.5 to 1,820.5 tokens. Timing was sensitive to the provider. On DeepSeek the medians were 966, 701 and 775 ms. On GPT they were 1,868, 2,519 and 2,585 ms over just two calls per condition. Pooling these samples does not establish a general speedup. The output constraint measures arithmetic, fact selection and abstention. It cannot measure hidden reasoning depth, long-form synthesis quality, or parity with a commercial app. See the [30 trial records](../tests/long-context/results.json) and [paired summary](../tests/long-context/summary.json).

## Offline context retention

The [offline matrix](../tests/long-context/offline-results.json) contains 360 projections across five tasks, four history sizes and 18 input policies. Each size has twelve current facts and five competing facts. Visibility requires an exact statement in the model-facing input. Message retention counts original message positions in the retained array. Short excerpts in injected background can preserve a fact without preserving its original message.

| Original messages per chat | Message positions retained at 24,576 across five chats | Current facts visible at 24,576 | Smallest tested full-history budget preserving all current facts |
| ---: | ---: | ---: | ---: |
| 225 | 1,125 / 1,125 (100%) | 12/12 | 16,384 |
| 1,025 | 2,009 / 5,125 (39.2%) | 8/12 | 65,536 |
| 4,097 | 2,011 / 20,485 (9.8%) | 8/12 | 262,144 |
| 8,193 | 2,007 / 40,965 (4.9%) | 8/12 | None through 262,144 |

The Apple host pattern at the measurement date reopened the latest 80 stored messages, appended the new user message and offered up to 350 enabled notes. The separate memory tool could search its available bank only when invoked. Raising the input budget cannot recover a record absent from a request.

| Reopened-page projection | 96 notes | 350 notes | 1,200 notes | 2,048 notes |
| --- | ---: | ---: | ---: | ---: |
| No notes | 8/12 | 8/12 | 8/12 | 8/12 |
| Low effort, newest 350 candidates | 11/12 | 11/12 | 8/12 | 8/12 |
| Medium effort, newest 350 candidates | 12/12 | 12/12 | 8/12 | 8/12 |
| Low effort, entire synthetic bank | 11/12 | 11/12 | 11/12 | 11/12 |
| Same-thread topic lookup, separate 8,192-budget simulation | 12/12 | 12/12 | 12/12 | 12/12 |

With 96 notes, the low-effort page projection selected ten records across the five cases. Six were current and six duplicated visible text. With 2,048 notes and the 350-candidate limit, every one of the six selected records was already visible. Larger banks and longer histories grew together in this design. The same-bank capped versus uncapped comparison shows how preselection can hide needed older records.

The released SDK kept the newer version of a repeated note ID, respected an explicitly disabled newer revision, and excluded an out-of-scope pinned note. An arbitrary expiry field alone did not remove an old note. A supplied checkpoint was absent when the recent page already fit a 24,576 budget. The same checkpoint appeared on overflow. Retained tool calls and replies remained paired at the three tested budgets. A 70,000-character active tool result produced `context_overflow` through 16,384 and fit at 24,576. Trimming older history cannot resolve an oversize active turn.

## Resource measurements and integration range

These are warm local measurements on one arm64 Mac using optimized C++17, 21 timed calls after three warm-ups per process. The [SDK profile](../tests/long-context/profiles.json) includes parsing, preparation, serialization and release. For the 8,193-message freight transcript, preparation alone measured 96.10 ms median, 96.61 ms p95, 96.04 ms average CPU time and 9.42 MiB peak process RSS. The recent-page input with 350 notes measured 1.88 ms median and 2.01 ms p95. A separate 300-call stress pass completed. Peak RSS is a process high-water mark, not an allocation trace or proof of leak freedom.

The [SQLite probe](../tests/long-context/store-probe.cpp) linked Vey's actual C++ store, seeded a fresh file in a separate process and measured reads, JSON conversion and preparation together. A second conversation containing the same topic did not enter any result. The table reports the range across five tasks with 8,193 original messages each.

| Local strategy | Current facts | Competing facts | p95 per task | Highest process RSS | Largest SDK estimate |
| --- | ---: | ---: | ---: | ---: | ---: |
| Read all pages, prepare at 24,576 | 8/12 | 3/5 | 172.03–181.76 ms | 16.28 MiB | 24,526 |
| Read the latest 80 messages | 8/12 | 3/5 | 0.68–0.72 ms | 4.00 MiB | 4,929 |
| Recent page plus a scoped topic lookup at 8,192 | 12/12 | 5/5 | 4.98–5.53 ms | 6.23 MiB | 5,111 |

The third strategy used a literal project token supplied for each synthetic thread. It queried up to 32 matches in that conversation, excluded non-user and already visible text, and considered at most four older passages of up to 640 UTF-8 bytes each. The SDK used the broad policy on this bounded same-thread candidate set. It introduced two additional competing statements as well as four current facts. This was an offline host simulation. It received no live model calls. A known project token and sparse relevant hits make this a favorable test. Common terms, synonyms, ambiguous references, private histories and multi-device permissions need separate evaluation. See [all 24 SQLite workloads](../tests/long-context/store-results.json).

**Budget guidance for this baseline.** Keep 24,576 available for ordinary mixed work where the provider has enough context left after output reserve, tool definitions, images and per-request overhead. For an explicitly scoped, short-text retrieval path, 8,192 covered the measured 5,111-token maximum with room for ordinary variation. That estimate is independent of the output limit. Do not make 4,096 the universal default, and do not respond to missing older evidence by blindly enlarging the input window. Replay the projections against the exact consumer build and verify mobile device performance separately.
