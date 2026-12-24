# Should long reports include a midpoint excerpt?

**Keep the current two excerpts for this change.** All four alternatives recovered the six previously lost middle corrections in the original examples. On a fresh frozen comparison, none satisfied both the random-position retention target and the constraint on estimated input. No incremental application patch is proposed.

## Design

The [protocol](plan.md), [generator](corpus.cjs), [candidate rules](policies.cjs), and [scoring script](evaluate.cjs) were [frozen](frozen.sha256) before scoring at 14:16:39 UTC on 24 December 2026. The prior six example reports were excluded. The generator uses seed 2538397989 and emits English, Chinese and Japanese prose and structured records at six lengths from 4,097 through 32,768 UTF-8 bytes. It measures a whole fact including the value, units and source label. These are transport checks. They do not establish the quality or billing of any model.

Each policy respects the 4,096-byte cap, including explicit omission text for split excerpts. Cuts move inward to complete UTF-8 code points. The old prefix is shown as a reference. A is the already delivered change. B and C each use two 19-byte inline gaps and sample the byte midpoint. D reserves 16 bytes, then falls back to A unless the projected text saves at least two SDK estimate units after nested JSON escaping. E tries C with the same guard, then D. No candidate treats a string in an untrusted report as an instruction or adds it to the source list.

## Paired results

| Rule | Start, center and end together / 180 | Random complete fact / 3,600 | Random gained / lost vs A | Near edge / 360 | Dense center / 180 | Higher estimate / 4,320 | Largest increase |
|---|---:|---:|---:|---:|---:|---:|---:|
| P · Prefix | 30 | 2,074 | 586 / 518 | 241 | 30 | 2,993 | +222 |
| A · 2,033 / 2,034 | 20 | 2,006 | — | 267 | 19 | 0 | 0 |
| B · 1,353 / 1,352 / 1,353 | 180 | 1,992 | 382 / 396 | 119 | 180 | 484 | +233 |
| C · 1,773 / 512 / 1,773 | 180 | 1,944 | 189 / 251 | 145 | 180 | 616 | +184 |
| D · 1,773 / 496 / 1,773 with guard | 166 | 1,913 | 162 / 255 | 141 | 30 | 0 | 0 |
| E · Guarded C then D | 166 | 1,918 | 164 / 252 | 142 | 30 | 0 | 0 |

The anchored and dense-center columns count reports preserving all three facts. All split policies kept the first and last facts in all 360 such reports. The random column uses one uniformly placed fact per report. The edge test deliberately stresses facts starting 1,550–2,150 bytes from an end. It measures exposure to the new cuts and should not be averaged into the random sample.

* B lost only 0.39 percentage points on uniformly distributed facts, but the budget constraint failed in 484 requests. Its largest increase occurred in a mixed-script middle with many escaped characters. A fixed byte cap cannot guarantee a fixed token count.
* C lost 1.72 points and cost more in 616 requests. D and E avoided every estimated increase, but lost 2.58 and 2.44 points overall, exceeding the preselected two-point tolerance. D lost 35 English, 25 Chinese and 33 Japanese facts across 1,200 placements per language. E lost 34, 23 and 31 respectively.
* Opening a second gap can break another complete clause. D lost 32 of 600 random facts relative to A at 4,097 bytes and four of 600 at 32,768 bytes. Both guarded rules fell back to A in 334 reports, including 150 of the 180 dense-center probes.
* A can still suppress the only correction when it occurs in the omitted section. The extra midpoint sample protects one more position and shifts the blind spots. The synthetic proportions do not tell us which positions carry the decisive facts in real tasks.

## Verification

The [offline native check](sdk-check.cjs) checked all 25,920 policy outputs through 21,266 in-memory synthesis requests, reusing identical projections only within a report. Rule A received each raw report through the 1.3.1 development coordinator. Other rules supplied their simulated excerpt to that same coordinator. The full OpenAI-format user message had to match, including the original question and local citation list. All retention counts and SDK estimate differences matched. No candidate requires a new provider call. No live provider, device or real user content was involved.


From the repository root, run `bash tests/research-excerpts/run.sh` for the offline comparison. Add `--native` to compile the shared coordinator with a local C++17 toolchain and verify actual provider projections. The script uses a temporary directory. It compares the recomputed [aggregate counts](totals.json) and the digest of all generated rows with the published record. The [six original examples](previous-six.cjs) are supplementary.

The [earlier comparison](../../docs/shared-research-merge.md) explains why these checks include corrections away from the start and end. The estimate is a local input-size model. It cannot establish vendor token billing or answer quality.
