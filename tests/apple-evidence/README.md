# Apple evidence lifecycle checks

Run from a Vey checkout on macOS with Xcode, SQLite and Python 3.10 or newer. Choose a new report file. The optional `--cost` probe checks same-timestamp replacements and expiry while a validation callback is retained.

```sh
out=$(mktemp -d)
python3 -B tests/apple-evidence/run.py . "$out/observations.json" --cost
```

The runner builds in a disposable directory, uses only synthetic SQLite databases and removes its build products. The JSON report contains counters, scenario outcomes and relative source digests. A stale value in a later serialized request causes a nonzero exit. Earlier source trees without the validator can be tested by omitting `--cost`.

A lightweight check runs with `python3 -IB tests/apple-evidence/test_projection.py` on Linux or macOS. It exercises the allowed preflight boundaries before a full Swift build. The local DeepSeek receipt reads the prepared packet and the request URL. The fixture preserves that exact branch, including its scratch answer, and stops before timing or transmission. An unexpected change to the request tail still fails the check.

## What runs

The tests compile the real Apple agent, store, research, local tools and C++ provider codecs. They preserve the route definitions and URL validation from the checkout. [Transport.swift](Transport.swift) and [Dispatch.swift](Dispatch.swift) replace the network with a pinned, in-memory JSON and SSE responder restricted to a reserved test origin. A rejecting stub replaces Keychain access. The runner checks the fixture and transport hashes before compiling. It never starts a listener, invokes a model or reads an app profile.

When the checkout supports a late validation callback, the double checks that it reaches the handoff for requests quoting revocable evidence. The double does not run the real rate-limit queue or resume an HTTP task. The separate [Apple host suite](../apple-host/README.md) exercises late queue cancellation.

## Three boundaries

1. **Committed changes.** Three languages, ten ordered states, two connection modes and seven conversation contexts give 420 preparations. Twelve extra checks cover ordinary unpinned retrieval. Each of the 432 inputs is serialized for Chat Completions, Responses and Messages in streaming and nonstreaming modes, totaling 2,592 bodies. The observer is open before the writer changes state. A new process then reopens the database to verify the same state. The tests cover corrections, disabling and restoring, moving scope, exact expiry, deletion, stale edits and a distinct copy.
2. **Suspended preparation.** A pin remains active above 8,192 older disabled entries. The normal bounded-search notice lets a second operation commit after matching and before assembly. Three languages and six operations give 18 interleavings. Check both the interrupted turn and an independent subsequent request.
3. **Dispatch and continuation.** Twelve stages, three languages and six operations yield 216 interleavings. Each stage exercises disabling, deletion, scope restriction, expiry, correction and an unchanged control. All service calls end at the frozen local double.

| Stage | Boundary exercised |
|---|---|
| `route` | First request after route selection |
| `research` | Saved pin changed during a worker. The worker receives no saved note. Check synthesis separately. |
| `calculate` | A quoted pin changed before resuming with a calculation result |
| `lookup`, `documentLookup` | A note or file returned by a local tool changed before the next request |
| `beforeLookup`, `beforeDocument` | The local tool must read the newly committed state |
| `fallback` | A synthetic HTTP 429 before a second configured route |
| `researchDoc` | A document changed during a worker, before synthesis |
| `researchBefore` | A document changed after excerpt selection and before the first worker |
| `attachmentOnly` | An independently attached user excerpt survives changes to a note with the same text |
| `after` | A completed handoff keeps its original bytes. No second request is made. |

## Interpretation

Both snapshots passed all stable-state checks. The unguarded snapshot produced 135 stale handoffs in 120 dispatch scenarios. Fifteen of those scenarios exposed the same stale document to both a worker and synthesis. The integrated snapshot stopped 15 stale preparations and all 120 affected dispatch scenarios while retaining the unchanged controls. Stopping a stale request does not retract a body already handed off or erase prior visible chat content.

The [summary](results.json) lists the failed scenarios by stage for both snapshots. Each source-map digest is SHA-256 of the report's `sources` object serialized by Python with `sort_keys=True` and `separators=(",",":")`. Removing the temporary build does not delete a report that you explicitly saved elsewhere.

The SSE fixture splits UTF-8 across byte boundaries and checks a complete answer, an interrupted response and a length-limited response. Only the completed answer enters later history. Its visible quotation can remain in the original chat or an explicit copy. Local revision references must stay outside provider input. A copied note has its own authorization. A stale incoming merge is tested locally against a deletion tombstone. No live peer or export destination is contacted. The tests do not exercise UI policy changes or the behavior of an actual provider after receipt.
