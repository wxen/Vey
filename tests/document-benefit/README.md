# Can local tools replace a manual document lookup?

In 18 fictional tasks on 24 December 2026 UTC, automatic document access delivered **18 correct answers**, matching a user who had already found and pasted the right note. A direct request with no access to the library answered five correctly. The automatic route took more requests, more input and more time at the model endpoint. This experiment did not measure a person's time finding the right note.

## Protocol

A separate author prepared 45 short approved notes and 18 questions in English, Chinese and Japanese. Each case has a fresh two- or three-note library. Alternate project numbers are deliberately similar. The [design and key](design/README.md), [protocol](plan.md), [manual inputs](manual.json) and [local freeze record](collection.json) document the order of work. The timestamps are local records. No external registration was made.

We used one configured [DeepSeek chat endpoint](https://api-docs.deepseek.com/api/create-chat-completion/) with model ID `deepseek-flash`, native low effort, enabled thinking, default sampling, a 1,024-token limit per model request and no streaming. Calls were sequential with no retries. The six orderings of the primary three conditions each occurred three times. All 93 model requests returned HTTP 200. Two direct requests, D12 and D17, stopped at the output cap and failed grading. The service did not report an immutable model revision.

- **D** sends the question alone. **P** sends the exact matching title and body first, including an incomplete note on missing-fact tasks. The three self-contained controls use the same question in D and P, each in a separate request.
- **A** uses [Vey 1.4.0 build 9](https://github.com/wxen/Vey/tree/99b52ee60d3a1296eb252008babfa1bfa58c4994) with its normal instruction, tool selection, SQLite library, tool runner, evidence checks and response parser. The [Swift host](Driver.swift) has networking denied and substitutes only the transport and credential reader. A separate process sends model bodies to the one endpoint. The app never sees the key, manual selection or scoring metadata. External tools, personal data and other models are excluded. The model can choose whether to request documents. Allowed excerpts from synthetic notes therefore leave the device for that endpoint.
- **C** is an isolated test variation. In the eight arithmetic tasks where the normal selector omitted the calculator, it makes that tool available alongside the document finder. The test does not ask the model to use it. All other request fields match A on the first step. This arm is absent from the delivered application.

## Recorded outcomes

| Condition | Exact | Arithmetic / 9 | Extract / 3 | Self-contained / 3 | Unknown / 3 | Requests | Input | Cached input | Output | Median ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| D · direct | 5/18 | 0 | 0 | 3 | 2 | 18 | 1,352 | 0 | 4,002 | 1,086 |
| P · manually selected | 18/18 | 9 | 3 | 3 | 3 | 18 | 2,293 | 0 | 2,199 | 1,054.5 |
| A · automatic | 18/18 | 9 | 3 | 3 | 3 | 35 | 19,345 | 10,496 | 2,712 | 1,882.5 |

Input includes the cached subset. Output uses the API-reported completion count. Timings start just before the first model request and include subsequent local tool work, transport and short host bookkeeping. They exclude library preparation, user selection, app startup and process launch. The automatic path changes system instructions, schema, input and total compute. The direct model's 13 completed UNKNOWN responses were reasonable abstentions in the absence of facts. A missed task and a fabricated quantity are distinct outcomes.

- **Primary comparison.** On the nine arithmetic questions A and P both passed all nine. All nine other scores also tied. We found no accuracy gain over manually providing the correct evidence.
- **Value of access.** A beat D on 13, tied on five and lost none. Exactly 12 wins required previously unavailable facts. The thirteenth was D17, an unanswerable question where D hit its length cap. Automatic lookup was requested on all 15 note-related questions including the incomplete notes. The reference document appeared on all 15. The three self-contained tasks triggered no lookup. This supports delivering selected local capabilities on these tasks.
- **Disclosure cost.** A made 24 document calls across 15 questions. In nine questions the same note appeared more than once. On D02 a broad parallel query also exposed two unrelated fictional project notes. The correct final answer conceals that extra disclosure. The exact arguments and result messages are present in the trace. The user may prefer manual attachment when keeping the context narrow matters.
- **Calculator experiment.** On the eight paired tasks, A passed 8/8 using 17 requests and a 2,188.5 ms median. C used the calculator on six, passed 7/8, used 22 requests and had a 2,796 ms median. C lost D05 and tied the other seven. The assistant did not call the calculator on D05 and returned 34,065 instead of 30,465 for 138 × 247 − 3,621. This single difference cannot establish that offering a calculator caused the error. We retained the existing selection policy.

The three planned comparisons therefore gave one positive result for additional access. The manual and extra-calculator superiority criteria were unmet. The small synthetic task set, easy identifiers, answer ceiling and sampling variation limit inference. There is no evidence here for higher intrinsic reasoning ability or a general quality ranking across commercial clients, image or video services.

An [independent reconstruction](audit/README.md) reads the original case data and trace without using the primary scorer or its totals. It locates eight same-batch repeated passages in A and five in C. Another repeat crosses a batch boundary. Replacing all 13 same-batch repeats with references could save 31.8% of the newly transmitted document text on these records. This byte count excludes the rest of the request. No reference substitution took place in the actual trials.

## Reproduce the checks offline

The [public trace](collected.ndjson) includes the inputs and messages for scoring, visible answers, normalized tool identifiers, arguments, results and usage. The [per-call audit](attempts.ndjson) records times and status. The [scorer](score.py) treats each attempt as one task. It checks the order, token accounting, manual text and tool calls. It compares JSON arguments after decoding, since the SDK removes insignificant whitespace. Exact grading uses the whole trimmed string. No alternative spellings added a pass. [Per-task marks](marks.json) and [totals](summary.json) include the two incomplete outcomes.

The transport and account credentials are private. Model continuation fields are used transiently by the API during the same tool conversation. The [replay](replay.mjs) uses a placeholder for any such field and checks equality of the visible projection, including tool outputs. It cannot reconstruct private reasoning, validate an unredacted HTTP stream or prove that a public endpoint would return the same answer on another day. The source digests in the freeze record are checkable. Digests of the private wrapper and local binaries are included for provenance.

Run from the repository root with Python 3.11 or newer. The scorer needs no API, keys or SDK downloads.

```sh
python3 -IB tests/document-benefit/design/verify.py
python3 -IB tests/document-benefit/audit/verify.py
python3 -IB tests/document-benefit/score.py | cmp - tests/document-benefit/summary.json
```

To replay through the original Apple host on macOS with Xcode and Node.js, supply the matching source tree and a new output directory. The build checks the [source digests](inputs.sha256) first. Use the pinned commit as the first argument if a later client revision has changed.

```sh
bash tests/document-benefit/build.sh "$PWD" "$PWD/.document-hosts"
node tests/document-benefit/replay.mjs .document-hosts
node tests/document-benefit/replay.mjs .document-hosts tests/document-benefit/collected.ndjson
```

The first Node command exercises synthetic tool calls. The second replays the 62 observed conversations without contacting a model.
