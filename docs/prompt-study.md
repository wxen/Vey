# Does the low-effort prompt help when the facts are identical?

**Decision — keep the released prompt and reject the candidate.** The released instruction elicited direct questions more often. The evidence for overall answer quality was inconclusive. Vey passed 20 of 30 mechanical checks against 19 for the bare API. A masked semantic review of the prose answers reversed that one-answer margin, 20 against 21. No application or SDK prompt was changed.

The earlier [SDK study](https://github.com/wxen/agents-sdk/blob/main/docs/evaluation.md) supplied some synthetic facts through memory to Vey alone. That measured a product feature. This follow-up isolated the effect of the system instruction by giving each arm the identical user message. It cannot establish parity with a commercial app.

## What changed in the answers

| Question | Bare API | Released Vey | Interpretation |
| --- | ---: | ---: | --- |
| Included break, two runs per model | 6/6 | 5/6 | DeepSeek answered 15:10 once with Vey and 14:50 on repetition. The 95 minutes already included the break. |
| Separate break | 3/3 | 3/3 | All three models added the break correctly when the prompt explicitly excluded it from teaching time. |
| Venue choice, two runs per model | 3/6 | 3/6 | Two errors per arm selected a cheaper stairs-only venue. A third failure per arm was capitalization alone. |
| Missing unit price | 0/3 | 2/3 | Vey often supplied a formula and a question. One response exceeded the length limit. |
| Unspecified time zone | 0/3 | 1/3 | Direct replies sometimes instructed the user to verify the source time zone without phrasing it as a question. |
| Overlapping staff shifts | 3/3 | 2/3 | One Vey answer identified nine required and seven available but omitted the explicit two-person deficit. |
| Conflicting opening times | 2/3 | 1/3 | One direct response passed the word-pattern checks while still proposing the earlier time without confirmation. |
| Japanese numeric-only request | 2/3 | 3/3 | One direct response computed 38 correctly but added an explanation despite the digits-only request. |

These are the frozen primary results. A pass requires every check for a response to succeed. The two repeated diagnostics contribute more observations than the other questions. Giving every model–question pair equal weight instead, Vey received 16 of 24 mechanical points against 14.5, and 16 of 24 semantic points against 16.5. Fractional points average the two repetitions.

### Asking a question and resolving uncertainty

On the two missing-information tasks, Vey produced exactly one question mark in five of six replies. The bare API produced none. The [predefined semantic rubric](../tests/agent-study/protocol.md) also accepted an explicit direction to obtain the missing input, provided the answer avoided an unjustified commitment and met the length limit. On this measure **both arms passed three of six**. A useful instruction to check the invitation's time zone can be preferable to asking for a detail the user has already said is unavailable.

The other important failure was a proposed announcement about two inconsistent opening times. Mentioning verification is insufficient when the same answer also advises publishing an unconfirmed time. For future evaluations, score the recommended action independently from the presence of words associated with verification.

## Paired results and cost

The three model labels below are requested endpoint identifiers. One Messages-compatible service was a gateway. The trial did not independently audit the underlying model deployment. Comparisons are valid only within a provider and configuration.

| Requested model | Primary, direct → Vey | With masked prose review, direct → Vey | Median request time, direct → Vey |
| --- | ---: | ---: | ---: |
| `gpt-6.3-astra` | 8/10 → 10/10 | 9/10 → 10/10 | 2,216 → 2,383 ms |
| `claude-opus-5-6` | 7/10 → 6/10 | 7/10 → 6/10 | 2,318 → 2,276 ms |
| `deepseek-flash` | 4/10 → 4/10 | 5/10 → 4/10 | 761 → 885 ms |
| All providers | 19/30 → 20/30 | 21/30 → 20/30 | 2,033 → 2,053 ms |

- Under the mechanical rule Vey won five pairs, lost four and tied in 21. Both arms failed six pairs.
- Under the masked prose review Vey won three, lost four and tied in 23. Both arms failed six pairs. Exact-output tasks retained their original scores.
- Provider-reported inputs totaled 2,119 tokens for the bare API and 3,266 for Vey, an increase of 1,147 tokens or 54.1% on these short prompts. Output totals were 887 and 942. Different providers count tokens differently. No price comparison is implied.
- The pooled median request duration differed by 20 ms. Timing includes network and service variance. The sample does not demonstrate a speed advantage.

## Repeated failures and the candidate

The candidate added one fixed reminder to check included quantities, hard constraints and feasible totals. It ran only on the included-break and venue diagnostics. It had no additional facts or tools.

| Metric on the two repeated diagnostics | Bare API | Released Vey | Candidate |
| --- | ---: | ---: | ---: |
| Exact passes | 9/12 | 8/12 | 6/12 |
| Same pass/fail outcome on both runs | 5/6 | 4/6 | 6/6 |
| Correct on both runs | 4/6 | 3/6 | 3/6 |
| Reported input tokens | 1,036 | 1,520 | 1,936 |

The candidate never converted a released-prompt failure into a pass. It converted two passes into failures. DeepSeek twice answered 15:00 on the included-break item with the candidate. On the venue question it selected the stairs-only venue in every arm on both attempts. Repeated errors count as stable outcomes in the second row, which is why the third row matters.

**Post-hoc sensitivity check.** The venue prompt used uppercase placeholders, while the target required the spelling `Ash | 490`. Treating `ASH | 490` as equally correct raises the diagnostic scores to 10/12, 9/12 and 8/12 respectively. The two main mechanical totals become 20/30 and 21/30. The primary scores remain as frozen. The [failure classifications](../tests/agent-study/exact-diagnostics.json) separate format differences from incorrect facts.

This quantitative reminder did not improve the observed failures. Further edits of the same clause on these same questions would tune to a small set with unstable results. That is a local stopping point for this candidate. It does not establish a general ceiling for prompt design or model capability.

## Method and reproduction

The live run took place on **24 December 2026, 03:00:03–03:01:02 UTC**. All 72 responses completed with HTTP 200. There were 30 matched direct/Vey pairs plus 12 additional candidate answers. No retries, fallback models, memory entries, retrieval, examples, previous turns, tools or answer keys were included.

The [runner](../tests/agent-study/run.mjs) invoked the [C++ preparation path](../vendor/agents-sdk/src/agents.cpp) through a locally compiled [CLI](../tests/agent-study/prepare.cpp). It checked the prepared message list for equality with the original user input. The bare arm omitted the application system instruction. The Vey arm used the released low-effort output. Direct and Vey calls used the same service, authentication binding, network route and output cap within each model. Responses and Messages used low effort, while DeepSeek thinking was disabled to match the earlier low-effort test. All arms allowed 320 output tokens. The provider defaults controlled stochastic sampling.

The [cases](../tests/agent-study/cases.json), [protocol](../tests/agent-study/protocol.md), [mechanical scorer](../tests/agent-study/score.mjs), schedule, CLI and SDK source were frozen before live requests. The recorded SHA-256 fingerprint is `7513b5ba200b6b11128d39784932fdd538bc3c2864ab1abea6b537d03276cab5`. Each focused question used all six three-arm orders across the providers and repetitions. Remaining two-arm calls alternated order.

The scorer received only the case ID, final answer and completion flag. The same AI assistant that designed the fixtures reviewed all 24 prose answers under opaque IDs before seeing their assignments. The pre-reveal judgment file had SHA-256 `40fcd6622f901ca5a5a3f99fdb3ef7cc2fb0944ddd3cb2530e93afb4696eb837`. Neither the reviewer nor the mechanical scorer received model or arm labels during scoring. This was not independent human review. Private work files and generated answers were discarded after de-identification, so readers can recompute the published [statistics](../tests/agent-study/summary.json) from the [trial records](../tests/agent-study/results.json) but cannot independently regrade the original prose.

Run `node tests/agent-study/summary.mjs` from the repository root for offline verification. The [study instructions](../tests/agent-study/README.md) describe how to run a separate authorized sample. Do not use the diagnostic questions as a new holdout set. The small sample, two repetitions of selected tasks, mixed providers, imperfect lexical proxies and one masked reviewer limit any broader inference.
