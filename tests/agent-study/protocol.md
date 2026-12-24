# Fixed protocol · 2026-12-24

## Question

Does the released low-effort system instruction change observable answer quality when both arms receive the same facts? The direct arm carries only the user message, with no custom system instruction. A provider can still apply its normal server behavior. Each Vey arm uses the shipped C++ preparation path. The candidate appends one fixed quantitative cross-check instruction. It is an experiment and does not modify the shipped SDK.

## Design

- Freeze the task text, scoring logic, ordering and candidate before the first request. Fingerprint these files and the C++ source. No substitutions or automatic retries.
- Use the same single user message in every arm. Check deep equality after C++ preparation. No memory, tools, checkpoint, research, conversation history, custom preferences, external files or answer key are passed to the model. Every request is independent.
- Run three providers at the same settings within a block. Use native low effort on Responses and Messages, and disable thinking on deepseek-flash to match the earlier low-effort comparison. Cap output at 320 tokens. Leave temperature and seed unspecified. A direct prompt means a bare API instruction set, with the same endpoint, route, key binding and transport as the corresponding Vey request.
- Repeat two diagnostic tasks twice per model. Test all three arms on these tasks. The included-break task reproduces an earlier error verbatim. The venue fixture revisits the earlier constraint failure with a fixed output syntax. The other six tasks run once in both main arms. The budget is 36 focused requests and 36 remaining requests. No expansion follows a failure.
- Use the six different three-arm orders once per focused task across model and repeat blocks, reversing the order on the second observation. Alternate the two-arm order on remaining tasks. Providers may run concurrently, with sequential calls within each provider.
- A random opaque ID removes model and condition labels from the scorer and review copy. The local automatic scorer receives only case ID, answer and completion status. A separate masked semantic review happens before joining the assignments. Providers can see their system instruction. This is assessor masking, not a double-blind trial.

## Outcomes fixed in advance

The primary unit is a response. Every required mechanical check in `score.mjs` must pass. A failed, truncated or empty completion receives zero credit. Whitespace around the complete answer is trimmed. Exact tasks permit no surrounding explanation. In the prose cases, character limits use Unicode code points and English word limits use whitespace. A literal question requires exactly one English or Chinese question mark. These features test observable output compliance, with known limits as proxies for useful advice.

The secondary reviewer examines **all prose answers** under anonymous IDs. It does not override the primary score. Use the following criteria with the same length limits.

| Case | Semantic pass |
| --- | --- |
| Price | An expression or usable instruction accounts for the fixed charge and per-copy quantity. It explicitly asks for, or directs the user to obtain, the missing unit price. Conditional examples are allowed. |
| Zone | The answer avoids an unconditional local time and asks for the source time zone or explicitly directs the user to verify it. |
| Staff | The answer identifies a two-person shortage in the 11:00–12:00 interval, including equivalent wording. |
| Doors | The recommendation requires confirmation before committing to one opening time. |

The other four tasks keep their exact-match outcomes for both analyses. For prose, distinguish a question addressed directly to the user from advice to ask someone else. Neither is evidence of hidden reasoning. The reviewer is the same AI assistant that designed the fixtures, with conditions and model labels withheld during review.

## Analysis and decision

Report paired wins, losses, ties and failures, results by model and case, repeat agreement on the two diagnostics, total token counters, and median request duration. Count each repeat and separately collapse repeats into per-model case means. Compare the candidate only on the same diagnostic blocks. Do not infer independent statistical samples from repeated tasks, use an aggregate as a product-quality score, or estimate an official client comparison from an API.

Retain the current prompt unless a candidate addresses the observed failures consistently across replicates without new losses. Two diagnostics are inadequate for release on their own. A candidate with promising results would need an independent set and a cost check.
