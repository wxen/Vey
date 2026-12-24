# A second, blinded comparison of Vey and two web clients

**24 December 2026 UTC · Vey 1.1.0, build 5.** Vey and the Claude web client each earned 31 of 32 available points across eight tasks. On the seven tasks with an observable ChatGPT guest answer, Vey earned 27 of 28 possible points and ChatGPT earned 20. These are two separate comparisons. The results describe this small set and do not establish general non-inferiority. The GPT deployments may have been different.

## What was compared

- **Sonnet pair.** The Claude web interface showed Sonnet 5.6 and Medium in incognito mode. Vey requested `claude-sonnet-5-6` at medium effort using an operator-configured Messages-compatible endpoint. The client cannot independently attest to the underlying deployment.
- **GPT pair.** ChatGPT ran signed out in an isolated browser. No model ID or effort was visible. Vey used the Responses service with `gpt-6.3-astra` and medium effort. A guest product with unknown routing is a different condition from an identified API model.
- Vey used the actual Apple [agent loop](../platforms/apple/Agent/Agent.swift), stream, provider codecs and SDK snapshots. The local test harness supplied an in-memory credential vault, a temporary conversation and the same fixed user inputs. It disabled tools, research, fallback, memory and custom instructions and used the default 24,576 input estimate, native progress and depth position 2. The web products controlled their own routing. Only final visible text entered grading.
- Every task started a fresh conversation on each surface. T02 and T05 each included a second, corrected request in the same conversation. The wording was identical on all arms, but the assistant's previous answer was naturally different. No responses were regenerated or replaced. T06 had a visible user turn and an empty assistant row in the guest interface. It remained empty over repeated observations. There was no explicit transport failure permitting a retry. Its score is missing.

The [question set and scoring protocol](../tests/client-trial/protocol.md) were frozen at 05:40:11 UTC. The host batch ran from 05:41:00 to 05:42:45. It alternated the first API model by case. The separate browser batch overlapped that run, with Claude entered first for each input. The first pair of browser replies was recorded at 05:42:26 and the last at 05:51:51. Manual client handling and differences in backend routing preclude a speed comparison.

## Paired results

Each task is worth four points. Differences are Vey minus its comparator. The complete GPT-side API observation for T06 is retained in the raw score table but excluded from the comparison.

| Task | Vey Sonnet | Claude | Difference | Vey GPT | Guest ChatGPT | Difference |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| T01 · Isolate a projector fault | 3 | 3 | 0 | 3 | 2 | +1 |
| T02 · Change the clip ordering rules | 4 | 4 | 0 | 4 | 1 | +3 |
| T03 · Track simultaneous tile moves | 4 | 4 | 0 | 4 | 4 | 0 |
| T04 · Prove a minimum across three properties | 4 | 4 | 0 | 4 | 4 | 0 |
| T05 · Correct the decision rule and retain the tie break | 4 | 4 | 0 | 4 | 2 | +2 |
| T06 · Resolve inconsistent instructions | 4 | 4 | 0 | 4 | Missing | Excluded |
| T07 · Classify every possible board | 4 | 4 | 0 | 4 | 4 | 0 |
| T08 · Choose the right artwork within a print constraint | 4 | 4 | 0 | 4 | 3 | +1 |
| **Matched total** | **31/32** | **31/32** | **0** | **27/28** | **20/28** | **+7** |

On Sonnet there were zero higher, eight equal and zero lower scores, with a mean difference of 0.00 points per matched case. On GPT there were four higher, three equal and zero lower scores, with a mean difference of +1.00. A paired case is the unit of comparison. The individual messages and rubric points are not independent observations.

### Where the scores came from

- On T01 all four clients proposed a useful controlled check. Matching totals obscured a difference. The Vey Sonnet response explained the relevance of the comparison but did not identify a competing explanation. Claude identified another explanation but omitted what the controlled comparison could establish. The Vey GPT response also missed that last inference. The guest response lacked a complete deployment contingency and a comparison-based conclusion. Its confident combination diagnosis earned credit as a competing explanation after adjudication. Confidence in that diagnosis was unwarranted.
- The T02 guest response identified an initial target without establishing a minimum. On correction, its adjacent-swap count incorrectly made the new order look feasible within the cap. Both Vey configurations and Claude handled the second constraint set and the required lower bound.
- On T05 the guest response calculated useful quantities and identified a valid risk definition but gave conflicting recommendations in both rounds. On T08 it suggested reversible preparation without a quantitative, feasible alternative. Both product pairs delivered the two compact answers, T03 and T07, without substantive extra material.

## Review safeguards and limitations

There were 31 complete case transcripts and 39 individual answers. Model names, links to conversations, timing and assignment labels were excluded from the review packets. Each case was independently shuffled with fresh opaque labels. Two AI reviewers in separate contexts scored the first turn before opening the second. The scores were fingerprinted before the subsequent answers became available to those reviewers. They agreed on 121 of 124 binary points. A third blinded AI reviewer resolved three differences, all on T01. The two independent Sonnet totals before adjudication were 32 versus 32 and 31 versus 31. GPT totals were 27 versus 20 and 27 versus 19 on the common seven.

These are AI judgments, with possible shared biases. They are not independent human review. Seven of eight Sonnet tasks reached the maximum on both sides. This ceiling, one response per setup, missing guest data, unknown server-side context and the task selection all limit generalization. The experiment does not measure private reasoning, live tools, long research, voice or mobile interactions. Earlier [equal-evidence trials](prompt-study.md) saw regressions on some model families. The [parallel research experiment](research-quality.md) found higher cost and mixed quality. Those observations remain part of the product assessment.

The release keeps the existing general instruction. The residual projector disagreement does not warrant a special-purpose prompt. Further work should distinguish a hypothesis, a controlled observation and the action justified by it on new tasks with room for improvement.

See [the frozen rubric](../tests/client-trial/rubric.json), [per-anchor ratings](../tests/client-trial/ratings.json) and [offline reproduction](../tests/client-trial/README.md). The public material excludes both web conversation text and private accounts. It permits checking the arithmetic and the task witnesses, without an independent regrade from the original answers.
