# Long-context fixtures and offline replay

This directory preserves the measurement run described in [the study](../../docs/long-context-study.md). The frozen [agent SDK revision](https://github.com/wxen/agents-sdk/tree/eb5575880f8416d2a15fd0e1e7232974e513fde6) is `eb5575880f8416d2a15fd0e1e7232974e513fde6`. A later dependency update in the application must not be used to reinterpret the original trial.

## Inspect the recorded results

Run from the repository root with Node.js 20 or newer.

```sh
node tests/long-context/summary.mjs
```

The [analysis script](summary.mjs) checks the frozen local study files, trial ordering, paired outcomes, exact score fields and aggregate counts. It reads no application database, credentials or vendor source. Its output should match [summary.json](summary.json).

## Recompute the original projections

Use macOS or a comparable POSIX environment with a C++17 compiler, SQLite development headers, Node.js and Python 3. If the checkout has moved beyond the frozen SDK, set `VEY_AGENT_SDK` to the extracted directory containing the original `src/agents.cpp` and `include/vey/agents.h`. The source hash is checked before compilation. The [original source archive](https://github.com/wxen/agents-sdk/archive/eb5575880f8416d2a15fd0e1e7232974e513fde6.zip) is identified by immutable revision. The script does not fetch it.

```sh
export VEY_AGENT_SDK=/path/to/exported/agents-sdk-eb557588
tests/long-context/replay.sh
tests/long-context/replay.sh profile
```

The first command after the export regenerates all 30 request digests and the derived public statistics, with **zero model calls**. The profile mode also runs 360 deterministic projections, 21 resource profiles and 24 SQLite workloads. It compares all non-timing fields with the committed records. Runtime and peak memory naturally vary. Temporary synthetic databases and compilation outputs are removed when the script exits.

The pinned nlohmann/json header was version 3.12.0. Override `VEY_JSON_INCLUDE_DIR` if the default `vendor` has changed. The supplied include directory must contain `nlohmann/json.hpp`. Profile mode accepts `VEY_CORE_ROOT` for the matching archived Vey `core` tree. Store and header hashes are checked. Replaying against a newer implementation is a new experiment and should have its own result files.

## Trial design and files

| File | Purpose |
| --- | --- |
| [protocol.md](protocol.md) | Predeclared comparisons, scoring and decision thresholds |
| [cases.json](cases.json) | Five tasks, insertion positions, current and conflicting statements and answer keys |
| [fixtures.mjs](fixtures.mjs) | Deterministic transcript and note generators, projection checks and visibility scoring |
| [probe.cpp](probe.cpp) | Timed C ABI call with parsing, serialization and release |
| [study.mjs](study.mjs) | Frozen trial order and request verification |
| [results.json](results.json) | Per-request outcomes, evidence IDs, request digests, model groups, token counters and durations |
| [offline.mjs](offline.mjs) · [offline-results.json](offline-results.json) | Budget, page, memory, checkpoint, tool-transaction and scope probes |
| [profiles.json](profiles.json) | C++ preparation latency, CPU time and process peak RSS |
| [store-probe.cpp](store-probe.cpp) · [store.mjs](store.mjs) · [store-results.json](store-results.json) | Temporary SQLite creation, paged reads, thread-filtered search and preparation |

Integer answers and the literal abstention marker were retained only for these synthetic tasks. The harness discards arbitrary generated prose, raw service messages and internal reasoning.

`study.mjs` also defines an explicit, billable `sample` mode for a separately authorized study. The offline replay never invokes that mode. It accepts an externally supplied ES module exporting `run({provider,system,messages,depth,cap})`. The return contract is `{model,status,complete,text,input,output,latency}`. Pass only the public final answer and model counters. The predeclared schedule allows 30 calls and no retries. Keep credentials and routing outside the experiment files. Do not overwrite the original measurements.
