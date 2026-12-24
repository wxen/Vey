# After the long-context study

**Change under test.** The original [long-context study](long-context-study.md) measured revision `eb557588`. The new host uses [agent revision 64cf6b4](https://github.com/wxen/agents-sdk/tree/64cf6b4981d8c550110eece3d4577b924a499e4e). Both results are retained separately.

## Reproduced failure

The interface loaded a page of 80 messages. The earlier implementation reused that page as the potential model context. A long conversation could therefore lose a fare or headcount at reopen even with ample input capacity. Compaction could also disregard a checkpoint when the supplied page fit the budget.

In a Chinese ferry task the database found the correct statements. Ranking then treated a required uppercase fallback answer as a project identifier and rejected them. The fix restricts formatting-clause removal to a copy used for retrieval. It preserves the user's full question and treats project names and invoice numbers as useful anchors. Negative controls include names that resemble placeholders. A separate identifier test rejects an invoice with a different number. Host-provided retrieval queries are optional and never grant additional access.

## Host policy

1. Load user interface pages on demand. Build model context separately from records ending at the committed user message, in the same conversation, without incomplete turns. Bound the window by 512 rows and 32 KiB to 1 MiB of encoded records, depending on the configured budget. An active user record is retained even if large. The provider's actual limit can be different.
2. Cross-chat notes are disabled by default. Ignore disabled or expired notes, including pins, and ignore records scoped to other chats. The user can choose a particular chat or a date when saving notes. Expiration excludes future model input without deleting the user's copy.
3. For the chosen ongoing chat, if same-chat retrieval is enabled and either the stored window or SDK budget omits earlier history, rank a short list of same-chat user statements. The SQL scan considers up to 8,192 older records or about 4 MiB of text, with 1,400 visible characters considered per row. It excludes assistant text, attachments and tombstones. Up to 32 candidates ranked by lexical hits enter the SDK. Up to three matching passages return in chronological order. The app reports context use and bounded searches.
4. A checkpoint or older excerpt stays at user level. Its purpose is to provide background. A new user correction supersedes it. Do not let a memory issue tools or alter the selected service. The UI retains the 24,576 default input estimate. Private chats bypass the database search and do not create Live Activities.

## Results and boundaries

With the [Apple host harness](../tests/apple-host/README.md), the 15 input projections contained 36 required facts across the 5 cases and 3 budgets. Before the ranking change 34 were visible. Twelve more 4K projections with up to 100 deliberately irrelevant same-topic entries each retained all three facts needed for their question. These are regression fixtures used during development. They are not independent tests of generalization.

A separate end-to-end check used the same 225-message conversations with the Swift transport and the requested `deepseek-flash` model. One 4K and one 24K run were made for each case, alternating order. The actual requested low effort was used, the output limit was 1,500, the ongoing-chat option was enabled, cross-chat memory was off and no tools were provided. Each input was checked for the full necessary facts. All ten completed responses matched the exact integer answer. The [per-call record](../tests/apple-host/observations.json) contains timings and usage. The original study used different thinking and output settings. This comparison cannot isolate the cause of a better score.

The system still uses lexical matching. Unmarked stale text may remain visible, and several tightly related alternatives can compete for limited space. Keep high-stakes decisions tied to original records. A retrieval hit is not a guarantee that the model will apply a correction correctly.
