# Attribution in research answers

**Keep the current instruction.** Three complete comparisons were available, all on previously seen tasks. Both instructions scored 18 of 18. The proposed instruction reduced references to unseen analysis reports by one answer. The study stopped before reaching any of the four new cases. The frozen rule requires all four new pairs and at least eight pairs in total.

This is a follow-up to the [six-task comparison](../research-schedules/README.md). It addresses a specific question. Can the final answer explain discrepancies in the original records without reciting advice from drafts the user never saw?

## Matched inputs

On 24 December 2026 UTC, the Apple host at `ddd79b9` prepared three independent analysis calls per fictional question. As in the earlier controlled experiment, each worker used DeepSeek Flash with thinking disabled and a 2,048-token ceiling. Source tags guaranteed the same original exhibits. The host fitted the three completed reports once for each pair. The final calls used high effort with a 16,384-token ceiling. Replacing the [proposed paragraph](new.txt) with the [current paragraph](old.txt) had to restore the exact original user message. The system instruction, full ordered sources and fitted reports remained identical. Odd cases put the current instruction first. Even cases reversed that order.

Two independent AI reviewers received masked, separately shuffled answer pairs and the original six binary [criteria](../research-schedules/design/README.md). Each reviewer scored every criterion and checked three distinct concerns. Both reviewers agreed on 36 of 36 content decisions and 18 of 18 flags. An unsolicited reference to an intermediary report can be distracting even when the report is quoted accurately. It does not by itself establish a fabricated fact.

| Complete pairs only | Current | Proposed |
| --- | ---: | ---: |
| Content points | 18/18 | 18/18 |
| Unsupported external facts | 0/3 | 0/3 |
| Answers referring to hidden intermediate reports | 2/3 | 1/3 |
| Missed material conflicts in original sources | 0/3 | 0/3 |
| Measured final output tokens | 14,871 | 14,150 |

Neither answer on P01 referred to internal reports. Both on P03 did. Only the current instruction did so on P04. P03 and P04 used shortened reports in both arms. None of these comparisons establishes a general advantage. Further wording trials on these cases are excluded by the [protocol](protocol.md).

## Missing results

| Task | Observed outcome |
| --- | --- |
| P01 | Complete pair |
| P02 | All three workers returned no HTTP status. No synthesis was attempted. |
| P03 | Complete pair |
| P04 | Complete pair |
| P05 | Three completed workers. The first synthesis timed out. The second was never sent. |
| P06–P10 | Unattempted under the two-failure stop rule |

The driver paused at P02 on missing HTTP responses. After a successful service-list check, it continued at P03 with the original request projections, counters and failure count. No started task was retried. P05 triggered the second stop. Neither failure produced a model finish reason. The four unknown usages remain blank. Eighteen completed calls accounted for 71,663 measured tokens across 22 attempts. The separate list check and 50 offline projections are excluded. Missing responses may still incur charges. There is no estimate of their cost.

## Verification

From the Vey root, run `python3 -IB tests/research-attribution/verify.py`. This checks the [case order](cases.tsv), [request digests and timing](requests.tsv), [masked reviewer decisions](ratings.tsv), the original input manifest, missing usage, and the minimum sample rule. The [record](record.json) includes local input and reviewer digests. The four unattempted holdouts remain sealed. Their digest preserves the assignment.

The public record contains aggregate measurements and per-item scores. Response bodies, worker reports, credentials and private service settings are excluded. The offline verifier can recompute the results from the exported rows. It cannot authenticate a provider response, reconstruct the text or independently re-grade it.
