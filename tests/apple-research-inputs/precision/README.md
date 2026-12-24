# When a shared heading looks like a subject

On the 33 held-out synthetic questions, the pending second pass added ten useful sources and 23 unrelated ones to the original research inputs. The [small guard](guard.patch) added nine useful sources and five unrelated ones. It preserved every useful source returned by the original host. The guard improves precision over the pending implementation but still admits ambiguous text.

This is a local Apple host test of SQLite retrieval and research input assembly. No worker, model, account, device, user notebook or remote source was used. The cases deliberately stress ambiguous words under keyword pressure. They do not estimate production error rates.

## Inputs and measurements

The [protocol](protocol.md), [development generator](cases.py) and [host probe](Probe.swift) were fixed before inspecting the first measurements. The [holdout generator](holdout.py) was frozen separately after drafting the guard. The final patch was locked before the holdout ran. One author wrote both sets with knowledge of the pending implementation. Related language variants are correlated. The [manifest](manifest.json) pins source and fixture digests.

Each arm uses the same public source files at the pinned commit. Only History.swift differs. The baseline is the original implementation. The candidate is the public preflight's two-pass fragment. The guarded variant applies the included patch to that candidate. A temporary observer on the store records scanned rows, response bytes and number of hints per request. There is no instrumentation in the historical host checks.

The probe creates a new SQLite database per case. It calls the actual topic, matching, passage selection and fitting code with a 24,576 input estimate. It records zero-based document indices before and after fitting. A gold index denotes a useful document, so faithful copies can both count. An exact result contains every gold document and no other document. See [observations](observations.json) for the complete rankings, timings and per-request measurements.

| Set | Version | Useful fitted | Extra candidates | Extra fitted | Exact fitted sets | Second reads |
|---|---|---:|---:|---:|---:|---:|
| Development | Original | 85/105 | 0 | 0 | 26/43 | 0 |
| Development | Candidate | 104/105 | 48 | 44 | 15/43 | 40 |
| Development | Guarded | 103/105 | 9 | 7 | 36/43 | 18 |
| Holdout | Original | 63/74 | 1 | 1 | 21/33 | 0 |
| Holdout | Candidate | 73/74 | 25 | 24 | 13/33 | 28 |
| Holdout | Guarded | 72/74 | 7 | 6 | 25/33 | 13 |

All three arms had zero blocked documents, and both supplements preserved original candidate order. The 402 historical outputs matched the original after removing timings. All 42 existing document cases matched the candidate exactly after removing timings, including evidence packaging. The guarded version retained 57/60 useful documents on the existing 24 cases, 27/27 on the other twelve and 31/31 on the six earlier diagnostics.

## What changed

- Normalize the first excerpts to lowercase letters. Require at least one excerpt whose wording is outside the longest normalized excerpt. Renumbering a revision, changing whitespace or appending a footer alone does not count as independent evidence.
- When every initial body uses a name as a section heading, try another possible subject. This recognizes punctuation, Markdown headings and line breaks without a vocabulary of common project names.
- Include accented Latin letters and combining marks in Latin boundaries. Keep the existing katakana behavior.
- Discard a widened response with more than eight records. It is too broad to fit as research passages. Initial results, access checks, ordinary memories and existing request caps are unchanged. This filter runs after the second read.

The developmental template group fell from 29 to four extra fitted documents. The duplicate group fell from ten to zero. On the holdout, template extras fell from 15 to three and duplicate extras from six to one. Four ordinary short questions were unchanged.

## Remaining errors

The holdout still admitted unrelated material from an inline version label (`en-common`), a routine status word (`en-filler`), two meanings of Phoenix (`en-alias`), copies with different footer text (`en-edited-footer`) and a longer Han expression (`zh-affix`). An ordinary initial hit already admitted the unrelated heading in `zh-directory`. A sentence opener also brought an unrelated candidate into `en-common-word`, which passage selection removed.

