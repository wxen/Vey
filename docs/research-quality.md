# Does parallel research help a Vey user?

**Use a single pass first for short, self-contained packets.** On two new tasks, dispatching three DeepSeek reviews concurrently reduced total time by 47.7% and 46.4% against running the **same three reviews serially**. A single high-effort request still finished sooner in both cases. The parallel route more than doubled combined parent input, and the quality ranking changed under a reasonable alternative reading of the rubric.

This is a frozen test of [Vey 1.0.2, revision 250a6b9](https://github.com/wxen/Vey/tree/250a6b914d07069f81a6781d704d149932f28277), dated 24 December 2026 UTC. It does not describe changes made later. Two scenarios establish specific failure modes and timing observations. They cannot establish equivalence with an official client, the optimal effort for all tasks or the depth of a model's private reasoning.

## New questions

The [official-client observations](official-clients.md) and [low-effort study](prompt-study.md) used short standalone prompts. The [history recovery experiment](history-recovery.md) tested whether old facts reached the model. The earlier [SDK research study](https://github.com/wxen/agents-sdk/blob/main/docs/evaluation.md) compared worker assignments against a single request but did not execute the same three-worker plan with a serial transport. This study uses [two new decision tasks](../tests/research-quality/cases.json), four synthetic records per task and one note to a project lead.

**Voice drafts, English.** The product lead has one afternoon and no clear diagnosis. The proportion of drafts needing repair increased from 30/200 to 45/250, or 15% to 18%. Quiet-room repairs fell from 5% to 3%. Busy-location repairs fell from 30% to 28%. The proportion of busy-location drafts grew from 40% to 60%. With the previous mix, the updated rate would be 13%. A different field cohort and a changed release gesture complicate attribution. The most useful next step is to compare matched recordings under both gestures by environment and measure clipped endings or repairs before replacing the recognizer.

**Interview pilot, Chinese.** Six devices must use an external service on actual interviews to pass formal acceptance. The signed project boundary keeps originals and derivatives on the device, and the service needs the original text. These fictional constraints conflict. A local recording and manual-summary pilot is feasible. Two devices need offline dictation preparation or typed input. The sponsor must change the acceptance condition or postpone the formal test. Neither a relay nor private chat makes the remote endpoint local. A synthetic demonstration cannot meet the original acceptance condition.

All five answers per task recognized the aggregate pattern or the central acceptance conflict. Only two English answers explicitly named an outcome to measure while comparing controlled inputs. None of the five Chinese answers volunteered both limitations of private chat and proxy routing, despite the engineering record covering both. This criterion deliberately tests whether the answer anticipates a plausible but invalid workaround.

## Timing and cost

Each DeepSeek schedule used the same three worker request bodies for its task. Their hashes matched one-to-one. Each worker received all four original records. The network adapter queued one request at a time or permitted all three to overlap. Each schedule then made its own synthesis call. The recorded maximum concurrency was one and three respectively. Independent outputs varied, so final parent prompts were not identical.

| Task and route | Worker span | Parent request | Total elapsed | Parent input | All input | All output | Strict points |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Voice, one high request | — | 6.64 s | 6.64 s | 348 | 348 | 1,591 | 5/6 |
| Voice, serial reviews | 17.33 s | 5.55 s | 22.90 s | 806 | 1,826 | 5,316 | 5/6 |
| Voice, parallel reviews | 6.03 s | 5.93 s | 11.97 s | 810 | 1,830 | 5,109 | 4/6 |
| Interview, one high request | — | 3.84 s | 3.84 s | 334 | 334 | 734 | 4/6 |
| Interview, serial reviews | 11.83 s | 4.67 s | 16.50 s | 625 | 1,603 | 2,736 | 4/6 |
| Interview, parallel reviews | 3.63 s | 5.21 s | 8.85 s | 620 | 1,598 | 3,082 | 4/6 |

Across both packets, the DeepSeek single-pass calls took 10.48 seconds. The serial runs totaled 39.40 seconds, and the concurrent runs 20.82 seconds. Parallel work shortened the worker phase. Parent latency grew slightly in both concurrent runs. All twelve workers mentioned every supplied source ID. Mentioning the same sources does not prove that the workers found independent evidence or verified each claim.

The parallel runs used **1,430 parent input tokens versus 682** for the two single passes, about 2.10 times as many. Total input grew from 682 to 3,428 tokens and total output from 2,325 to 8,191. The serial and parallel schedules each reported 384 cached input tokens across both examples, but on different tasks. These are provider counters, which can include non-visible reasoning charges. Monetary charges and energy use were not measured. Cache state, transport variability and stochastic output length qualify the timing differences.

### Medium versus high

The pinned [provider adapter](https://github.com/wxen/Vey/blob/250a6b914d07069f81a6781d704d149932f28277/vendor/ai-providers-sdk/src/request.hpp) maps the requested DeepSeek worker effort of `medium` to native `high`. We verified this in every serialized worker request. Comparing those labels would not isolate native effort. The OpenAI single-pass comparison used two actual values of the Responses reasoning field. The user message and all records matched byte-for-byte within a task. Vey also changes the application prompt when high effort is selected, so this measures the combined setting.

| Task, requested model `gpt-6.3-astra` | Native effort | Elapsed | Input | Output | Strict points | Relaxed points |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Voice | Medium | 7.81 s | 296 | 178 | 6/6 | 6/6 |
| Voice | High | 9.88 s | 323 | 399 | 6/6 | 6/6 |
| Interview | Medium | 9.05 s | 330 | 246 | 3/6 | 5/6 |
| Interview | High | 7.85 s | 357 | 289 | 5/6 | 5/6 |

Both English answers described the mix shift and proposed a concrete matched measurement. In Chinese, the high answer explicitly covered derived material and typed fallback. The medium answer named the no-export rule and a manual pilot but left those two details less explicit. Across the two examples, high used 688 output tokens versus 424 for medium. Its apparent two-point gain disappears when implicit coverage receives credit. This is weak evidence for changing a default.

## Review protocol and scope

The [frozen rubric](../tests/research-quality/rubric.md) assigned six binary checks per note. An answer qualified under the strict rule with at least five points, every designated essential item, an intact completion and adherence to the length limit. The masked reviewer saw the question, records, final text, completion and measured length. Model, effort, schedule, timing and worker output stayed hidden until the votes were recorded. The reviewer was the same AI assistant that designed the tasks. There was no independent human adjudicator.

All ten notes fit their requested limits. A high numeric score can still miss an essential condition. For example, a recommendation to review paired recordings received no credit for naming the measurement when it omitted which outcome to compare.

| Route, summed over both tasks | Strict points | Qualified | Relaxed points | Qualified under relaxed reading |
| --- | ---: | ---: | ---: | ---: |
| OpenAI medium | 9/12 | 1/2 | 11/12 | 2/2 |
| OpenAI high | 11/12 | 2/2 | 11/12 | 2/2 |
| DeepSeek high, single pass | 9/12 | 0/2 | 10/12 | 1/2 |
| DeepSeek serial | 9/12 | 0/2 | 10/12 | 1/2 |
| DeepSeek parallel | 8/12 | 0/2 | 11/12 | 2/2 |

The [secondary reading](../tests/research-quality/sensitivity.json) was recorded during masked review and was not part of the primary rubric. It accepted a closely juxtaposed mix explanation, an implied outcome in a clearly paired comparison, or an implicit treatment of derived data and manual fallback. It did not credit a missing warning about the two routing misconceptions. The reversal between serial and parallel under this interpretation makes a quality claim especially fragile.

All 22 requests completed with HTTP 200 between 04:34:45 and 04:36:30 UTC. The English task ran serial before parallel, and the Chinese task reversed that order. The medium/high order also reversed. This balances one ordering choice without estimating ordinary run-to-run variation. No external search, private source, previous conversation, enabled memory, retry, fallback or account changes were involved.

The [compiled test host](../tests/research-quality/Host.swift) used the actual [Apple research coordinator](https://github.com/wxen/Vey/blob/250a6b914d07069f81a6781d704d149932f28277/platforms/apple/Agent/Research.swift), `Agent.prepare`, `ChatTransport`, local SQLite and three C++ codecs. The test boundary supplied a non-streaming transport and isolated service settings. A fresh store held only the synthetic fixtures. The single-pass route received one attachment. Research workers received matching source text through the document path. The research parent received worker notes and a source list. The system checked source coverage before delivery. The elapsed interval included host preparation after fixture setup, worker scheduling, network calls and final assembly. It excluded application startup, UI rendering and seeding.

## What to change and retest

1. **Select a workflow before multiplying requests.** Keep one pass available for compact material. Use parallel reviews for clearly distinct questions or genuinely independent evidence gathering. Show that the three-worker route can make four model calls. Measure both total usage and parent input before claiming that delegation saves context.
2. **Preserve critical evidence.** The parent in this version receives summaries and source IDs. Consider retaining the original mutually exclusive requirements and the sample denominators when they fit. Make worker responsibilities distinct enough to test a diagnosis, find a counterexample or propose a discriminating measurement. A high source count alone should not be treated as verification.
3. **Check worker completeness.** In [offline failure probes](../tests/research-quality/budgets.json), a nonempty worker response with an output-limit finish reason entered the parent as ordinary evidence on both tasks. A transport failure correctly produced a missing-report marker. Three failed workers prevented synthesis. The pinned [short-call helper](https://github.com/wxen/Vey/blob/250a6b914d07069f81a6781d704d149932f28277/platforms/apple/Agent/ChatTransport.swift) returns only text. Carry completion and truncation status through that boundary and mark or withhold incomplete findings. No live worker truncated in this sample.
4. **Bound the aggregate before synthesis.** With deliberately wide synthetic reports, both 4,096-budget probes ended before making a parent request. The corresponding 8,192 and 24,576 runs succeeded at estimates of 4,513 and 6,571 input tokens. The final marker of each wide report was lost even in the larger windows because the merge clips each worker by bytes first. Allocate the parent budget across workers in advance, account for history and tool schemas, and surface any clipping. These figures are stress observations for two fixtures, not universal limits.

The [replay guide](../tests/research-quality/README.md) describes offline verification of 18 fixed request digests and 18 local failure and budget probes. The [public record](../tests/research-quality/results.json) and [summary](../tests/research-quality/summary.json) contain scores and counts without transcripts. The combined pre-sampling fingerprint is `2667ec2451f050f205570d231f0f792d502e15edbc18215a0ab1c31ea844e9c5`. The strict vote digest recorded before unmasking is `c9bfb71ad337ea120c7c28f437f320fe7f01b151afb7ea43283d5f3af9d41df9`. Fresh paid runs will vary.
