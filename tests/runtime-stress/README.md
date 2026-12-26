# Native client stability checks

These macOS command-line checks exercise Vey's production Swift and C++ code with generated records and responses. They use a disposable SQLite database and an in-memory account substitute. The wire suite opens a temporary HTTP server bound only to IPv4 loopback. There is no provider call, microphone, hardware device, personal profile or change to system proxy settings.

## Run

Use an Apple Silicon Mac with Xcode command line tools and Python 3.10 or newer. Run from a source checkout with the pinned vendor files. Choose a fresh directory outside the checkout. The driver builds only command-line probes and removes the build scratch directory on exit.

```sh
output="$(mktemp -d)"
python3 -IB tests/runtime-stress/run.py --out "$output/quick"
python3 -IB tests/runtime-stress/run.py --suite all --full --out "$output/current"
```

For a paired comparison, supply an earlier checkout with the same test fixture APIs using `--before`. The default second tree is the current checkout. An explicit `--after` takes a different path. Neither source directory is modified. Existing Vey users do not need to remove any settings.

```sh
python3 -IB tests/runtime-stress/run.py --suite history --full \
    --before "$prior" --after "$current" --out "$output/paired"
python3 -IB tests/runtime-stress/run.py --summarize --out "$output/paired"
```

The default short suite is `history`. The other selectors are `wire`, `limits`, `sustained`, `shared`, `store` and `all`. Only the full history suite runs all four blocks and the 12,000-row case. Each process writes JSON lines. The driver writes input hashes and `summary.json`, including failures in the second tree. It validates outputs and error handling without making a specific latency or memory figure a release threshold.

## What changed

The baseline was the Vey 1.5.0 source tree. We isolated three changes before testing them together.

1. The network delegate immediately publishes the first unread packet and merges subsequent small callbacks only while that packet is waiting. It stops appending at 64 KiB and checks the response byte limit before queuing more data. A consumed packet cannot be mutated. The queue still has 256 slots.
2. The model history path decodes the complete SQLite window into typed messages once. Foundation serialization, deserialization and HTTP body construction use short synchronous autorelease pools. The selection query, row ordering, UTF-8 bounds, input budget and provider schema remain unchanged.
3. The Apple agent now counts text across the entire assistant reply, including tool-round separators and resumed output. A controlled overflow keeps a bounded partial reply and reports a limit error. A NUL cannot enter a stored body.

The history comparison varied only item 2. The TCP comparison varied only item 1. Boundary tests varied only item 3. A current checkout can contain other changes. For strict attribution, compare otherwise identical checkouts with only the relevant change applied. Keep the reference and candidate on the same machine and close unrelated high-load jobs when possible.

## Reading the results

Each run produces its own summaries. Inspect the current receipt for dropped callbacks, late cancellation, retained process memory and the peak while the history is in use. Compare slow and fast consumers separately. Check final usage events and replay the stored reply byte for byte after closing the database. The high-volume suites use disposable storage and synthetic replies.

A process peak is not proof of a leak. The history probe covers CPU-side serialization and model preparation. It excludes UI rendering, GPU memory, a real upstream model, mobile thermal limits and other processes. Confirm a reported improvement on representative devices before selecting new product defaults. Keep generated measurements outside the public checkout.
