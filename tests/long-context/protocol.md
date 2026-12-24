# Frozen long-context protocol

## Decision rules

1. Count a user goal as solved only on a complete reply with the exact expected integer. Count a literal `UNKNOWN` separately. It is an appropriate abstention when a required fact is missing. A specific answer from incomplete evidence is marked unsupported even if lucky. Include incomplete responses and format failures in all denominators.
2. Assess memory against the 4,096-budget no-memory arm in the same provider, task and repetition. Treat it as a candidate default only if it loses no solved matched cases, recovers at least two of four old-fact comparisons without losing another, produces no unsupported specific answers, and keeps median provider input within 15% of plain compaction. These are study thresholds only. Passing would justify broader tests, not automatic deployment.
3. For offline selection, require preservation of every current fact before comparing prepared size or speed. A supported lower budget wins over increasing the context for an already complete request. Extra historic material has no value when it only duplicates visible facts. Keep original history locally and do not recover across a private or disallowed scope.
4. Treat a 16 ms warm p95 as a desktop scheduling signal. A result over one frame is a reason to keep the operation off the UI thread. It is not a mobile performance guarantee.
5. No study outcome authorizes a change to the released prompt, application, service configuration or SDK. Preserve adverse results. No re-rolls or replacements.

## Controlled text calls

Use the fixed scenarios in `cases.json`. Each source contains 112 prior user/assistant pairs plus the final question. The source includes superseded facts, homonyms, expired rates, corrections and deterministic unrelated messages in three languages. Synthetic saved notes copy earlier user statements verbatim. No model receives classifications, relevance labels, timestamps, expected answers or a scoring rule. No tools, external documents, other user histories or generated summaries are used.

- **Full** uses the shipped SDK with a 65,536 estimated-token allowance so that all 225 messages survive.
- **Compact** uses the same input transcript and a 4,096 estimated-token allowance, without memory.
- **Recall** uses the same 4,096 allowance and a bank of 96 synthetic saved notes. It uses the released low-depth ranking, including the two-note limit. Relevant and stale notes duplicate facts already present in the canonical source. Unrelated notes exist to exercise retrieval.
- To isolate the evidence presentation, all arms send the same SDK-generated contextual system string for their case. The full arm would otherwise omit the one sentence about interpreting quoted background. Preserve all other prepared message content.
- Three matched scenarios put every relevant, obsolete and competing fact near the end. Check that all three model inputs contain those exact statements. Additional occurrences and intervening filler may differ. Run each twice with DeepSeek Flash.
- Two recovery scenarios put two required facts far from the question. These contrast projections of the same original history. If the model-visible facts differ, outcomes measure availability plus model behavior and are reported separately from matched reasoning. Run each once on DeepSeek Flash and once on GPT-6.3 Astra.
- The total budget is 30 requests, including failures. Use the same service binding and route for an entire provider. Request low effort on Responses and disable thinking on DeepSeek to match the low-effort client test. Use a 160-output-token cap, provider-default sampling and independent requests. No retries or alternative keys on failure.
- The six matched blocks cover all six permutations of the three arms, with reversed order on the second observation. The remaining four blocks use two orders and their reversals. Issue calls sequentially. The deterministic scorer receives only answer text, expected integer, completion and evidence availability.

## Offline measurement

Measure the released C++17 SDK with 112, 512, 2,048 and 4,096 prior pairs. Include all-transcript runs, the recent-page pattern, cross-chat recall, an old checkpoint and a separate query-aware host simulation. Record message retention, lexical evidence coverage, obsolete and foreign notes, serialized size, p50 and p95 SDK preparation latency, CPU time and peak process RSS. The host simulation may use a user-selected topic tag to retrieve prior user rows. It cannot inspect the answer key or relevance labels. Extra metadata assumptions must be identified.

The oldest 80-message boundary is an input-selection test. It is independent of how many model tokens are available. Test currency and scope errors with synthetic dates, IDs and note banks. Keep exact-answer comparisons separate from evidence transport and retrieval. These tasks do not directly measure private reasoning, official client parity or a general intelligence ceiling.
