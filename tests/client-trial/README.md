# Client comparison fixtures

Read [the comparison](../../docs/paired-clients.md) and the [frozen protocol](protocol.md). The inputs, rubric, enumerator and its reference output were fixed before the run. The hash of the manifest itself was recorded separately as `0659a3ae6993c6abb743a6d90da99ce6917f8b8f163eee607d7efc9ac74a6ae4`. Additional measurements and the local scorer are separate from this manifest.

Run from this directory with Python 3.10+ and a SHA-256 utility. These commands do not contact a model.

```sh
shasum -a 256 -c manifest.sha256
python3 -B verify.py | cmp - verification.json
python3 -B score.py | cmp - summary.txt
```

[ratings.json](ratings.json) contains both reviewers' point decisions, an adjudication only for the disagreements, observed turn counts, missing-data reasons and Vey provider counters when reported. The labels in this file were associated with products after review. Original answer texts, operator details and conversation links are excluded. This checks the published judgments and arithmetic. It cannot recover another client's internal deployment or reproduce a historical stochastic answer.

For a future comparison, freeze a new holdout before testing a prompt change. Keep the same input facts across surfaces, preserve first responses, report missing data and record the actual model label and effort.
