# Repeated document experiment

Prior document traces showed 13 repeated passages in a single batch. This small follow-up uses entirely new [fictional records](design/README.md). The first comparison tests the cost of replacing an exact repeat inside one batch. The second checks whether final answers still use the information. The protocol and request bytes will be fixed locally before observing any answers.

## What changes

Each question has its own library and one or more scripted search batches. Preserve search order, tool requests, result IDs and the rank of every passage. A uses literal results. B replaces a title and text only if the same record ID, title and unmodified UTF-8 body already occurred in this batch. Use the first local call ID and one-based rank, e.g. `[same as c1.1]`. No body-only comparison, trimming or substitution across batches. Preserve identical source text under distinct identities. Capture structural equality after expansion per passage, preserving all boundaries. Do not parse arbitrary document text for references. An in-memory index supplies the positions of replacements. Identical content with a different record ID must remain literal even if the visible bytes match.

These are prepared model continuations with script-authored calls. They measure interpretation of already available local results, not search success, real-time API tool selection or app behavior. Use the released Vey document study's system text and document finder schema. Turn off further tool generation and cap answers at 128 output tokens. Hold all fields except the repeated passage constant within each pair.

## Samples and stopping rule

There are six changed pairs and six structurally identical controls in three languages. Alternate the arm sent first among changed pairs in file order, starting with A. Alternate the controls separately. Run locally on Qwen3 0.6B Q8 CPU through the same companion with prefix caching disabled and temperature zero. Generate both arms on all 12 cases. Also use deepseek-flash via its direct chat API, temperature zero and thinking disabled. Send both changed arms but only one copy of each identical control to the hosted service. Count that observation once. Keep all cases and all answers. Do not send grades, keys or real content.

No retries. A provider HTTP 4xx, missing usage or loss of isolation halts the hosted run. Stop after two other transport failures or 18 hosted calls. Check reported prompt plus completion usage before the next request and stop above 40,000 tokens. No incomplete provider run can pass. Host initialization and synthetic dry runs without any task answers may be fixed before collection.

## Decision rule

Compare the whole trimmed answer literally to the original ASCII answer key. A partial, missing or verbose response fails. Count wins, ties and losses on changed pairs separately for each model. Count any unsupported assertion of a number when the correct answer is UNKNOWN. Report input tokens, completion tokens, cache hits when available and median elapsed inference time separately. Report raw payload sizes and savings at both the result level and the full request level. Do not infer an effect on latency from these samples.

A candidate passes this screen only on exact reconstruction, byte-identical unchanged controls, complete runs, fewer aggregate input tokens on changed pairs for each model, no lost correct answer and no new unsupported number. Passing is insufficient for release. A failure keeps literal transmission as the default. A ceiling tie cannot prove general equivalence. Any consequent policy change requires a fresh evaluation of limitations including identifier length, malformed documents, multiple concurrent exchanges and real tool selection.
