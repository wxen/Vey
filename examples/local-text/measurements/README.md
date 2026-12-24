# When does a smaller prompt improve a reply?

On this Mac, retrieving a few notes instead of sending a whole synthetic list reduced local inference time. It also removed facts from three Japanese requests. The stronger hosted model failed exactly those three lookups. A revised retrieval policy recovered the evidence, while the small model still failed several exact-format instructions. Keep the context visible to the reader and verify the result.

## Independent notebook set

A separate author prepared the [18 questions and 429 synthetic records](../tests/holdout/cases.json) before either arm ran. Each language has six cases including two with no supported answer. The [protocol](../tests/holdout/protocol.md) specifies one exact case-sensitive answer after trimming outer whitespace. Missing fields require the literal UNKNOWN. A target-word match is a diagnostic only. In particular a word can occur in an incorrect sentence.

The test host used [Vey 1.2.0 source](https://github.com/wxen/Vey/tree/255203b86772785e0c573791795f99a93779906f), the actual Apple agent preparation, C++17 SQLite store and provider builder, then a single nonstreaming chat call. There was no other history, tool, search or fallback. Inline placed all note bodies before the same question. Retrieval saved them as separate enabled unpinned records in an isolated database. The order alternated by case. The local service used Qwen3 0.6B Q8_0 with Metal, an 8,192-token context and Q8_0 key and value caches. The caller selected temperature 0, Auto and a 64-token output cap.

| Route | Exact | Answerable | Absent | Contains target | Input tokens | Output tokens | Median time |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Inline | 2/18 | 1/12 | 1/6 | 12/18 | 6,873 | 275 | 279.5 ms |
| Retrieved | 4/18 | 2/12 | 2/6 | 12/18 | 2,129 | 149 | 95.0 ms |

H06 and H07 improved, sixteen tied and none regressed on the exact score. Chinese improved from 1/6 to 2/6, Japanese from 1/6 to 2/6 and English stayed at 0/6. All replies completed. The small model remains an unreliable exact-output engine. Retrieval reduced reported input by 69.0%. Median preparation went from 1.06 to 1.23 ms. Total elapsed time starts after database seeding, includes preparation and ends at the completed local HTTP response. It excludes engine startup, UI rendering and model downloads.

H03, H08 and H17 were missing their target values from the retrieved prompt. The location of a Japanese answer-format clause and a capitalized fallback word interfered with candidate selection. The later Japanese filter was a separate diagnostic on these known questions. In [the local replay](qwen-recheck.ndjson), all 12 needed values reached preparation. The retrieved exact score dropped to **3/18**. H06 had a related note for the location but still lacked the host name. Its response contained UNKNOWN together with other text. Target presence rose to 15/18. The same score does not follow automatically from better factual recall.

## Hosted follow-up on the same examples

The [additional plan](astra-plan.md) was registered after the first local measurements. The Apple client used Responses with GPT-6.3 Astra through an operator-selected HTTPS proxy. Auto, a 1,024-token output limit and default provider sampling apply to both arms. No person’s notes or conversations were used. Only synthetic text was sent. One request was made per condition with no automatic retry.

| Condition | Exact | Input tokens | Output tokens | Median time |
| --- | ---: | ---: | ---: | ---: |
| Inline, 18 requests | 18/18 | 7,313 | 146 | 2,012 ms |
| Original retrieval, 18 requests | 15/18 | 2,027 | 118 | 2,102 ms |
| Changed retrieval requests only, 4 requests | 4/4 | 595 | 25 | 2,094.5 ms |

The original retrieval lost H03, H08 and H17. All were Japanese. The [second projection](astra-retrieved-recheck.ndjson) changed four request digests. H06 still answered correctly. H03, H08 and H17 recovered. Combining fourteen unchanged results with four new responses gives 18/18 with **four** new calls. The hosted test used 40 calls in total. It cannot isolate model randomness or prove a speed advantage from fewer tokens. The [observations](astra-control.ndjson) omit keys, native private state and generated prose.

## Depth settings on the small model

The [original notes run](scores-holdout-auto.ndjson) selected high effort on five inline messages and none of the retrieved messages. A post-hoc pass tested all other Vey presets on the same examples. The model alias has no native effort field, and the local server disables its own thinking mode. These settings change instructions and selection policy.

| Setting | Inline exact | Retrieved exact | Cases losing an exact pass after retrieval |
| --- | ---: | ---: | --- |
| Auto | 2 | 4 | None |
| Low | 8 | 8 | H08, H12, H17 |
| Medium | 3 | 4 | H04 |
| High | 2 | 2 | None |
| Max | 2 | 2 | None |

The Low tie conceals gains and losses. Do not infer that a lower setting is better for other tasks. Each score is out of 18. The [complete summary](summary.json) includes gains, losses, truncations, missing evidence and language counts.

## Longer lists

The initial [table diagnostic](../tests/recall.py) moves one item to the start, middle or end of lists with 24, 115 or 315 entries, in three languages. A plain model call without Vey instructions returned an exact answer on 13 of 27 prompts using either standard or Q8 caches on Metal. On CPU with Q8 it returned 14. These are the cases used to design the notebook follow-up. They are not an additional holdout.

| Setting and input | Exact /27 | Target present /27 | Cut off | Input tokens | Median |
| --- | ---: | ---: | ---: | ---: | ---: |
| Auto, inline | 4 | 18 | 7 | 69,465 | 1,638 ms |
| Auto, retrieved | 9 | 27 | 0 | 3,222 | 214 ms |
| Medium, inline | 4 | 19 | 3 | 68,979 | 1,163 ms |
| Medium, retrieved | 9 | 27 | 0 | 3,222 | 214 ms |

The fixed Medium pass was specified in [the run plan](notebook-conditions.md) when Auto selected different effort levels. All exact gains were on Chinese prompts. The model did not meet the strict format in any English or Japanese table case with Vey instructions, even when the correct digits were present. These synthetic examples show why token savings, recall and adherence must be measured separately.

## Resource decisions

On the test Mac, the initial Metal process reached a sampled resident size of about 1,663 MiB. Retaining all 8,192 positions with Q8 cache entries reduced that to about 1,246 MiB. The adapter was about 41 MiB. A 4,096-position full-precision cache saved a further 35 MiB. The Q4 cache trial reduced memory further but produced no exact match on 14 small checks. Ten outputs contained unexpected formatting markers. The Q4 option is excluded. CPU-only Q8 was slower. See [resource samples](resource-samples.json) and [launcher checks](launchers.json).

These are sampled process resident sizes, not entire-device memory, peak GPU allocations or simultaneous measurements with the audio stack. Separate startup measurements varied with filesystem and driver caches. The successful combined test used a public FLEURS recording, the local recorded-clip adapter and the local chat service. It did not perform speech synthesis, use the microphone or assess live call quality.

## Reproduction

Use the pinned revision and the [setup guide](../README.md). The score check needs only Python 3.11 or newer. The other commands use the Mac client toolchain and a running local service. Set LOCAL_KEY to the **file path**, never the key value. From the repository root:

```sh
python3 -IB examples/local-text/measurements/score.py
bash examples/local-text/tests/run.sh notes auto < "$LOCAL_KEY"
bash examples/local-text/tests/run.sh notes low < "$LOCAL_KEY"
bash examples/local-text/tests/run.sh long medium < "$LOCAL_KEY"
python3 -IB examples/local-text/tests/recall.py < "$LOCAL_KEY"
```

All test fixtures are synthetic. The local harness connects only to the specified numeric loopback port. No script in this directory replays paid calls. Source revisions, machine-specific optimizations, system libraries and runtime settings can change the measurements. Recheck your own workload before relying on this setup.
