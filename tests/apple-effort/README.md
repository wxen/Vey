# Model Lab effort checks

Run these commands from the Vey root with Xcode installed.

```sh
bash tests/apple-effort/run.sh > matrix.tsv
bash tests/apple-effort/run.sh ios
bash tests/apple-effort/run.sh simulator
```

Set `VEY_EFFORT_PROGRESS=1` to print compile stages and profile positions to standard error. The matrix on standard output stays byte-for-byte comparable with `matrix.tsv`. The Apple workflow bounds this step to ten minutes so a stalled fixture cannot occupy the job indefinitely.

The first command runs a macOS executable linked against the vendored C++ provider, agent and tool adapters. The other commands type-check the iOS device and simulator targets without starting a simulator. The harness compiles the actual model comparison view and settings code with in-memory transport, navigation and credential substitutes.

The table prints one row for each of 38 model and endpoint combinations. The first five columns after the path show the emitted field with instructions off. A dash means the field is absent. The final column shows Auto with Vey instructions enabled for the same short prompt. The executable validates all five levels with instructions both on and off, for 380 cases. Every case compares preview fields, serialized body, response metadata and JSON export. Synthetic stream tests split the final usage event across several byte boundaries.

The native projection is a request setting. Provider acceptance, billing, model availability and the quality of an answer require separate evaluation. These tests use no service credentials or live requests.

The pinned [model table](matrix.tsv) records only request parameters. Review [the provider contract](https://github.com/wxen/ai-providers-sdk/blob/1faae625ec316012888937959e001c861c475b5d/docs/effort.md) before changing an expected value. For Auto, the fixture without Vey instructions defers to the provider. The same sample with preparation enabled selects medium. A new question can receive a different level.

One synthetic multi-turn check on 24 December 2026 UTC used GPT-6.3 Astra through Responses, Opus 5.6 through a Messages-compatible gateway, and DeepSeek Flash with a read-only tool offered or omitted. All four responses matched the expected two-word result. A separate DeepSeek Flash check picked the only requested box number from earlier visible text, issued one local fixture call and answered with the matching label. Both steps completed. A changed origin failed the exchange binding check. No access token or native continuation record is part of this test directory. This is a narrow availability observation. In particular, follow the provider's [history requirements](https://api-docs.deepseek.com/guides/thinking_mode/) when integrating a specific DeepSeek model.

The slider fixture checks a separate ordinary output limit using the serialized preview, without dispatching a model request. It covers a shared reasoning level with different caps, a custom cap, a small window, two conflicting aliases, a local model and a sustained budget. A local cap is an allowance. The model may finish earlier.
