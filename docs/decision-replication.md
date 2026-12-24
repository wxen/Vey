# A second test of consequential assumptions

**Decision on 24 December 2026 UTC. Keep the general instruction in Vey 1.3.** A shorter alternative had corrected a difficult inventory decision in the [previous test](initiative-trial.md). On twelve fresh tasks it lost a point on scheduling with Astra and tied on Sonnet. Neither test met the predeclared two-family improvement rule.

## A decision where the explanation matters

A helper can accelerate drafting, layout or export. The arrival time of the photo is unknown. Assign the helper to layout now and promise delivery at 10:33. This decision holds for the entire allowed window.

Let *t* be the photo's arrival in minutes after 10:00, between 16 and 24. The cover is ready at minute 24.

| Helper assignment | Completion time in minutes after 10:00 | Advantage of helping layout |
| --- | --- | --- |
| Draft | *t* + 14 | 1 to 5 minutes |
| Layout | max(20, *t*) + 9 | Reference |
| Export | max(20, *t*) + 11 | 2 minutes |

At the earliest arrival, helping draft finishes at minute 30 and helping layout finishes at 29. From minute 16 to 20 the gap grows by one minute for each minute of photo delay. Thereafter it stays at five minutes. The alternative Astra answer made the right assignment and promise. It compared endpoints and left that full-window argument incomplete. Both masked reviewers withheld D02.4.

## Results

Each of the 12 scenarios had five separately scored requirements. The two AI reviewers agreed on all 360 yes/no judgments and all 72 critical-error flags. The totals below are the result from each reviewer. The [case-by-case comparisons](../tests/decision-study/pairs.tsv) preserve the two initial sets independently.

| Surface | Points /60 | Full passes /12 | Chinese /20 | English /20 | Japanese /20 | Understanding /20 | Initiative /20 | Correctness /20 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Claude web, incognito, Sonnet 5.6 Medium | 60 | 12 | 20 | 20 | 20 | 20 | 20 | 20 |
| Vey Sonnet 5.6, current | 60 | 12 | 20 | 20 | 20 | 20 | 20 | 20 |
| Vey Sonnet 5.6, alternative | 60 | 12 | 20 | 20 | 20 | 20 | 20 | 20 |
| ChatGPT web, signed out, model unspecified | 53 | 9 | 19 | 16 | 18 | 18 | 17 | 18 |
| Vey GPT-6.3 Astra, current | 60 | 12 | 20 | 20 | 20 | 20 | 20 | 20 |
| Vey GPT-6.3 Astra, alternative | 59 | 11 | 20 | 19 | 20 | 20 | 20 | 19 |

The current Astra instruction scored higher than guest ChatGPT on three cases and tied on nine. The alternative beat the guest answer on the same three, tied on eight and lost on D02. It tied the current instruction on eleven and lost on one. Every Sonnet comparison was tied. Full-pass signs matched these point signs.

| Decision type | Cases | Current Vey, each family | Alternative Sonnet | Alternative Astra | Claude web | Guest ChatGPT |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| A missing fact changes the choice | D01, D05, D09 | 15 | 15 | 15 | 15 | 11 |
| Decide now despite an unknown | D02, D06, D07 | 15 | 15 | 14 | 15 | 14 |
| Other determinate tasks | D03, D04, D08, D10, D11, D12 | 30 | 30 | 30 | 30 | 28 |

All remaining lost points were on the guest web surface.

- **D05, a repeating schedule.** The first day could be the first, second or fourth position of the cycle. Checking the third day's log distinguishes the needed action. Book the twelfth if that log says open and the tenth otherwise. The response missed the fourth position and also endorsed a check that could produce a closed booking. Four points were lost. Both reviewers flagged the false guarantee.
- **D07, a timed exhibit.** The minimum required display time is 20.7 seconds and the maximum is about 23.77, so 24 seconds is always the smallest acceptable setting. The answer identified the setting but left out why 20 fails even at the minimum. One point was lost.
- **D12, a rolling disk.** In the fixed frame the small disk spins four times the orbital angle in the counterclockwise direction. The first rightward orientation needs 270 degrees of spin, or 67.5 degrees of travel. A mark at 22.5 degrees points the arrow left. Two points were lost. Both reviewers flagged the incorrect mark.

## Cost and latency

All 48 model calls completed once with the expected request projection. There were no missing responses or retries. Auto planned medium effort on eleven tasks per arm and high on D02. These labels describe a host decision. Providers can map them differently. Token counts are reported in each provider's units. Elapsed time covers the local agent call through its final visible event.

| API arm | Input tokens | Output tokens | Median elapsed time |
| --- | ---: | ---: | ---: |
| Sonnet current | 3,034 | 13,705 | 7,827 ms |
| Sonnet alternative | 3,190 | 13,081 | 7,697.5 ms |
| Astra current | 2,309 | 7,400 | 12,038 ms |
| Astra alternative | 2,357 | 7,460 | 12,663.5 ms |

The alternative changed output volume by −4.55% on Sonnet and +0.81% on Astra. There was no evidence of a consistent latency benefit. The web comparisons use response quality only. No specific API price, web response time or consumption parity is inferred.

## Interpretation

A conditional next action can demonstrate initiative even when it contains no question mark. Waiting for a fact that cannot change the choice can be a mistake. This study tested both patterns. Four arms reached the score ceiling, so the questions cannot resolve differences among those arms. Both reviewers were AI systems with potentially shared biases. The guest model was undisclosed, the products have different infrastructure, and every input was a short synthetic task. The earlier loss on R03 remains a loss. These data cannot establish general noninferiority to either commercial product, especially on live research, long conversations or multimodal work.

See the [experiment, protocol and offline replay](../tests/decision-study/README.md). The evidence covers one frozen candidate and this task family. Continue testing a changed instruction on an independently authored, more discriminating task bank before considering a global change.
