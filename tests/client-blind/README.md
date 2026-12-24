# Twelve-case client trial

The [study report](../../docs/initiative-trial.md) explains the six conditions and the decision to retain the general instruction. The API host used the public inputs at [f968177](https://github.com/wxen/Vey/tree/f968177316fa3ebdfea1af9f0fac7daaa598f567), a development snapshot. The published account-free records exclude transcripts, URLs for individual conversations, credentials, activity data and raw reviewer explanations.

## Verify offline

Use Python 3.10 or later from the Vey root. No model or service is required.

```sh
python3 -IB tests/client-blind/design/verify.py
python3 -IB tests/client-blind/score.py
```

The first command rechecks the task structure and independently enumerates numerical witnesses. The second checks both manifests, all turn assignments, 720 point decisions, usage counts and the output tables. The [raw votes and usage](ratings.json) store each anchor as the pair of binary values for J1 and J2. The [case table](pairs.tsv) includes both readers and both endpoints. [Summary](summary.json) lists win, tie and loss counts in that order. Per-arm pairs for each grader contain total points followed by number of complete passes. The by-turn arrays give initial points followed by correction points.

The operator froze [the conditions](conditions.md) and [a single alternative paragraph](candidate.txt) before sampling. A different author froze the [protocol](design/PROTOCOL.md), [cases](design/cases.json), [first ratings](design/ratings-turn1.json) and [later ratings](design/ratings-turn2.json). The TSVs inside design are unused registration templates. The completed pair table is in this directory.

The first-turn question and the previous visible answer remained part of the actual thread for a correction. The reviewers received the second-turn packets only after the first scores were locked. The original rating hashes are preservation records. They cannot independently prove a subjective grade without the complete answers. Differences in language, UI, routing, remote model revisions, sampling and visible mathematics affect interpretation. A future experiment should use fresh questions.

[Reconstruct the inputs](replay/README.md) from two source revisions on a Mac. The public first-turn path tests 48 requests. The additional 12 corrections use private stdin records and are represented here by bounded aggregate results.
