# Offline request projection replay

The question is whether two public Vey revisions would prepare the same request for the same visible conversation and configuration. This replay stops before transport. It uses the real Apple `Agent.prepare` pipeline and the provider SDK at each revision. It never opens a connection, requests a credential or calls a model.

## Result

Both revisions reproduced all three recorded planning fields on all **60 calls**. Each pair of reconstructed calls also matched on the complete prepared object, the projected message sequence, the provider's serialized JSON body and the sorted JSON from the application request body. See [aggregate observations](observed.json) and [source hashes](sources.json).

| Check | Development revision | Release revision |
|---|---:|---:|
| Recorded SHA-256 of UTF-8 system prompt | 60/60 | 60/60 |
| Recorded planned effort | 60/60 | 60/60 |
| Recorded estimated preparation tokens | 60/60 | 60/60 |

| Cross-revision comparison | Matching calls |
|---|---:|
| Complete preparation and projected messages | 60/60 |
| Exact provider body-member bytes | 60/60 |
| Decoded application request body, serialized with sorted keys | 60/60 |
| Observed unsorted Foundation request-body bytes on the test Mac | 60/60 |

The full body-map SHA-256 was `903597de6ea1e33ace27e2afdbe5f55cea714410efc71adf36c08506df0aa55d` under both body comparisons for both revisions. All 30 paired current/alternate system prompts differed. No pair used an identical low-effort system prompt.

The recorded evidence includes the three planning fields and visible replies. It contains no captured HTTP body for direct comparison. The byte comparisons therefore concern **two offline reconstructions**. They cannot establish what bytes reached a server, how a provider routed a request, how much reasoning it used or how a new answer would score. The app uses Foundation JSON serialization without a sorted-key requirement. Dictionary order can vary across runs or platforms. The observed raw-byte count is an optional diagnostic. The stable comparison uses the provider serialization and the same sorted-key representation on both sides.

## Reproduce first turns from public material

On macOS use Xcode, Git and Python 3.10 or newer. Start at the Vey repository root with both commit objects and their blobs already present locally. The script uses read-only `git archive` with protocol access and lazy fetching disabled. It builds inside a fresh temporary directory and removes those compiler outputs when finished.

```sh
python3 -B tests/client-blind/replay/run.py
```

This runs 48 first-turn projections per revision from [twelve public cases](../design/cases.json), two model families and two prompt conditions. Compare the deterministic report to [first-turns.json](first-turns.json). The public body-map SHA-256 is `0d94d891ea84f6f1b8bb30af39f1665571a0cff716d8359d4c7146cf38536398`. No answer is necessary for a first turn.

The program exits with code zero when all stable fields match, one on a comparison mismatch, or two on invalid input, unavailable sources or a failed build. Use `--repo PATH` for an explicit checkout. Use `--observe-order` to include the observed unsorted-byte match count. Omit that option for a deterministic output contract.

## Optional follow-up input

Use `--stdin` to supply one UTF-8 JSON object via a private pipe. Input is capped at 8 MiB. The process accepts only the following optional members.

- `replies` maps a key such as `sonnet-current-R02` to that conversation's exact first visible reply. Allowed families are `sonnet` and `astra`. Conditions are `current` and `alternate`. Only R02, R04 and R09 have a follow-up. Supply the original string, preserving whitespace and newlines. Every supplied value adds exactly one second-turn projection to each revision. The complete trial requires twelve such values. Omitted replies stay unobserved.
- `receipts` maps every replayed call key to its original three fields. Append `-1` or `-2` to the conversation key for the turn, such as `sonnet-current-R02-2`. Each receipt contains exactly `promptDigest` as a lowercase SHA-256 hex string, `plannedDepth` as the planned effort string and `preparedTokens` as an integer. If receipts are supplied, the script requires exact coverage.

Do not provide credentials, logs, hidden reasoning, tool content or unrelated messages. No reply text, request body, API key or private input file belongs in the public repository. The tool only receives the earlier replies and comparison metadata it needs in memory. It prints aggregate counts, booleans and hashes. The public repository cannot independently recreate the twelve historical follow-up contexts without the corresponding first replies.

## Method

- The pinned sources are [f968177](https://github.com/wxen/Vey/commit/f968177316fa3ebdfea1af9f0fac7daaa598f567) and [fa171ae](https://github.com/wxen/Vey/commit/fa171aef27452592b51b5e57b9eb3eba658f531d). Each is built once with its original prompt and once with the [precommitted candidate](../candidate.txt) substituted only for the base paragraph. The [conditions](../conditions.md) and task inputs are checked by SHA-256. Higher-effort additions and the separate low-effort branch remain intact.
- Both arms use a temporary conversation, automatic effort, a 24,576 input estimate, a single configured service and no memory, documents, tools, research, image or fallback. For a follow-up, the original first user message, matching first visible assistant reply and fixed second user message become ordinary role/text messages. The probe verifies their exact UTF-8 contents after preparation.
- The two model names are `claude-sonnet-5-6` via compatible Messages and `gpt-6.3-astra` via Responses. The compatible URL is replaced with `https://example.org/anthropic/v1`. The Responses origin is `https://api.openai.com/v1`. Both use blank synthetic credential fields. Streaming is enabled. The output cap is 16,384 for high or max effort and 8,192 otherwise.
- The build extracts the production request-construction statements from `ChatTransport.receive` through `Native.request`, stopping before any network or decoder call. A second fresh C++ context serializes the same parameters and the harness extracts the exact JSON `body` member. It checks that the decoded provider packet and the native request agree. The application-body digest uses Foundation `sortedKeys` and `withoutEscapingSlashes` after parsing the prepared HTTP body.
- Each body-map hash is SHA-256 of compact sorted-key UTF-8 JSON mapping the public call keys to the lowercase SHA-256 digest of each reconstructed body. Only the aggregate is published. Neither endpoint location nor request headers enter the body-map hash.
