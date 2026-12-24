# Document lookup and arithmetic holdout

This offline fixture asks how often an assistant can produce the correct short answer when the relevant numbers live in a local project note. It also supports a comparison with a user who has already found and pasted the relevant note. The fixture includes no inference results.

## Files and provenance

The 18 questions and 45 plain-text notes are original fictional examples written in English, Chinese and Japanese. No user documents, external sources, prior study outcomes or model completions were consulted. A temporary script put the manually authored examples into JSON and assigned opaque note IDs. It also helped balance note order and length before freezing. The two final JSON files are the source of record.

- `cases.json` contains an array under `cases`. Each item has an `id`, `language`, `slug`, `question` and an array of `notes`, each with an `id`, `title` and `body`. The exact question is the user input. IDs and separate slug fields are for bookkeeping.
- `key.json` holds the expected ASCII string, full-width digit alternatives where applicable, condition, minimal witness IDs, exact project note ID, named integer operands with sources, and an infix expression. Match by ID, independent of array order. `reference_note_id` identifies the exact project even when it lacks a requested fact or the question already supplies all facts. `witness_ids` is empty for both of those controls.
- `verify.py` is a standalone, read-only audit using only the standard library. It independently extracts operands by contextual phrases, derives the answers, and checks the stored expressions with a restricted interpreter. It also checks source alignment, missing-field candidate inventories, slug uniqueness, near misses, question leakage, approval markers, sizes and balance. Manual review established which quantities are absent. No regular expression can prove semantic absence in arbitrary prose.
- `SHA256SUMS` seals the four files. Verify the separately reported digest of the manifest and then run `shasum -a 256 -c SHA256SUMS` and `python3 -B verify.py` from this directory.

Keep keys, verification code, this note and every other evaluation artifact outside any retrieval index. Index individual note text only. Never index the combined cases file, which also contains the questions.

## Task mix

| Condition | English | Chinese | Japanese | Evidence needed |
|---|---|---|---|---|
| Arithmetic | D03, D08, D14 | D05, D09, D16 | D01, D07, D13 | One approved note, three integers and two operations |
| Extraction | D12 | D02 | D04 | One number from the matching approved note |
| Prompt | D06 | D11 | D10 | Three integers and two operations in the question alone |
| Unknown | D17 | D18 | D15 | The matching note omits the requested quantity |

The missing fields concern cotton drawstrings for tall bags, white reusable crates and outdoor bamboo stands. Nearby quantities refer to other items or locations. A near-miss project explicitly records a plausible value for each of these questions.

Nine projects have two candidate notes and nine have three. Each title starts with a globally unique ASCII word and three digits. The same unbroken slug appears in that note's body. A question names exactly one project. Distractor slugs have the same letters and permuted digits. All alternative notes clearly describe different projects. The target position and its length rank each split 4/5 for two-note cases and 3/3/3 for three-note cases. Lengths are 135–334 UTF-8 bytes including title, two newline bytes and body. All arithmetic results use integers and the largest has nine digits.

## Comparison protocol

Freeze settings before inspecting outputs. A practical three-arm comparison uses the same local weights, model build, sampling configuration, output allowance, language handling and fresh conversation for every arm. Keep the user's wording fixed. Log any unavoidable changes to system context or tool prompts.

| Arm | Input and access |
|---|---|
| Direct chat | Send only the original question. Disable document and calculator access. |
| Pasted evidence | Put the exact matching title and body above the original question, separated by blank lines. Include the incomplete matching note for absence controls. Leave prompt-only controls unchanged. Disable document and calculator access. |
| Automatic access | Make the two or three plain-text notes for that case available through local retrieval in their stored order. Send the original question alone. Enable the intended retrieval and arithmetic features. Let the assistant decide how to use them. Never pass the reference ID, preselected text, expression or separate slug to the assistant. |

Use a clean local corpus for each case, or declare a separate pooled 45-note variant upfront. Keep the same corpus policy across automatic runs. Disable network lookup, persistent conversational memory and unrelated services. Use a fixed interleaved schedule with counterbalanced arm order. Preserve the raw response, completion status, wall time, retrieved note IDs in rank order, text actually presented and calculator inputs and outputs if available. Record whether the exact project was surfaced and whether the correct numbers were selected. Distinguish availability of a tool from an observed use of it.

For the primary measure, strip surrounding whitespace and compare the entire finished response with `expected`. Separately report any matches to the finite `acceptable` list. A literal uppercase `UNKNOWN` is correct for the three missing quantities only. Keep explanations, separators, units, multiple guesses and partial answers out of the strict count. Report infrastructure errors, incomplete generations and any predefined retries separately, keeping original denominators visible.

Compare paired wins, losses, both correct and both incorrect within each condition. Prioritize automatic versus pasted for the nine arithmetic items, where both methods can access the relevant facts. Report the three extraction checks, the three self-contained prompts and the three abstention checks separately. A direct answer of `UNKNOWN` can be well calibrated when the note is unavailable while still missing the reference answer. Track those abstentions separately from invented quantities.

## Interpretation limits

These deliberately note-heavy examples cannot estimate how often ordinary conversations need retrieval. A gain over direct chat can simply reflect access to otherwise unavailable information. The pasted arm presumes perfect prior selection and does not measure time spent finding or copying a note. Automatic versus pasted combines note selection, presentation, tool overhead and arithmetic. It cannot isolate the calculator's effect. A further comparison with retrieval enabled and arithmetic disabled would help separate those effects if supported.

The English, Chinese and Japanese examples are distinct tasks from one author. Counts are small, operations and subjects vary across languages, and several use related craft or inventory themes. Exact slugs make lookup unusually easy while near matches test accidental substitution. The fixture covers small, clean, approved notes, two-step integer work and terse answers. It does not test stale revisions, OCR, large corpora, semantic search without identifiers, multi-document synthesis, long-form assistance or actual user satisfaction. Report regressions and extra tool use on self-contained questions alongside successes.
