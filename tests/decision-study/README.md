# Decision study

[Results and every lost point](../../docs/decision-replication.md) · [Frozen questions](design/cases.json) · [Criteria](design/key.json) · [Evidence and limits](design/README.md)

The execution plan and the [unchanged alternative](candidate.txt) were fixed separately from the independently written task bank. The original [collection plan](conditions.md) and [timestamp](conditions.timestamp) are retained with their digests. Before any model call, the offline schedule preflight found that a draft scheduler reversed order every two cases. The scheduler was corrected to alternate on each case as planned. All 48 request projections were identical across the two offline orderings. Only the [corrected schedule](schedule.json) was used for collection.

All tasks started in separate conversations. Each API prompt used the [Vey 1.3 host](https://github.com/wxen/Vey/tree/ddd79b9bb2ec4721a819e7f8dafef0a902b90009) in temporary mode with optional sources, tools and automatic fallback disabled. Only the base paragraph varied. The two other surfaces were signed-out ChatGPT and Claude in incognito mode. Only the visible answer was collected. For rendered formulas, the displayed expression was represented once using its associated TeX representation to avoid double-counting the visual and accessible copies. The reviewers saw shuffled anonymous labels and substantive answer text. They did not receive the source mapping, token counts or timings. Both rating files were locked and compared before restoring the labels. There was no disagreement requiring a third review.

## Reproduce the tables

Run from the Vey repository root with Python 3.10 or newer. The bundled verifier checks the frozen question bank, arithmetic, enumeration, execution order and rating inventory. No account is needed.

```sh
python3 -IB tests/decision-study/design/verify.py
python3 -IB tests/decision-study/score.py
```

[Observations](observations.json) contains per-arm, per-task anonymized five-bit ratings in criterion order, critical flags, opaque reply IDs, endpoint-reported usage and timing where available, and the API projections. [Summary](summary.json) includes both judges and each decision stratum. [Pairs](pairs.tsv) gives the signed differences and gained and lost anchors for each reviewer. WDL means higher, equal and lower scores relative to the right-hand arm. One hundred and forty-four comparison rows reuse the same twelve tasks. They are dependent observations.

## Check request construction

On a Mac with Xcode and SQLite, use the same source revision with this test directory available. The script compiles the current and alternative C++ instructions, uses the real Swift preparation code, denies network access for the probes and checks all 48 system, input, depth and model fingerprints. Only the temporary C++ copy receives the substitution.

```sh
bash tests/decision-study/replay.sh
```

The projections exclude credentials, network headers, provider-side routing, private reasoning and any prior user data. The public files contain the scoring decisions and numerical witnesses. They omit the raw client transcripts and browser sessions. Replay verifies local input construction and arithmetic. It cannot regenerate a historical answer or independently validate a reviewer's interpretation of its wording.
