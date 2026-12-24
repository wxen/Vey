# Should repeated passages become references?

**Decision on 24 December 2026 UTC. Keep literal document results.** Replacing a repeated passage reduced input size on both models, but a hosted answer regressed. This experiment is confined to synthetic continuations. The Vey client does not use the tested references.

After finding repeated text in the [document study](../document-benefit/audit/README.md), a separate author prepared [12 new questions](design/README.md) and 31 fictional records. The questions cover three languages, a repeated result, a partially overlapping result, the same text attributed to two sources and a later-round repeat. Each [scripted sequence](design/cases.json) supplies the same tool calls and search results to both arms. It cannot establish how often a model would make those calls. The [plan](plan.md), [input contract](contract.json) and [local freeze record](frozen.json) identify the comparison.

A keeps each passage. B replaces only an exact repeat within the same batch with a marker such as `[same as c1.1]`. The [projection](prepare.py) records identity, bytes, location and rank, leaving every distinct record and every later batch intact. All 12 cases expanded to the original sequences. The six changed pairs saved 1,754 bytes of document content, from 6,412 to 4,658. The whole hosted request bodies dropped from 15,479 to 13,719 bytes in aggregate. Bytes and model tokens have different denominators.

## Six pairs that actually changed

| Model | Answer form | Exact / 6 | Input | Cached input | Output | Median ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| DeepSeek Flash | Literal | 5 | 3,003 | 768 | 23 | 689 |
| DeepSeek Flash | Reference | 4 | 2,593 | 512 | 103 | 831.5 |
| Qwen3 0.6B Q8 CPU | Literal | 0 | 3,889 | Disabled | 140 | 2,259 |
| Qwen3 0.6B Q8 CPU | Reference | 0 | 3,456 | Disabled | 170 | 2,062.5 |

The hosted input reduction was 410 tokens, about 13.7%. The local input reduction was 433 tokens, about 11.1%. The two models have different tokenizers. Neither set of medians supports a general speed claim.

- On **seki**, the correct response is UNKNOWN. The hosted model returned UNKNOWN with the literal sequence. With references it emitted text resembling a tool invocation. The completion supplied no structured tool action and the harness executed nothing. The recorded text is inert data. One observation cannot establish a deterministic cause.
- On **vuta** both hosted answers contained a calculation as well as the right value. Both failed the whole-string rule, which was frozen before collection. The other four hosted pairs passed under both representations.
- The small model gave zero strict passes even for literal passages. Both responses on seki asserted the same unsupported number. A second missing-field control, sajo, had the same problem. As a diagnostic the scorer flags responses containing digits on UNKNOWN tasks, including verbose answers. We checked these flags manually. No new such error appeared on the changed pairs. These floor scores offer very little evidence about comprehension.

The six unchanged controls had identical prepared bytes. All six were run twice locally with identical visible answers in each pair. The hosted service received each unchanged control only once, with five of six passing. There is no paired hosted comparison for these controls. All 24 local and 18 hosted calls completed. There were no retries. The planned adoption rule required no lost correct answers on either model. It failed.

## Independent checks

From the repository root with Python 3.11 or newer, run the following commands. No model or network access is needed.

```sh
python3 -ISB tests/document-references/design/validate.py
python3 -IB tests/document-references/prepare.py
python3 -IB tests/document-references/score.py | cmp - tests/document-references/summary.json
```

[Local responses](local.ndjson), [hosted responses](hosted.ndjson) and the [detailed result](summary.json) include the failures. The hash of each reconstructed body is checked against its observation. Reproduction verifies all frozen inputs and recomputes the paired results. These local digests do not independently attest to a provider's behavior or server revision.

The hosted run used the [chat API](https://api-docs.deepseek.com/api/create-chat-completion/) with thinking disabled, temperature zero, `tool_choice` set to `none` and a limit of 128 output tokens. No live tools were available to execute during collection. The private transport wrapper is excluded. To run a fresh local comparison, use the [local companion](../../examples/local-text/README.md) and the same pinned binaries as the history trial. The script checks request hashes and uses a private Unix socket. It refuses to replace an existing output file.

```sh
python3 -IB tests/document-references/local.py . "$ENGINE" "$MODEL" fresh-local.ndjson --run
```
