# Offline Vey research comparison

This fixture compares the request paths for three conditions using the Apple host at Vey commit `ddd79b9bb2ec4721a819e7f8dafef0a902b90009`. It runs the original `Agent.run`, `Research`, `ResearchPlan`, `ChatTransport`, local SQLite store and native SDKs. The HTTP boundary sends a JSON object to standard output and waits for a corresponding reply on standard input. No network client, account credentials or API service are required.

## Reproduce the offline checks

Use macOS 14 or later with a Swift 6 toolchain, Xcode command-line tools and Python 3.10 or later. Run these commands in the directory containing this README. Set `VEY_SOURCE` to a local Vey checkout or source export at the pinned revision. Set `CASES` to the synthetic input file. A new output path is required for each build or report.

```sh
shasum -a 256 -c SHA256SUMS
python3 build.py "$VEY_SOURCE" ./host
python3 verify.py ./host "$CASES" --report reproduction.json
cmp verification.json reproduction.json
```

The included verification report uses this case file digest.

```text
b9a0d2b2c894f268a34ad7fef2b47b7221563f29724b4a4af79d89858afc073e  cases.json
```

The build checks the 38 public source inputs in `sources.json` before compilation. It copies them into a disposable directory, keeps the production route and URL checks, and excludes the networking, traffic and session code from `Wire.swift`. The replacement transport accepts only matching nonstreaming POST requests with an empty key, no proxy, no authorization headers, no tools and a fixed model. The host disables fallback, search, general memory, earlier history, media and automatic saving of memories. It does not load preferences. Each invocation opens a fresh private SQLite fixture under its writable working directory and removes it on normal exit or handled error. Run it with a disposable working directory and an empty environment apart from local runtime paths. A parent can discard that directory after an interruption.

## Inputs and extraction

The case file contains a `cases` array. Every case has a unique short ASCII `id`, a `language`, a `query`, and four to six `notes` with unique titles. The following shell example uses invented inputs for a single process. It requires no other data file.

```sh
./host <<'JSON'
{"mode":"preflight","adapter":"metadata","id":"M01","language":"en","query":"Which Orchid room fits 12 chairs?","notes":[{"title":"Hall","text":"Orchid Hall fits 20 chairs."},{"title":"Studio","text":"Orchid Studio fits 10 chairs."},{"title":"Shed","text":"Orchid Shed fits 6 chairs."},{"title":"Loft","text":"Orchid Loft fits 8 chairs."}]}
JSON
```

Use one host process per case and condition. The first input line is one case object with two additional keys, `mode` and `adapter`. All lines are UTF-8 JSON objects terminated by a newline. Flush each line.

| Adapter | Effect |
| --- | --- |
| `native` (default) | Store only the author's title and text with ordinary empty tags. |
| `metadata` | Add the same native topic keywords derived from the query to each local document's `Recall.tags`. The query, titles and excerpts supplied to models retain the original bytes. |

The metadata intervention isolates the answering task from retrieval losses. It can change ranking and therefore label assignment. Always map labels using the emitted materials for the current case. In the six supplied cases, ordinary store matching retained 22 of 31 notes. Direct passage extraction across all stored rows retained 31. Each of the 22 ordinary hits also passed passage extraction. The controlled adapter retained 31 through both stages. This is a result for the fixed synthetic inputs. It does not establish recall in production.

| Case | Language | Ordinary matches | Controlled matches |
| --- | --- | --- | --- |
| P01 | en | 5/5 | 5/5 |
| P02 | ja | 3/5 | 5/5 |
| P03 | zh | 4/5 | 5/5 |
| P04 | en | 3/5 | 5/5 |
| P05 | ja | 2/6 | 6/6 |
| P06 | zh | 5/5 | 5/5 |

The `audit` mode emits one record with `kind` set to `audit`. It reports the native keyword list, stored titles, titles returned by `LocalStore.matching`, surviving `passages`, and `directPassages` from all stored rows. Its `complete` field measures passage coverage. It exits successfully even when coverage is partial.

