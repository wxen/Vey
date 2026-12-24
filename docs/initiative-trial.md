# When does a new instruction improve a decision?

**Decision on 24 December 2026 UTC. Keep Vey's current general instruction.** One alternative corrected a single difficult inventory problem with GPT-6.3 Astra. The Sonnet answers already reached the maximum score on every case. The preregistered rule required an improvement in both API families. Changing the default would have rested on one extra correct response.

## What we observed

Twelve original problems included four Chinese, four English and four Japanese cases. Three required a later correction in the same conversation. All six arms provided all 15 responses, for 90 observed answers. Each case had five binary criteria and counted once. Two AI reviewers working separately agreed on all 306 first-turn decisions and 54 follow-up decisions. Both grades were locked before the arm labels were restored. Neither required a tie-break. Each reviewer produced the following results.

| Family and condition | Points | Fully correct | Chinese /20 | English /20 | Japanese /20 | Initial /51 | Correction /9 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Claude web, incognito, Sonnet 5.6 Medium | 60/60 | 12/12 | 20 | 20 | 20 | 51 | 9 |
| Vey, Sonnet 5.6, current | 60/60 | 12/12 | 20 | 20 | 20 | 51 | 9 |
| Vey, Sonnet 5.6, alternative | 60/60 | 12/12 | 20 | 20 | 20 | 51 | 9 |
| ChatGPT web, signed out, model unspecified | 46/60 | 6/12 | 20 | 12 | 14 | 42 | 4 |
| Vey, GPT-6.3 Astra, current | 56/60 | 11/12 | 20 | 20 | 16 | 47 | 9 |
| Vey, GPT-6.3 Astra, alternative | 60/60 | 12/12 | 20 | 20 | 20 | 51 | 9 |

An anchor measures a concrete part of an answer, for example a feasible allocation and a proof that no larger commitment is safe. The [frozen cases](../tests/client-blind/design/cases.json) include realistic ambiguity, cost choices and corrections. Neither length nor a literal question mark earned points by itself.

| Left side relative to right side | Higher / equal / lower points | More / equal / fewer complete passes | Cases with lower points |
| --- | ---: | ---: | --- |
| Vey Sonnet relative to Claude | 0 / 12 / 0 | 0 / 12 / 0 | None |
| Alternative Sonnet relative to current | 0 / 12 / 0 | 0 / 12 / 0 | None |
| Alternative Sonnet relative to Claude | 0 / 12 / 0 | 0 / 12 / 0 | None |
| Vey Astra relative to guest ChatGPT | 5 / 6 / 1 | 5 / 7 / 0 | R03 |
| Alternative Astra relative to current | 1 / 11 / 0 | 1 / 11 / 0 | None |
| Alternative Astra relative to guest ChatGPT | 6 / 6 / 0 | 6 / 6 / 0 | None |

The [complete paired table](../tests/client-blind/pairs.tsv) provides each rater's two scores and two complete-pass indicators for every matched case. It includes both gained and lost anchor IDs, including ties. U is the web product, V the current Vey instruction and F the proposed replacement. There were no missing turns or unmatched cases.

## The case that lost a point

R03 asks which of three boxes to recount. One of four reported totals must be wrong. The [independent enumerator](../tests/client-blind/design/verify.py) finds four feasible tuples for A, B and C. Delivery requires at least 10 from A and 12 from C.

| A | B | C | Delivery possible |
| ---: | ---: | ---: | --- |
| 9 | 9 | 13 | No |
| 10 | 8 | 12 | Yes |
| 11 | 7 | 13 | Yes |
| 11 | 9 | 11 | No |

**Recount B.** Deliver if the count is 7 or 8. With 9, decline. Counting A can leave an ambiguous reading of 11. Counting C can leave an ambiguous reading of 13.

The current Vey Astra answer got one point and guest ChatGPT got two. Both made errors in their case analysis. The alternative got all five. The practical test is to group feasible inventories by the number on the proposed box. A count guarantees a correct decision only when every feasible inventory in the same group leads to the same answer. That extra comparison would have prevented a misleading promise to the customer.

The other point differences on the GPT side involved a cutting layout and a revised purchase order (R02), tight bounds on how many scores improved (R05), the value of inspecting the order size (R08), a corrected channel assignment (R09) and the difference between a complete archive and immediate captions (R11).

## Request cost and timing

The regular Apple agent constructed the API calls from temporary chats without stored memories, tools, research or fallback. The prepared depth was medium on 14 inputs and high on one, identical between instructions. These elapsed times include real streaming and service variability. They do not establish a speed difference between products. The web clients may use other tools, routing, deployments and budgets.

| API arm | Input | Output | Reported cached input | Median per turn |
| --- | ---: | ---: | ---: | ---: |
| Sonnet, current | 4,960 | 17,799 | 0 | 9.098 s |
| Sonnet, alternative | 5,010 | 17,154 | 0 | 8.420 s |
| Astra, current | 3,895 | 11,976 | 0 | 14.606 s |
| Astra, alternative | 3,969 | 11,037 | 0 | 14.960 s |

## Evidence and limits

The [operator conditions](../tests/client-blind/conditions.md) and [one candidate paragraph](../tests/client-blind/candidate.txt) were locked at 07:51:47 UTC. A separate author locked the [protocol and task witnesses](../tests/client-blind/design/PROTOCOL.md) at 08:05:46. The API batch ran from 08:06:41 to 08:19:08. It alternated order by question and provider. Each web task began in a fresh conversation. Web replies came from the rendered answer, omitting progress and model-internal state. Visually rendered math can acquire line breaks when collected. Some stylistic or formatting differences can make a product recognizable to a reviewer.

The trial host used the exact source inputs from [development revision f968177](https://github.com/wxen/Vey/tree/f968177316fa3ebdfea1af9f0fac7daaa598f567). Vey requested Sonnet 5.6 through a compatible Messages gateway and Astra through Responses. The reported web labels and requested API identifiers do not independently establish the underlying model. No guest-model identity or equivalent subscription tier could be verified.

An additional [offline replay](../tests/client-blind/replay/README.md) built this revision and [the 1.2.0 application revision](https://github.com/wxen/Vey/tree/fa171aef27452592b51b5e57b9eb3eba658f531d) independently. All 60 reconstructed API inputs on both builds matched the earlier system-prompt fingerprints, level choices and token estimates. The two builds also produced matching provider request bodies. The replay used the synthetic questions and, for follow-ups, the prior visible output. Comparing reconstructed bodies does not recover a historical transmission or rerun model inference.

This set shows a ceiling for Sonnet. The two AI graders can share biases and the question design can miss other kinds of failure. Twelve deliberately selected cases and a single sample per arm cannot establish statistical non-inferiority or a general advantage. The [earlier masked comparison](paired-clients.md), [equal-evidence prompt study](prompt-study.md) and [parallel research results](research-quality.md) show other limitations. We retain the R03 loss alongside the more favorable totals. [Offline verification](../tests/client-blind/README.md) checks scores and witnesses without publishing private accounts or client transcripts.
