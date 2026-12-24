# Natural-language document preflight

## Decision after testing common headings

A [separate precision check](precision/README.md) found substantial false matches in notebooks with shared headings, revisions or ambiguous names. The original two-pass result below is a diagnostic. Even the guarded version selected unrelated records on the 33-case holdout. The recommended use is a local list of unselected suggestions only. Opening the list should never change automatic retrieval.

The [Vey 1.3 snapshot](https://github.com/wxen/Vey/commit/ddd79b9bb2ec4721a819e7f8dafef0a902b90009) supplied 22 out of 31 source documents on six previously seen checks. Passing the same eligible records directly to `Research.passages` produced all 31, including intact source titles and body bytes after `Research.fit`. The missing material had already fallen out of the SQLite candidate list.

The ordinary topic operation supplies up to twelve sorted lexical hints. Numbers, common alphabetic terms or early Japanese syllables could fill every slot before a project word appeared. Exact identifiers have priority, but ordinary written names need not be identifiers. No caps were reached on these six queries. No confirmed omission came from `document_find`, label normalization or the worker token budget.

| Previously seen case | Original eligible sources selected | Corroborated lookup | Omitted source indices in the original |
|---|---:|---:|---|
| P01 | 5/5 | 5/5 | None |
| P02 | 3/5 | 5/5 | 1, 3 |
| P03 | 4/5 | 5/5 | 0 |
| P04 | 3/5 | 5/5 | 0, 3 |
| P05 | 2/6 | 6/6 | 1, 3, 4, 5 |
| P06 | 5/5 | 5/5 | None |

These are zero-based input indices. The test uses the unmodified query, body, title and source order with empty tags. All three worker input roles are checked locally. No worker is invoked and no generated answer is reviewed.

## Two approaches

The smaller candidate changes only `platforms/apple/Agent/History.swift`. It runs the ordinary document lookup first. Only a full twelve-term hint list, two to seven initial matches, no reported limit and additional eligible documents can trigger another lookup. A literal written name from the question must also occur in the first 4,096 characters of every initial body, including at least two distinct excerpts. Titles and tags cannot establish that support. The bounded recognizer considers quoted names, katakana runs and capitalized Latin words. It excludes English weekday and month names.

One additional lookup keeps all twelve hints and adds one corroborated term. The store still applies its hard identifier, enablement, scope, expiry and deletion checks. The supplement is dropped when it exceeds a limit or fails to retain the exact original records. Otherwise, only new body-confirmed matches are appended. Existing order and attachment behavior stay intact. There is no SDK, database schema, public request format, model prompt or global memory change.

The revised candidate tries one wider read first when there is a single plausible subject. It accepts a nonempty result immediately only under strict conditions, including an identical body-only score increment for every returned row and two independent ordinary hits. Ambiguity or saturation can still require the ordinary lookup. The [revision plan](revision.md) and [secondary cases](independent.json) record this separate test.

**The smaller two-pass candidate is the preferred trade-off.** The more complex variant sometimes halves scanning, but capitalization alone changes whether its fast path is used. It also doubled scans on a saturated collection. Both versions returned exactly the same candidate IDs on all 42 cases.

## Validation

| Set | Original support | Both candidates | Exact sets before → after | Blocked records checked |
|---|---:|---:|---:|---:|
| [24 independent cases](fresh.json) | 41/60 | 57/60 | 9/24 → 20/24 | 15 |
| [12 secondary cases](independent.json) | 18/27 | 27/27 | 3/12 → 12/12 | 12 |
| Six previously seen diagnostics | 22/31 | 31/31 | 2/6 → 6/6 | 0 |

There were no newly admitted extraneous documents, scope leaks or losses of an original supporting source. Three one-seed cases deliberately failed to recover the second document. One Chinese weekday case still admitted a pre-existing unrelated document. The duplicate-title controls produced unique normalized display names. The original six retained their exact titles. The two labels in the identifier control differ in their suffix. Matching still uses the store's existing ASCII case folding.

The controls use related language variants and a small synthetic corpus. The author knew the questions and froze the implementation before opening each corresponding fresh result. A second clean replay matched every non-timing field. Both candidates preserved all non-timing outputs in the existing 402 host checks. See the [plan](protocol.md) and [record-level results](results.json).

## Cost and limits

The first candidate's median warm matching time on the original six questions was 0.370 ms versus 0.228 ms. On the fresh 24 it was 0.162 ms versus 0.086 ms. [Separate instrumentation](metered.json) records one array per lookup with scanned records, returned record bytes and number of hints, in that order. Warm figures below are the median of five calls after a first call on one Apple Silicon Mac. They exclude fixture insertion and passage fitting.

| Document workload | Original | Two-pass | Revised | Notes |
|---|---:|---:|---:|---|
| 512 small rows | 1.33 ms | 2.43 ms | 2.53 ms | Two reads to recover a third source |
| 4,096 small rows | 7.12 ms | 13.65 ms | 13.64 ms | 331 then 481 response bytes |
| 4,096 rows, fewer capitalized sentence openers | 7.07 ms | 13.59 ms | 7.46 ms | Revised version needed one read |
| 8,193 rows, same reduced capitalization | 15.77 ms | 14.41 ms | 30.52 ms | First candidate stops at the original row cap |
| Three large rows, original capitalization | 21.07 ms | 36.94 ms | 40.84 ms | Two-pass supplement discarded at the response ceiling |

The ordinary store request has no caller-selectable remaining-count limit. It scans at most 8,192 rows or 16 MiB of record payloads and returns at most 16 documents or 1.5 MiB per read. A second lookup can therefore scan up to 32 MiB and return up to 3 MiB across both operations before deduplication. The combined pool stays within one response's record allowance. The large-row test returned 1,470,331 bytes per read. Eight initial candidates, a reported limit or ordinary note lookup did not trigger the original candidate's extra pass.

The extra read can matter on phones. A repeated generic capitalized word can still look like a name. Boundaries in unsegmented text, mixed names, spelling changes, a subject absent from the first excerpts, one matching record or many unrelated initial matches can prevent useful recovery. This is an Apple host change. Other clients remain unchanged. A future one-pass index would need separate cost and access validation.

## Reproduction

The pure Python verifier uses the recorded indices and digests. Run from this directory.

```sh
python3 -B verify.py
```

On macOS with Xcode, SQLite and Python 3.10+, point the full replay at a Vey checkout with the pinned Git objects available locally. Use a new output directory. The example assumes this directory is installed at `tests/apple-research-inputs`.

```sh
python3 -B replay.py "$NEW_OUTPUT" --repo ../.. --full
```

The default replay uses both fresh sets. Add `--seen "$P_SERIES/cases.json"` only for the separate pinned six-case input. Do not provide answers, credentials or service settings. The script verifies the [source manifest](sources.json), uses read-only Git archive with network access disabled, and restores both History.swift variants from small text fragments in a temporary directory. It builds one compiler job at a time. The optional `--full` path runs the historical host probes and the instrumented cost matrix. The runner rejects low scratch space, cleans temporary build files and leaves only the requested local reports.
