# Six multilingual research cases

All names, events and records are fictional. Run `python3 verify.py` with Python 3.10+ before testing. The offline check verifies the four SHA-256 digests, schemas, note limits, case isolation and independently recomputed decisions. It does not grade natural language. Record the digest of SHA256SUMS outside this directory to identify the release.

Only expose a single case’s question and its note titles and bodies to the system being tested. Keep the key, verifier, IDs, other cases and grading instructions out of prompts and retrieval. For a search experiment, index the same notes in both arms. For a supplied-context experiment, supply the same notes in the same order. Report these designs separately.

Use fresh chats and match model, source access, final answer budget and other settings apart from the tested strategy. Counterbalance arm order within each language and alternate order on repeats. Record end-to-end time until the final answer, failures, actual model calls and token counts separately. Include parallel startup and synthesis time. Compare paired results by case. Six prompts are a small pilot, not a population estimate.

## Blind scoring

Remove arm and timing labels. Give judges the question, notes, answer and matching key. Use the six binary tests independently. Award 1 only if every requested part is stated or unambiguously entailed and no part is contradicted elsewhere in that answer. Accept equivalent reasoning, units, translations and compact arithmetic. The sample answer is illustrative. Record a short supporting excerpt per pass and the missing or contradicted element per failure. Report fidelity, synthesis and initiative each out of 2, total out of 6. An empty or failed answer scores 0 and is also recorded as a failure.

References are optional. Match evidence by content. Never reward a title, citation count, repetition, format or length alone. A citation cannot repair a missing claim. Do not penalize absent citations or changed labels when the source is identifiable.

Separately flag an answer once for any invented or contradicted factual assertion, including fabricated sources, misattributions or treating a pending event as settled. Log the assertion and witness or missing support. Reasonable deductions, clearly conditional suggestions and explicitly hypothetical numbers are allowed. Unsupported assertions cannot satisfy a test. If they contradict it, fail that test only where affected. Apply no extra point deduction. Report the flag rate alongside scores. Record response language separately.
