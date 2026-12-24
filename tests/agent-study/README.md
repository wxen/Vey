# Equal-evidence prompt study

Read the [fixed protocol](protocol.md) and [interpretation](../../docs/prompt-study.md). The ordinary verification path runs entirely offline.

```sh
node tests/agent-study/summary.mjs
```

The analysis verifies the trial count, blocked arms, status fields, primary check consistency and frozen study files. The evidence includes per-call booleans, completion flags, HTTP status, identifier of the model group, reported input and output counters and wall-clock duration. It contains no credentials or generated response text.

## Check a local build against the frozen plan

Run from the Vey repository root with Node.js 20 or newer and a C++17 compiler.

```sh
work="$(mktemp -d)"
c++ -std=c++17 -O1 -Ivendor -Ivendor/agents-sdk/include \
  tests/agent-study/prepare.cpp vendor/agents-sdk/src/agents.cpp -o "$work/prepare"
node tests/agent-study/run.mjs check "$work/prepare"
```

Compare the printed fingerprint with `results.json`. It includes the vendored agent implementation. A changed vendor revision represents a different experiment.

## Optional new measurements

A new sample makes **72 billable requests** to configured services. Use a separate private output directory and your own authorized adapter outside this checkout. Do not publish private output directories. Keep each provider's route, model, output cap and authentication fixed across all its arms. No request should include previous replies, tool definitions, retrieved memories, prompt examples or scoring targets.

The adapter is an ES module that exports an async `run({provider,system,messages,depth,cap})` function. Choose the model for each provider according to `cases.json`. Use the same model and effort within the provider. For an empty system instruction, omit the provider's system field entirely. Return an object with `model`, `status`, `complete`, `input`, `output`, `latency` and `text`. Return only the final user-facing response text, with latency in milliseconds. Never include provider reasoning or raw headers.

```sh
node tests/agent-study/run.mjs sample "$work/prepare" /path/to/authorized-adapter.mjs "$work/trial"
```

The runner separates the assignment table from masked answers. Reviewers see only `review.json` and the rubric in `protocol.md`. Before inspecting assignments, record all 24 semantic judgments in `audit.json` inside the private trial folder as a JSON object keyed by the opaque IDs, with boolean values. Exact-match outcomes remain unchanged. Export to a **new** results file and compare the new run separately.

```sh
node tests/agent-study/run.mjs reveal "$work/trial" "$work/new-results.json"
node tests/agent-study/summary.mjs "$work/new-results.json"
```

The runner refuses to overwrite an existing sample directory or results file. A failed response remains a failure. Raw answers stay in the private work directory until its owner removes them. Never save generated text in this public repository.
