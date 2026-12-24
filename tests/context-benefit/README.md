# When keeping more history helped

Vey recovered all the needed evidence for 12 more questions. The answer score went up on one model and stayed flat on the other. Giving the same evidence to a human-selected long-context endpoint produced equally good answers in this test.

## Two experiments on 24 December 2026 UTC

We used 18 [fictional dialogues](design/README.md) in Chinese, English and Japanese. Nine questions need an early observation, three need two observations, three need only a recent one and three have insufficient information. A separate author created these questions and the [answer key](design/key.json). The key is absent from the SQLite fixture, model requests and local retrieval index. The [initial plan](plan.md) and [follow-up](replication.md) have local timestamps and digests. These files document the order of work. They have no third-party timestamp attestation.

The [Apple harness](Project.swift) stores the entire dialogue first. It intercepts the real outbound message arrays before networking. **S** declares a 1,024-token total window. **R** starts with that same preference, accepts one 4,096-token alternative and uses it for this turn. **W** selects that larger window manually. All use a 3,072-token input ceiling and a 128-token reply cap. Across the 15 answerable questions, S transmitted every necessary witness for three and R and W for all 15. The 18 serialized requests totaled 35,785 bytes in S and 83,051 bytes each in R and W.

The local run used Qwen3 0.6B Q8 through the [text companion](../../examples/local-text/README.md) with CPU inference. All 54 attempts finished. The follow-up used the same questions after seeing the local result. It sent only synthetic text to the [DeepSeek chat API](https://api-docs.deepseek.com/api/create-chat-completion/) using the configured `deepseek-flash` ID and disabled thinking. For the hosted comparison **D** is the direct, full original transcript with no Vey system instruction. Every D message array exactly matches R after removing the leading system message. There is no separate paid W arm. R and W inputs were identical. All 54 hosted requests finished on the first attempt. All six arm orders occurred three times per experiment.

| Model and input | Exact out of 18 | Early / 9 | Combined / 3 | Recent / 3 | Unknown / 3 | Input tokens | Output tokens | Median ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Local S | 2 | 0 | 0 | 0 | 2 | 7,655 | 304 | 1,556 |
| Local R | 2 | 1 | 0 | 0 | 1 | 18,386 | 317 | 3,871.5 |
| Local W | 2 | 1 | 0 | 0 | 1 | 18,386 | 317 | 3,884.5 |
| Hosted S | 6 | 0 | 0 | 3 | 3 | 7,055 | 36 | 786.5 |
| Hosted R | 18 | 9 | 3 | 3 | 3 | 17,031 | 39 | 925 |
| Hosted D | 18 | 9 | 3 | 3 | 3 | 16,203 | 39 | 943 |

All responses were graded as whole strings against the original alternatives, allowing Unicode normalization, case folding, trimming and one final terminator. Some local answers contain the correct number in an explanation and still fail the requested format. We did not selectively extract values after seeing responses. Hosted usage totaled 40,403 tokens with zero reported prompt-cache hits. The durations include the inference call and response handling. They exclude user confirmation, input reconstruction and any app launch time. Hardware, templates and services differ between experiments. Cross-model timing comparisons would be misleading.

## What changed

- **Local R vs S** improved H09 but lost H11, with 16 ties. The small model answered an unanswerable question with an unrelated time. It missed the prespecified target. All 18 R and W answers matched.
- **Hosted R vs S** improved 12, tied six and lost none. Each gain coincided with a newly transmitted witness. H08 asked how many blue stickers remained. S saw that 17 had been used and answered UNKNOWN. R also saw the original 56 and answered 39. In H18 the short answer was 72, the full answer 73. R met the prespecified target.
- **Hosted R vs D** returned identical answers on 18 of 18. Forwarding the complete transcript manually was sufficient. The data support recovering missing evidence under a restrictive client budget. They do not demonstrate a better underlying model, a generally superior system prompt, an advantage over a full-context native app or higher visual quality.

These small limits simulate different access tiers on the same model. Real alternatives can differ in tokenization, price and behavior. No live million-token request was sent. The [large serialization checks](../../docs/context-windows.md) answer a separate engineering question. Twelve of 18 cases were intentionally sensitive to an early cutoff. This choice, the small sample, repeated task set, strict answer format and one attempt per arm limit generalization. Treat all counts as descriptive.

## Recheck offline

From the repository root with Python 3.11 or later, run the following commands.

```sh
python3 -IB tests/context-benefit/design/verify.py
python3 -IB tests/context-benefit/score.py | cmp - tests/context-benefit/summary.json
python3 -IB tests/context-benefit/verify.py | cmp - tests/context-benefit/hosted-summary.json
```

[Raw local answers](observed.ndjson), [raw hosted answers](hosted.ndjson), the [54 captured local bodies](projections.json) and [hosted request digests](replication-lock.json) let a reader reproduce the scores and check the schedule. The verifier reconstructs every hosted body with the original wire field order. The private transport wrapper is excluded. Its historical digest is informational. No account, key or live API is needed for verification.

To regenerate the 54 pre-network bodies on macOS with Xcode, choose a new output directory. The test runs with networking denied. Use this source revision when comparing the historical file. Later changes to prompts or history selection can intentionally change those bytes.

```sh
bash tests/context-benefit/project.sh "$PWD/.history-review"
cmp .history-review/projections.json tests/context-benefit/projections.json
```

For a new local inference run only, install the companion requirements and supply its pinned model and llama-server executable. The collector refuses to overwrite a previous attempt. Without `--run` it checks the inputs and exits. Use a fresh copy of the generated folder for each new experiment. New times can differ.

```sh
python3 -B tests/context-benefit/collect.py .history-review --engine "$ENGINE" --model "$MODEL" --run
python3 -IB tests/context-benefit/score.py .history-review
```
