# Vey 1.0.2 research pilot

See [the report](../../docs/research-quality.md) for results, [the predeclared rubric](rubric.md) for the decision criteria and [cases.json](cases.json) for the exact synthetic records, prompts and execution order. The public record retains anonymous scores and counters. Raw generated text, credentials and account identifiers are excluded.

## Reproduce the arithmetic without any services

From the repository root, use Node.js 20 or newer.

```sh
node tests/research-quality/analyze.mjs
```

The analysis verifies the original study fingerprints, request pairing, worker concurrency, effort mapping, input and output counts and strict score calculations. The printed JSON should match [summary.json](summary.json).

## Recompile the frozen Apple host and replay offline

Use a Mac with Xcode, SQLite, Python 3 and Node.js. Supply an exported copy of [Vey revision 250a6b9](https://github.com/wxen/Vey/tree/250a6b914d07069f81a6781d704d149932f28277) without making changes to your working copy. The [manifest](sources.json) pins 28 original input files by SHA-256. A host edited after that revision is a separate experiment.

```sh
tests/research-quality/verify.sh /path/to/exported/vey-1.0.2
```

[verify.sh](verify.sh) compiles the [test boundary](Host.swift) with the original Swift code and C++ libraries. The exercise path uses canned text in fresh, disposable SQLite stores. No provider or search adapter runs. The script checks the original six single-pass and twelve worker request hashes, and all eighteen [synthetic failure and budget probes](budgets.json). Four live synthesis requests depended on ephemeral worker replies, so those original payload hashes cannot be regenerated from the retained public data.

## How the measurement works

- [build.sh](build.sh) compiles the app's agent, research coordinator, chat transport, provider bridge, store, document retrieval and tool adapters. The separate test host replaces Keychain, media, preference lookup and the HTTP boundary. It never opens an app profile.
- [runner.mjs](runner.mjs) starts a fresh process for each condition. It dispatches all three original worker requests through one queue or three concurrent deliveries, then lets the original Swift coordinator assemble the parent request. The external adapter receives no answer key or evaluation hint.
- The timing interval begins immediately before `Agent.prepare` after the fixture has been loaded, and ends at the user-facing answer. Each worker request is identified by its sorted angle within the task. The recorded numbers in [results.json](results.json) use microseconds for suffix `Us`. Delivery time includes the test transport. The serial condition was measured separately and was not calculated by summing parallel durations.
- [budgets.mjs](budgets.mjs) returns controlled provider-shaped data in memory. It exercises empty worker replies, a response reaching its output limit and wide summaries without any paid calls.
- [sensitivity.json](sensitivity.json) holds the alternative readings of ambiguous grading criteria. Its scores were recorded under opaque labels before allocation was revealed. The original [strict votes](results.json) remain unchanged.

The runner contains an explicit `sample` path for a separately authorized future study. It takes a compiled host, an external ES module and a new private output directory. The adapter exports `deliver(provider, body)` and returns only `status`, `complete`, `text`, `input`, `cached` and `output`. Accept only the intended model, validated service origin and authorized route. A sample can make 22 billable requests. Never put provider responses or the private allocation table in this checkout. For masked grading, give the reviewer only the rubric, task records and randomized `masked.json`. Record six binary grades per opaque ID in `audit.json` before running `reveal`. Keep any new measurements separate from this frozen dataset.
