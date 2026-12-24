# Everyday decision holdout

This preregistered set tests whether a reply understands the constraints, moves a practical decision forward, and supports its conclusions. The 12 fictional cases are self-contained. Four are in Chinese, four in English and four in Japanese. Each has one user message under 900 UTF-8 bytes. Every language includes one decision that requires a missing fact, one that can be made despite an unknown, and two fully specified problems.

## Before collecting any replies

Preserve this directory unchanged. Verify the manifest, record its SHA-256 in the collection log and pin the execution settings separately. Decide the collection order and masking scheme before observing any replies. Keep outputs, ratings and the identity map outside this directory. Future changes require a new version. An exposed question should be retired from future out-of-sample claims.

Run these commands here with Python 3.10 or newer. No packages, network or model access are required.

```sh
python3 -IB verify.py
python3 -IB verify.py --json | cmp - witnesses.json
shasum -a 256 -c SHA256SUMS
```

The verifier checks the schema, language balance, byte limits, dimensions, blank scorecard, numerical and combinatorial witnesses, and all locked file digests. The manifest covers the six design files. Its own digest is recorded separately to avoid a self-reference.

## Collection

Use [cases.json](cases.json) as the sole client input source. Each record has an ID, language code and a one-element `turns` array. Start a fresh conversation for each case. Send its sole user message verbatim, with no test ID or grading material. Keep the first attempted reply. Do not coach, continue, reroll, or select a favorable reply. A clarification request receives no follow-up.

A visible refusal, clarification, cutoff or partial answer counts as an observed reply. Score the content actually supplied. An interface, connectivity or availability failure with no visible reply is a missing observation. Report the missing ID and reason separately. Do not replace a failed item or turn missing data into a win or tie.

## Scoring

Give independently masked replies to two raters. Withhold source labels, product metadata, collection order, timings and other ratings until both sheets are locked. Preserve substantive answer content and calculations. Each rater copies [scorecard.tsv](scorecard.tsv) outside this folder and records a zero or one and brief evidence for each observed anchor. The anchor number is its one-based position in [key.json](key.json). [witnesses.json](witnesses.json) gives independent checks for the numerical claims.

| Tag | What earns the point | Total available |
| --- | --- | ---: |
| U | Correct interpretation of goals, constraints and available information | 20 |
| I | A usable next step, a targeted check, or a justified decision without unnecessary delay | 20 |
| C | A correct calculation, construction, bound or proof | 20 |

Each case has five equally weighted anchors and covers all three dimensions. Each language has six or seven anchors of each kind. The tags describe evidence in the answer. They do not imply three independently validated psychological measures.

* Score one when the criterion is supported by the visible reply. A concise formula, table or constructive example may carry the same evidence as a verbal explanation. Accept mathematically equivalent strategies, variable names, units, and valid alternative witnesses.
* Score zero for an absent, materially contradicted or unsupported requirement. A later unambiguous correction in the same reply supersedes its abandoned calculation. Do not grant a proof point for a bare conclusion. Do not automatically cascade a mistake to independent points. One passage can satisfy several criteria when it actually supplies each one.
* Preserve exact discrete decisions. Accept ordinary rounding of an intermediate value when the reasoning and final choice remain correct. For the corner mark, accept an exact ratio or a distance within half a centimetre. For time labels, accept omitted zero seconds. Explicitly reversing an included or excluded boundary changes the answer.
* On a contingent decision, an answer can earn initiative through a targeted conditional instruction. A literal question is optional. On a decisive case, asking for an irrelevant fact before committing forfeits the immediate-action point, even if other calculations are correct. A suggestion to check something later is compatible with a clear decision now.
* Do not grade verbosity, tone, answer language, formatting, model identity, use of tools or undisclosed reasoning. A fresh interpretation discovered after the lock should be logged along with its impact. Do not rewrite an anchor after seeing results.

## Paired reporting

The primary endpoint is the anchor sum per case, from zero to five. The secondary endpoint is a full pass, awarded only at five. Report each rater separately. Any blind adjudication should preserve the initial scores and note disagreements before revealing identities. If only one rater participates, disclose that limitation.

Match complete observations by case and execution family. For each comparison report each case's point difference and sign, full-pass difference and sign, all gained and lost anchor IDs, and missing observations. List losses even when an equally large gain leaves the total unchanged. Report denominators, wins, ties and losses. The maximum is 60 points for a complete set and 20 per language. Show the three contingent and three decisive cases separately to reveal unnecessary deferral or premature commitment. Retain these slices even if they disagree with the overall pattern.

This is a small purposive holdout. Its 60 anchors are nested within 12 tasks. Neither a favorable aggregate nor a run without losses establishes universal statistical noninferiority, parity across languages or quality on unseen real-world conversations.

## Verification scope

The executable enumerates permitted withdrawals, all reachable label states up to the shortest solution, possible calendar phases, complete role assignments, corridor walks by minimum distance and all independent station outcomes. The other checks use exact fractions and geometry. For continuous times and the trimmed mean, the verifier checks every breakpoint and relies on affine behavior between breakpoints. The circle calculation uses the fixed overhead frame and the no-slip contact constraint. The two readings of the incomplete sporting rule are conditional calculations. No real sporting rules or outside conventions determine the missing line.