The `preflight` mode requires complete source selection, unchanged titles and bodies, and sufficient space for the original excerpts. It emits one `evidence` record and exits. The other two modes run the same preflight. A missing or altered source stops the run before a model request. No fallback data is substituted.

## Conditions and broker protocol

Set `adapter` to `metadata` for all three comparison arms. Every successful model run starts with an evidence event containing the case ID, `complete: true`, a UTF-8 `evidence` block and ordered `materials` objects with `id`, `title` and `text`. Each source ID has the form `S1`. Each entry in the block consists of `[S1] Title`, a newline and the note body. Two newlines separate entries.

| Arm | Mode | Broker scheduling |
| --- | --- | --- |
| A | `research` | Admit all three independent workers concurrently. |
| B | `research` | Queue the same three worker requests. Admit one at a time, in role order. |
| C | `single` | Submit the one high-effort Vey turn with the exact labeled block in the standard attachment wrapper. |

In both research arms Vey creates three concurrent Swift tasks. The broker controls how many model requests it services simultaneously. Waiting for the three envelopes allows scheduling by role. Request IDs reflect arrival order and may differ between runs. Role numbers 1 through 3 follow `ResearchPlan.defaults`. The host verifies three unique roles, completion of all workers and the original source bytes in the native synthesis JSON. A single or synthesis request uses role 0.

Each request event contains `kind` equal to `request`, integer `id`, integer `role`, `stage` equal to `worker`, `synthesis` or `single`, and `body` holding the actual provider request object. Reply once for each outstanding ID with a visible assistant answer.

```json
{"id":1,"ok":true,"response":{"choices":[{"message":{"role":"assistant","content":"Mock finding 1 [S1]."},"finish_reason":"stop"}]}}
```

Use `{"id":1,"ok":false}` to reject the corresponding request. The host accepts a single completed choice. It passes only visible answer text and the finish signal to the actual provider parser. Usage, billing and timing must be accounted for separately by the broker. Keep the input pipe open until the terminal event. Missing input, unknown or repeated outstanding IDs, failed responses, refusals, tool calls and output truncation are fatal. No retries are made.

A successful run emits `{"kind":"final","text":"…","complete":true,"reportsShortened":false}` and exits with status 0. The shortening flag reflects the native draft compaction notice. Worker responses longer than the native excerpt limit can be shortened even when the provider finished normally. A failure emits a static `reason` with `kind` set to `failure` and exits with status 1.

## Interpretation

All requests use the `deepseek` adapter and `deepseek-flash`. The native SDK maps the workers' medium effort to high on this model. Each request carries `reasoning_effort=high`, `thinking.type=enabled`, and `stream=false`. The context budget is 24,576. The output limits are 2,048 per worker and 16,384 for the synthesis or single turn. The research cap across four requests is 22,528. The single cap is 16,384.

The worker, synthesis and single system prompts occupy 214, 570 and 411 UTF-8 bytes, respectively. The single arm receives an ordinary Vey chat prompt with an attachment. The workers receive the assigned angle and source instructions. The synthesis receives the query, the original excerpts in a structured array, and the native worker reports. Equal evidence preserves access to the same facts while these prompt differences remain part of each workflow.

`verify.py` uses fixed fictional responses and an event barrier to force three overlapping broker tasks with replies in reverse role order. The serial broker permits one task at a time. It compares the complete request objects by role across schedules and verifies the same note bytes across all arms. It also checks nine failure cases. Request digests use compact sorted-key UTF-8 JSON. `inputEstimate` applies the Vey SDK's ASCII and multibyte character estimate to the system text and serialized user message plus eight framing units. The six synthetic runs total 20,638 estimated inputs per research arm and 4,709 per single arm. Real reports change the synthesis length. These offline checks measure protocol, retrieval and input structure. They provide no measurements of model quality, provider speed or billing.
