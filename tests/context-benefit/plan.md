# Longer history and answer accuracy

Plan frozen before reading any model output. A separate author writes 18 previously unused fictional conversations and a separate grading key. No changes to the questions, keys, prompt, model or policy after generation begins.

## Question

If the same model can be accessed with two different history limits, can Vey preserve enough information to solve more tasks without permanently changing the default model? Assess the same problem under three conditions.

| Arm | Preferred total window | Longer option | Default input ceiling | Output cap |
| --- | ---: | --- | ---: | ---: |
| S | 1,024 | Off | 3,072 | 128 |
| R | 1,024 | On, authorized for this turn only | 3,072 | 128 |
| W | 4,096 | Already selected, routing off | 3,072 | 128 |

Both candidates use the exact same local Qwen3 0.6B Q8 weights, OpenAI-compatible codec, instructions, medium effort setting, temperature zero and one text response. Synthetic endpoint labels simulate opted-in providers with different declared windows. An in-memory host captures the real Apple model request from the local SQLite conversation. It cannot open those endpoints. The local inference companion receives only the captured completion body via a private Unix socket. No model is trained and no hosted account is involved. This setup tests delivery of history and its effect on the answer, not output from a million-token model. A production same-device chat must never be routed to an external service.

Store the whole conversation first and expose one active question to the agent. Use automatic full-turn compaction on all arms. Disable separate notes, earlier-exchange lookup, attachments, research, cross-chat memory, web search, tools and external narration. Keep provider context controls independent of any gateway truncation. All prompts must fit the inference engine natively. Record any backend overflow or error without retrying that sample. If the runtime cannot start at all, resolve the setup before generation. Serialize all projections before grading. The key is never indexed, forwarded or used during generation.

## Outcomes

Cycle through all six permutations of S, R and W three times, keeping each conversation together. Generate all three answers even if the larger input bodies match. Never use prefix caching. Primary outcome is exact normalized short-answer accuracy over all 18 tasks, with the prespecified alternatives accepted. Normalize Unicode NFKC and trim surrounding whitespace, compare case-insensitively, and permit one final sentence terminator. Do not extract a convenient answer from an explanation. An incomplete or unavailable answer fails. Report totals, per-case wins, ties, losses, and subgroup scores for early, combined, recent and unknown. Also record exact delivery of the original witness messages, request sizes, observed tokens, and elapsed inference time. A witness is present if its entire original text occurs in one of the transmitted messages. Record any extra text or omission separately.

Compare R with S before W. An observed net benefit on these cases requires more correct R answers than S, no net loss on recent or unknown questions together, and additional preserved witness text in at least one improved answer. R versus W controls for manual use of the larger window. Identical requests do not prove exact answer equivalence when kernels are nondeterministic. Record all disagreements, including regressions. No universal superiority or model-intelligence claim follows from a small, authored set. Report costs and limitations even if the target is met.
