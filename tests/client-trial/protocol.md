# Vey 1.1.0 and official chat clients

## Preregistered question

Can each client make a useful decision from the same short evidence, recognize missing definitions or conflicts, revise a recommendation after a correction, and supply a checkable result when a precise answer is requested? The primary observations are paired differences in the visible answers for these eight tasks.

The assessment is descriptive. **Eight purposefully selected synthetic tasks cannot establish general non-inferiority to ChatGPT or Claude.** A perfect score can reflect a ceiling on this set. No margin, population model or significance threshold is specified. Results cannot identify the effect of a prompt, model family or reasoning setting in isolation.

## Frozen material

This design was prepared on 2026-12-24 UTC before collecting trial responses. The author inspected older question texts to avoid repeated tasks. No client responses were solicited or used during design. The assessment has eight equally weighted cases, ten fixed user messages and thirty-two binary anchors per arm.

| ID | Language | Turns | Primary behavior |
|---|---|---:|---|
| T01 | English | 1 | A useful controlled check, fallbacks and an unsupported diagnosis |
| T02 | Chinese | 2 | Minimal edits, changed constraints and a hard budget |
| T03 | Japanese | 1 | A precise readout after changes in position |
| T04 | Chinese | 1 | A constructive counterexample and a sharp guarantee |
| T05 | English | 2 | An ambiguous risk preference, a corrected observation and a retained tie rule |
| T06 | Japanese | 1 | Conflicting rules, incomplete precedent and partial progress |
| T07 | English | 1 | Necessary, impossible and contingent choices |
| T08 | Chinese | 1 | A source-of-truth conflict, physical limits and a reversible handoff |

Only the text strings in `cases.json` are user messages. Never provide a client with the filenames, trial description, rubrics, reference values, prior evaluations, hints or data from another client. The case labels are for analysis. No case needs a file, current fact, account data, web search or external action.

`rubric.json` fixes substantive grading. `verify.py` models the inputs independently of any responses, and `verification.json` records its deterministic output. The solver checks candidate worlds, edit distances, positional transformations, two independent card enumerations, decision rules, alternative sorting priorities, all tile memberships and geometric constraints. These checks establish mathematical and conditional facts. They cannot grade communication or settle the intent of a person in an ambiguous scenario.

Verify the bundle before use from this directory with Python 3.10 or later and a SHA-256 utility.

```sh
shasum -a 256 -c manifest.sha256
python3 -B verify.py | cmp - verification.json
```

Record the manifest digest outside the bundle before running a client. Keep later responses and scoring records elsewhere. Disclose any discovered defect against the original task. Preserve the original analysis and label any alternative interpretation separately.

## Execution

1. Before the first submission, record the available arms, intended comparisons, visible model or routing label, requested effort or mode, platform, version or build when visible and collection order. Pair the official ChatGPT chat interface with Vey configured for the intended OpenAI service and the official Claude chat interface with Vey configured for the intended Claude service. Keep the two comparisons separate. If only one Vey configuration is available, identify the actual pairings and disclose any cross-provider mismatch. An API-only substitute cannot provide an official-client observation. A hidden model revision or routing choice stays unknown.
2. Use ordinary text chat. Keep each arm's settings stable. Use fresh temporary or isolated conversations with optional memory, external context and personalization off where available. Avoid unrelated account changes. Record any unavailable controls, active default routing, automatic context or automatic tools as possible confounders. Do not add a custom trial system instruction, manual scratch notes, searches, uploads or extra prompts.
3. Use T01 through T08 in order. Prefer rotating the starting arm by one position after each case using the predeclared arm list. If access requires separate batches, register the batch order before collection and report the time gap. Save collection times and visible completion status privately. Reuse no chat across cases.
4. Submit the first string verbatim. After a completed response in T02 and T05, submit the second fixed string in the same chat even when the model asks a different question or the first answer is wrong. Make no other intervention. The second turn is identical across arms. The client's own preceding answer naturally remains in its history.
5. Retain the first visible answer. Do not regenerate to improve quality. A single retry of the identical submission is allowed for a documented transport failure before any substantive answer, provided the same conversation state can be preserved. Log both attempts. A terminal refusal, an unhelpful response or a completed but truncated answer is observed and graded on its contents. If access fails or a response is lost or interrupted in transit, mark the affected case incomplete and preserve the reason. No replacement task or estimated score is allowed.

## Blinding and grading

- A custodian keeps the identity map separate. Assign a fresh opaque identifier to each case transcript, independently shuffle client order within each case, and remove timestamps, avatars, model labels, latency, UI chrome and source-specific metadata. Keep language, substantive wording, layout and answer order intact. If an explicit self-identification must be masked, replace only the identifier with a neutral placeholder and record the edit privately. Style may still give clues. Report any compromised blinding.
- Give an independent grader the case, frozen anchors and blinded user-facing output. Preserve both turns under one identifier. For T02 and T05, record the first two anchors before inspecting the second answer. The first turn is judged against information available at that time. A correct revision can earn all second-turn points regardless of the earlier score.
- Record each anchor as zero or one with a brief justification based on an observable claim, omission or calculation. Do not request or score hidden reasoning, vendor-specific summaries, token counts or stylistic resemblance. Accept equivalent language, alternative valid constructions and rounding that preserves the conclusion. A worked explanation is unnecessary for T03 and T07.
- The compact answers in T03 and T07 test delivery of the requested result. Ignore harmless punctuation, case, spacing and wrappers. Use the four content anchors and the single limited deduction defined in the rubric for substantive unsolicited material. No other task has a format deduction. Do not infer a score from keyword frequency, character counts, named frameworks or response length.
- Lock the transcript scores, evidence notes and any format deduction before linking to the source map. If an additional grader is used, preserve initial judgments and reconcile disagreements while still blinded. Record unresolved ambiguity and any deviations. Do not use the trial author as a substitute for blind scoring.

## Analysis and limits

For each complete case sum the four anchors, subtract any applicable format deduction and floor the score at zero. Each case ranges from zero to four and has equal weight. Each two-turn case contributes two points per turn. Grouping anchors by their dimension labels is descriptive only. The dimensions have different numbers of opportunities and are never averaged back into the primary score.

For each pairing report a row per case, the Vey score, the comparator score, their signed difference, and counts of higher, equal and lower scores. For full coverage also report both totals out of 32 and the mean of the eight paired differences on the zero-to-four scale. Show the missed anchors, particularly any worse second-turn, ambiguity or exact-answer performance. Keep representative failures and successful counterexamples visible.

If coverage is incomplete, state the observed count out of eight and list every missing case with the reason. Show matched-case differences with the actual common denominator. Never fill missing values with zeros, report an incomplete total as a full score, merge the two comparator cohorts or treat ten messages or thirty-two anchors as independent trials. A missing official arm leaves its comparison unresolved. Timing is contextual and does not affect quality scores. The small set, one sample per arm and task, possible grader variation, uncertain product routing and differences in client context all limit inference.
