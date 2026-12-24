# Independent audit of the D-series collection

**Automatic lookup matched an already pasted note.** Both answered all nine arithmetic questions and all nine controls correctly. The predeclared improvement over pasting was not met. A ceiling tie cannot establish equivalence.

| Paired comparison | First correct | Second correct | Wins | Losses | Both right | Both wrong |
|---|---:|---:|---:|---:|---:|---:|
| Automatic vs pasted, arithmetic | 9/9 | 9/9 | 0 | 0 | 9 | 0 |
| Automatic vs pasted, all | 18/18 | 18/18 | 0 | 0 | 18 | 0 |
| Automatic vs direct, all | 18/18 | 5/18 | 13 | 0 | 5 | 0 |
| Expanded calculator availability vs automatic, exploratory | 7/8 | 8/8 | 0 | 1 | 7 | 0 |

Automatic retrieval exposed the complete matching note on all 12 questions requiring it and all three missing-field controls. The three self-contained prompts triggered no searches. Twelve gains over direct involved required evidence. The thirteenth, D17, was a correct abstention after direct hit the output cap. Direct gave 11 other abstentions on omitted but answerable facts and two correct abstentions on missing fields. D12 and D17 each exhausted 1,024 output tokens with empty public text. **No response asserted a quantity when evidence was absent.** No alternate spelling changed a score.

Automatic offered calculation on D12 and D16, invoking it only on D16. The variant invoked it on six of eight cases. All seven calculator results matched the key. The variant's single loss, D05, received the correct note and returned 34065 instead of 30465 without invoking calculation. The data cannot attribute that miss to calculator execution or establish a causal effect of offering it.

On the nine arithmetic tasks, automatic took 20 requests, 11,123 input tokens including 6,400 reported cache hits, 1,597 output tokens and 21.832 seconds total. Pasting took nine requests, 1,241 input tokens, zero reported hits, 1,330 output tokens and 11.999 seconds. Median elapsed times were 2.367 and 1.300 seconds. These exclude human note selection. Small synthetic tasks with explicit slugs, different system prompts and unequal call budgets limit generalization.

## Same-batch passage experiment

The offline verifier counted newly disclosed results once, excluding copies of prior messages in later requests. Of 39 titled passages from 37 searches, 13 were exact same-batch repeats, eight of 26 for automatic and five of 13 for the variant. Twelve repeated whole results. In D02 the second result repeated the target and added two distinct notes. Dropping that entire result would lose information. D07 automatic repeated a passage **across** rounds and was left intact.

Replacing each repeated title-plus-body with a scoped pointer such as `[same as c1.1]` preserved each tool reply, call ID and rank. Expansion reproduced every original document payload byte for byte. Newly disclosed document content fell from 9,312 to 6,352 UTF-8 bytes, a 31.8% reduction. This simulation establishes recoverability on these data alone. It cannot predict model comprehension, token savings or latency.

**Next test.** Freeze four fresh paired continuations covering a complete repeat, a mixed result, identical body text from distinct sources, and a later-round repeat. Vary only same-batch pointers, retain provenance and order, and counterbalance which version runs first. Require exact reconstruction, unchanged control payloads, no lost correct answers or new unsupported quantities, and fewer measured aggregate prompt tokens on the two repeat cases. Reject the change on any failure. A pass warrants a larger trial.

## Reproduction

Run `python3 -B verify.py` from this folder. The verifier reads only the frozen design cases and key, plan, collection and request ledger. It checks their digests, the scheduled order, all 62 attempts, 93 requests and 47,789 reported tokens. It grades complete whole responses after outer whitespace trimming and keeps length failures in the denominator. It also prints arm totals and the IDs behind each tool diagnostic.
