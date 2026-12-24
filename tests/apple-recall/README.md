# Local evidence retrieval checks

Use macOS with Xcode, SQLite, Python 3.10 or newer, and local Vey source snapshots. No app installation, live model, credentials, simulator, network service or personal database is needed. The scripts operate on synthetic records in temporary SQLite databases. They build the production C++ and Swift inputs, then stop at the visible message list or an explicit local document lookup.

The [first protocol](protocol.md) fixes the fixtures and scoring. The [conditional follow-up](followup.md) and [final symmetry plan](symmetry-plan.md) each introduce a fresh set after a distinct observed regression. See the [study](../../docs/recall-precision.md) for results, misses and scope.

## Restore the four source trees offline

From a Vey checkout with local commit [0eb9ca0](https://github.com/wxen/Vey/commit/0eb9ca0907e7cdbcba98400be58ca22a91ad5a92) and the three final source files pinned in [sources.json](results/sources.json), run the following before replay. Use Python 3.10+ and Git.

```sh
scratch=$(mktemp -d)
python3 -B tests/apple-recall/reconstruct.py "$scratch/inputs"
BASELINE="$scratch/inputs/baseline"
FIRST="$scratch/inputs/first"
SECOND="$scratch/inputs/second"
FINAL="$scratch/inputs/final"
RESULTS="$scratch/results"
```

The script reads the 39 baseline files with `git show`. It combines the 37 shared files with the checkout's final store, agent ranker and identifier header. Two small [source fragments](fragments/) restore the intermediate rankers in memory. All 159 inputs are checked against the frozen SHA-256 values before writing and again after writing. The output directory must be new. A missing local Git object or digest mismatch stops reconstruction. Use a checkout with the exact recorded bytes and LF line endings. Reconstruction makes no network requests or Git changes.

## Replay

The positional source arguments are directories containing `core`, `vendor` and `platforms/apple`. The output directory must be new. Use the same Apple host on both sides when isolating a ranking change.

```sh
python3 -B tests/apple-recall/run.py "$BASELINE" "$FIRST" "$RESULTS/first"
python3 -B tests/apple-recall/replicate.py "$BASELINE" "$FIRST" "$SECOND" "$RESULTS/recheck"
python3 -B tests/apple-recall/symmetry_run.py "$BASELINE" "$SECOND" "$FINAL" "$RESULTS/final"
```

The first command accepts `--split development` or `--split challenge` to run one set. Each follow-up compiles three snapshots, evaluates its fresh cases first, then replays earlier ones as known regressions. All commands run the storage stress cases, verify generated input digests before grading and record relative-path SHA-256 manifests of compiled source inputs. A changed manifest identifies a new experiment. Compiler and temporary database output is removed automatically.

The trees differ in only two production C++ translation units and one shared header. The first candidate adds whole mixed-identifier matching and a bounded history window. The second uses the same store and header and changes the precise ranker's treatment of complementary terms in compound questions. The final variant extends that rule to balanced retrieval and checks conjunctions within the relevant sentence. The source manifests in `results` identify the exact versions.

## Audit an individual case

The archived final observations can be rescored with Python alone from the repository root. This path needs no compiler, checkout of old sources, account or network.

```sh
python3 -B tests/apple-recall/symmetry.py > "$RESULTS/symmetry-inputs.json"
python3 -B tests/apple-recall/score.py "$RESULTS/symmetry-inputs.json" \
  tests/apple-recall/results/baseline-symmetry.json tests/apple-recall/results/final-symmetry.json
```

The generator emits the ordered synthetic inputs and the ground truth. Each raw output row includes its case ID, budget, first-stage IDs and IDs whose unique answer values were visible in the final model input or the document tool response. Grade labels and the answer lookup table remain outside the ranking call.

```sh
python3 -B tests/apple-recall/fixtures.py challenge > "$RESULTS/inputs.json"
python3 -B tests/apple-recall/score.py "$RESULTS/inputs.json" \
  "$RESULTS/first/baseline-challenge.json" "$RESULTS/first/candidate-challenge.json"
python3 -B tests/apple-recall/replication.py > "$RESULTS/new-inputs.json"
python3 -B tests/apple-recall/score.py "$RESULTS/new-inputs.json" \
  "$RESULTS/recheck/baseline-replication.json" "$RESULTS/recheck/second-replication.json"
python3 -B tests/apple-recall/symmetry.py > "$RESULTS/symmetry-inputs.json"
python3 -B tests/apple-recall/score.py "$RESULTS/symmetry-inputs.json" \
  "$RESULTS/final/baseline-symmetry.json" "$RESULTS/final/final-symmetry.json"
```

Use the same scorer for any two arms. A gate value of `true` means the check passed. The name `exact_regression` denotes the absence of any loss of a previously exact output. Each follow-up additionally checks for losses relative to its predecessor. The `candidate` column always refers to the newest candidate in that run.

## Measurement details

- Each source uses an identical database recipe, an isolated conversation and fixed synthetic timestamps. The host receives the last 80 messages of a long thread. Scored facts precede 300 pairs of unrelated messages. Private, expired, disabled, wrong-scope, attachment, deleted and non-user evidence is tested. A separate fixed clock checks that expiry equal to the query time excludes a record.
- Experience settings are low effort with an estimated 4,096 input units and automatic effort with 24,576. The tests verify preservation of the question, the estimated budget, system-prompt isolation and UTF-8 boundaries. Document cases use a local `document_find` call when that tool is offered. A tool absent for an empty candidate pool returns no evidence.
- The auxiliary `first` probe reads the SQLite shortlist separately after timing, using the loaded history page's first timestamp. The app may move its own cutoff when compacting that page. All scored old messages are asserted to precede the page. `visible` is the primary endpoint. `limited` and `clamped` report storage search limits, while `omitted` counts older messages removed by the SDK from the loaded page. It does not count the full on-disk history.
- Timing spans the real preparation path including local tools as applicable. `initial_ms` is the first call after population for a given budget. `ms` is the median of three warm calls with matching evidence. The native scan fixture reopens its database handle, records that open separately, then measures the first query and nine warm queries. No filesystem cache is flushed. Each timing belongs to a single local test run.
- Every scored record has one distinct alphabetic value. Scoring counts a value once per case and setting even when two excerpts include it. This detects wrong values, stale facts and omissions. It cannot determine if a model would choose the correct value, if two unlabeled values would be ambiguous, or whether a partial unrelated fragment consumed attention.

The paired language and budget variants share a small number of templates. Reading these results as independent user trials would overstate the evidence.
