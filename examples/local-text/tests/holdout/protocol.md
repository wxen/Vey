# Local note retrieval to visible answer

Frozen on 2026-12-24 UTC before inference. The independent author used only the older synthetic list diagnostic as a format reference. No model, generated answer, user record or external data informed this bank. The SHA-256 of `cases.json` is `056edb87e29ced70299362b438d286eb5b969815afa71589cbe714b1c3409ac9`. Run `python3 -B verify.py` here before the first call.

## Cases

The 18 cases comprise six each in Chinese, English and Japanese. Every language has one natural name, one similar but distinct pair of invented labels, one record with several attributes and a single requested value, one explicit replacement of an earlier fact, one absent label and one missing attribute. Correct replacements occur after the original note. All other evidence is independent per case. Some unrelated background lines recur across cases.

Each language uses note counts 12, 16, 22, 26, 31 and 36 exactly once. Each length occurs on two answerable questions and one unanswerable question. All questions give the same missing-answer rule within their language. For 12 cases the expected text occurs once in the supplied notes. The other six require the literal word `UNKNOWN`. Labels on craft objects have meaning only within these fictional notes. Match the whole label. All questions, records and values are fixed in UTF-8.

## Paired execution

Use the same local Qwen3 0.6B weights and server settings for both arms. Record the weight digest, app revision, server version, context capacity, common output cap and call order before collecting results. Use temperature 0, nonstreaming responses, Vey Auto, no tools, no research, no documents, no custom instructions, no fallback and no network provider. Disable automatic note creation and cross-case history. Start each arm with an isolated empty SQLite database and a fresh ordinary conversation. Use the same memory setting in both arms with saved recall enabled. The two inputs differ only in where the identical note bodies are placed.

1. **A, inline list.** Leave the note database empty. Use exactly `"\n".join(notes) + "\n\n" + question` as the single user message. Do not add bullet markers, record numbers, headings or extra instructions.
2. **B, retrieved notes.** Save each exact note string as a separate enabled, authorized, unpinned memory record. Give each record a unique opaque ID and strictly increasing update order matching the array from oldest to newest. Leave title and tags empty, with no expiration. Keep all records visible to this conversation. Use only the unchanged `question` as the single user message. Let normal preparation select records without manually supplying or removing answers.

Run H01 through H18 once per arm, 36 planned calls. Record the arm sequence in advance. Alternating A then B on odd IDs and B then A on even IDs balances first position within each language. Never send the case ID, category, answer, verification logic, judgments or one arm's reply to either model input. Do not retry, regenerate or adjust prompts after observing outcomes. Preserve and label any missing, interrupted or failed call.

## Scoring

The primary outcome is Python `visible_text.strip() == expected`. Compare strings exactly after trimming leading and trailing whitespace. Preserve case, punctuation, markup, internal spaces and Unicode spelling. The visible assistant content is the only response field scored. Do not parse out an answer or inspect hidden reasoning. Score a missing visible reply as a failed planned observation and also report the transport or completion failure separately.

As a secondary diagnostic count `expected in visible_text.strip()`, case-sensitive, on the same visible text. This can credit an explanation containing several alternatives, so never substitute it for exact accuracy. Record completion and truncation separately. When available, count whether the expected factual value reached the prepared user context before generation, restricted to the 12 answerable cases. The negative questions themselves contain `UNKNOWN` and cannot establish retrieval success by its presence. Keep prompts, bodies and raw outputs out of diagnostic logs.

Report exact counts out of 18 for each arm, paired wins, ties and losses, and separate results for the 12 answerable and six missing-answer cases. Identify regressions by ID even if totals improve. Report each language out of six. Include prompt token counts and timing only when observed, with a clear measurement boundary. Identical or shorter inputs do not prove correct reasoning. The small synthetic bank and shared language templates support a local diagnostic only. They cannot demonstrate broad model superiority, user-data accuracy or equivalence to an official client.