Compared with the candidate, the guard missed one extra fact under a genuine heading in `en-real-heading` and one supported only by numerical changes in `en-number-only`. It recovered a fact by looking past a generic heading in `en-multiple`. Development misses were a genuine heading and a lone initial source. Its seven fitted extras were two status notes, two uses of a quoted directive, an unrelated Willow sense and longer expressions containing the two Han names. Two opener matches reached only the candidate list.

## Cost

Milliseconds below are first matching call on a freshly populated database / median of five repeated calls. The process and OS caches can already be warm. Insertion, model input fitting and worker execution are outside the measurement. Timings are observations on one arm64 Mac using Swift 6.4.2, serial compilation, Swift whole-module compilation with the public helper's default optimization, and C++ at O1.

| Workload | Original | Candidate | Guarded |
|---|---:|---:|---:|
| Holdout median | 0.109 / 0.087 | 0.241 / 0.186 | 0.491 / 0.420 |
| 512 sparse | 1.20 / 1.16 | 2.38 / 2.18 | 2.62 / 2.52 |
| 512 shared heading | 1.19 / 1.05 | 2.52 / 2.34 | 1.54 / 1.33 |
| 4,096 sparse | 8.13 / 8.03 | 16.90 / 16.76 | 16.60 / 16.52 |
| 4,096 shared heading | 8.45 / 8.44 | 17.31 / 17.04 | 8.60 / 8.89 |
| 4,096 frequent project | 8.40 / 7.99 | 16.80 / 15.98 | 16.84 / 16.54 |
| 4,096 mixed vocabulary | 8.29 / 8.35 | 8.70 / 7.95 | 8.53 / 8.06 |
| 8,193 scan cap | 18.23 / 17.63 | 17.59 / 16.51 | 17.26 / 16.52 |
| Three large records | 21.08 / 20.75 | 40.93 / 37.05 | 41.37 / 38.78 |

For sparse notebooks, both supplements recovered the third useful document. In the heading load, every sixteenth index has the same header. The guard avoided the second scan and kept two useful documents. The candidate filled all eight passages, six of them irrelevant. The frequent-project load still incurred two scans and the guard dropped a useful third document along with the unrelated weather notes. The mixed vocabulary workload already had unrelated initial matches, and all versions missed the third document. No version supplemented the saturated scan or memory control. The large-record supplement reached the response cap and returned 1,470,281 bytes twice before discarding the expansion. Repeated calls with the extra checks cost more on small notebooks.

## Separate Han boundary diagnostic

The [lexical probe](Han.swift) is exploratory and excluded from the guard. It tests eligible document and literal pairs of quoted Han-only subjects in the four synthetic sets and six earlier diagnostics, plus [15 separately authored pairs](han-pairs.json). On this Mac, Foundation word boundaries preserved 75/75 useful notebook occurrences and 15/15 positive pairs. They rejected two of the three residual affix errors. Also requiring the regular expression Unicode boundary rejected the third. The combined rules still accepted 12/16 irrelevant notebook occurrences and 7/15 negative pairs. Several negatives deliberately use the exact same word in another sense. See [results](han-results.json).

A blanket ban on adjacent Han characters would suppress normal prose. A future experiment could check the boundaries of supplemental Han spans, keep primary candidates untouched and test language and OS variation before enabling a tokenizer. The present probe does not measure the cost, behavior on other OS versions or the end-to-end effect of that alternative.

## Reproduction

Run the standard-library archive checker from this directory using Python 3.10 or newer.

```sh
python3 -B score.py
```

For an offline native replay, supply a repository with the pinned local Git object, the public preflight helpers in `tests/apple-research-inputs` and the six original fixed inputs in `tests/research-schedules/design`. Use macOS with Xcode, command line tools and SQLite. The output paths must be new directories.

```sh
python3 -B audit.py "$NEW_OUTPUT" --repo "$REPO"
python3 -B han.py "$REPO" "$NEW_HAN_OUTPUT"
```

Two clean runs agreed on every non-timing field. The main replay builds serially in a temporary directory, checks the pinned source bytes, runs the three arms, removes temporary builds and compares all non-timing observations with the archive. The optional Han probe can differ by platform. It writes a standalone report for review. Neither command needs a live application database or network access.
