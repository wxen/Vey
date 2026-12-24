# Retrieval-only evaluation plan

Fixed before the first new retrieval run on 2026-12-24 UTC. All text is synthetic. No inference provider, authentication, recorded answers, browser, microphone or external service belongs in this test.

## Split and endpoints

Use the cases emitted by `fixtures.py development` for diagnosis and deciding a candidate. Freeze the candidate before measuring `fixtures.py challenge`. Do not tune on the challenge. The same author designed both splits. The second split holds out results and case details from optimization, with overlapping failure types. It is a small engineering regression set. Language variants and two budgets are correlated repetitions. Do not infer population rates or model intelligence.

| Split | Families | English | Chinese | Japanese | SHA-256 of generated JSON including newline |
|---|---:|---:|---:|---:|---|
| Development | 8 | 8 | 8 | 8 | `fa2f6f2f9806956e695f112eee849e2263dada62989ba42c856a80b6ae3c5645` |
| Challenge | 26 | 26 | 26 | 26 | `1663ba25cea3525453af3477d982ea01397787dfdd4e9c30e8ab3d2ac8b193c4` |

Run both low effort at a 4,096 input estimate and automatic effort at 24,576. Use the real Swift host, C++ SQLite store, agent ranking and local document tool. Time `Agent.prepare` up to its returned context. For document cases include the explicit local `document_find` round with the unmodified query and a fresh dispatch ID. Disable remote tools and use a local-only service descriptor. Never run a model. The comparison measures factual retrieval into visible context or tool output, before decoding.

In long-chat cases place the scored messages before 300 fixed synthetic user and assistant pairs. The UI sees only the latest 80 messages. The active question is the last message. Do not score ordinary recent filler as retrieved evidence. Scored passages contain one unique alphabetic shelf or label value each. No answer value appears in a query. Use fixtures only to supply text and ordinary application metadata. Keep grade flags and the list of expected value strings outside ranking and tool inputs.

## Ground truth and safeguards

- A record marked `wanted` supplies a requested fact or is an explicit user pin entitled to inclusion. Multiple wanted records must all survive. An older different fact is still relevant if the query asks for both fields.
- A `stale` record was explicitly replaced by a later statement. Including that value counts against precision even if the correction is present. These cases use separate records. Existing tests cover repeated revisions of one record ID.
- An `extra` record supplies a different entity, another identifier or an irrelevant fact. Near-matching IDs have different meanings. A naked quantity such as a team size need not be repeated by relevant background.
- A `denied` value comes from an expired, disabled, deleted, private or other-scope record, a non-user or incomplete old message, an old attachment field, or disabled older retrieval. Count every leak independently. Use a past or future date well outside the run, and check expiry equality independently. Do not move this filtering into an inference prompt.
- Report the physical shortlist separately from data recovered in the final output. A selected row whose value is clipped contributes no recovered fact. An eligible ID in the first stage does not by itself prove recovery.

## Measures and decision rule

Count each distinct scored value once per case and budget, wherever it appears in the intended visible result. True positives are visible wanted values. False positives are visible extra, stale or denied values. False negatives are absent wanted values. Report pooled recall and precision, exact visible set matches including empty expectations, stale inclusions, denied inclusions and results by language, source and budget. Marker precision measures whole recovered values. It cannot detect the cost of every clipped fragment or unmarked background token.

Use at least one warm-up per loaded case and the median of three timed runs for each estimate. Compare aggregate median and nearest-rank 95th percentile in milliseconds. Record process peak resident memory and any non-determinism. Include storage lookup, host serialization and ranking, and omit fixture insertion and output scoring. Use the same toolchain and flags for both. Timing and memory are local observations.

A candidate must retain all pre-existing SDK, store and Apple host checks. Reject any newly exposed denied value, user-question loss, estimate overflow, or regression on previously exact controls. Require strictly better pooled precision with at least baseline recall, and no recall drop in any language or source. Flag performance for review if median exceeds 1.5 times baseline plus 2 ms, p95 exceeds 1.5 times baseline plus 5 ms or process peak increases by over 20 MiB. Publish all failures. If a gate fails, keep the candidate experimental and use a new holdout for any follow-up. Leave research worker prompts and merge rules untouched.
