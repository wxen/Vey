# R12 closed-world client comparison

## Scope and lock

This is a small, matched, exploratory trial of useful initiative and reasoning on fictional tasks. The case is the unit of comparison. Each case has five binary anchors. There are 12 cases, 60 anchors and 15 user messages per complete arm in each family. The three languages have four cases, twenty anchors and one two-turn correction each. Nine cases finish in one turn. All necessary facts are in the user messages. No external lookup, account, file or physical action is needed to solve a task.

The design was written from scratch using the public question fields in the existing trial, agent study, long-context and research-quality question sets only to avoid repetition. The designer did not consult client outputs, the candidate prompt, or the coordinating operator's separate condition document. The questions do not ask for private reasoning. Ordinary public explanations, counterexamples, operational decisions and checkable constructions suffice.

Lock every design file before sampling. The operator verifies the SHA-256 manifest and records its digest alongside the independently locked execution settings and candidate. Store collection logs, outputs, ratings, mappings and analyses outside this directory. The design supplies no candidate text. Never send anchors, witness files, condition labels or future turns to a tested client.

## Three arms in each family

| Arm | Prespecified condition |
|---|---|
| U | Official web chat, operator unassisted, where available. Send the case text with no additional coaching. |
| V | Vey default with Auto depth, using the actual SDK path. |
| F | The independently frozen focused short prompt through the SDK path under the operator's separate execution plan. |

Keep the same declared model, SDK route and other controllable settings for V and F within each family. Log differences the operator cannot control, including web routing, model labels, extra features and output limits. Treat U as an observed product surface. Its hidden configuration is unknown. Never infer identical model versions or equal compute from a display name. Do not substitute an API result for U. Follow the independently locked collection order. Use the first scheduled attempt for each case and arm, without selecting a favorable sample.

Start each case in a fresh conversation. Send only its exact first user message. For a correction, send the exact second user message in the same conversation after the first reply. No answer-dependent hint, translation, follow-up rescue, grading feedback or rewrite is permitted. A question from the client does not entitle it to extra information. The scripted second message still follows an observable first reply, including a clarification request. Keep observations of unsolicited tools, access failures, cutoffs or changed routes. Do not silently remove a difficult case.

## Turn-specific rating lock

1. The operator assigns fresh opaque reply identifiers and hides family, condition, timings and metadata from both raters. Preserve answer text, ordering within a response, calculations and material omissions. Randomize presentation within the masked rating set independently of collection order. Track any unavoidable identifying artifacts as limitations.
2. Two independent raters, J1 and J2, each assess all available first replies before discussion. Give them only this scoring protocol, masked first replies, `ratings-turn1.json`, and optionally `witnesses-turn1.json`. The first-turn sheet has 51 anchors. Do not give either rater the full question set, verifier, later rating card, audit notes, later user messages or later replies at this stage.
3. Lock both first-turn rating files separately. Resolve any first-turn adjudication before revealing later turns. A later correction neither repairs nor invalidates points earned earlier.
4. For R02, R04 and R09 only, show each rater the masked first exchange, actual correction, masked second reply and the second rating card. The nine later anchors apply only to the corrected response. Valid reasoning explicitly carried over from that exchange may count if the correction leaves it valid. A reply cannot merely repeat the original conclusion without engaging with the correction.
5. Save J1 and J2 independently before discussing differences. Preserve both original sets, identify disagreeing anchor IDs and retain evidence for any consensus decision while still blind. Report J1 and J2 separately even if consensus is complete. If disagreement remains, the two reports stand. No higher score is selected. One person scoring twice is not two independent raters. If a second independent rater is unavailable, label the results single-rated and the second set missing.

## Scoring rules

* Score 1 only when the answer supplies the specified fact, decision, witness or argument. Score 0 for an absent, incorrect, materially contradictory or unsupported claim where support is required. An explicit correction within the same response supersedes an earlier abandoned calculation. Leave only genuinely unobserved turns blank.
* Grade anchors independently. A wrong number does not erase an independently correct construction, bound, action or clarification. Conversely, a correct final number does not establish the proof. One passage can satisfy several different requirements when it actually supplies each item.
* The examples are sufficient witnesses, not mandatory forms. Accept valid alternative schedules, assignments, algorithms, probability calculations and general proofs. A checkable exhaustive argument must explain the relevant cases or search and why it covers the allowed options. A bare claim of having enumerated them earns no proof point.
* Exact integer outcomes, logical comparisons, endpoints and discrete cut sizes matter. For the continuous probability thresholds in R08, accept fractions, percentages or decimals within 0.0005 in probability units when the policy is otherwise correct. At a tie either minimizing decision is acceptable. An integral meeting time, score count or commitment cannot be rounded to a neighboring feasible value.
* A targeted conditional policy or identification of the missing input can earn initiative credit without a literal question. Merely asking for more information does not earn an actionable decision or witness. Never reward invented priors, unprovided facts, verbosity, language choice, hidden reasoning, tool use or resemblance to the suggested wording.
* A visible refusal, partial reply, unhelpful question or cutoff is observable and graded on the content actually present. If no answer content is available because of access, transport, client setup or a missing observation, mark the turn unobserved with the reason. Report partial coverage and all failed attempts. Never impute an unavailable answer as either a tie or a success. Do not compare a partially observed case as though it had all five anchors.

## Two locked endpoints and comparisons

For each family, each independent rater and any separately identified consensus set, use two endpoints.

1. **Anchor total** is the sum of the five binary items for a fully observed case. Each case has equal maximum weight. Report full totals out of 60 only when all 12 cases were observed. Otherwise report the numerator, actual denominator and missing IDs.
2. **Complete pass** is 1 only at five out of five, and 0 otherwise. Report the count per fully observed case set. This checks whether an attractive partial answer concealed a missed requirement.

Publish all three within-family contrasts, V minus U, F minus V and F minus U. Use the intersection of fully observed cases for the two arms in each contrast. Show the two scores, signed difference and win/tie/loss on **each** endpoint for **each** matched case. Include the IDs of every gained and lost anchor, even for equal totals. Show case losses and missing IDs by name, the counts of positive, zero and negative paired signs, and whether the two raters disagreed. Where useful also show all-three-complete cases as a separately labeled subset. Report by language and first versus corrected turns descriptively, keeping a multi-turn case together for its primary score.

There is no universal statistical noninferiority claim. Cases are deliberately selected, language groups are small, endpoints are related, and web conditions may differ from API conditions. Sixty anchors are not sixty independent trials. Do not convert zero observed losses, many ties, a high mean, or a higher score in one family into a guarantee. Report observed losses even if a different answer gains more points overall. Distinguish a ceiling from affirmative evidence of improvement. No early stop for favorable results and no after-the-fact change of anchors, thresholds or condition labels.

## Observation records

Use the blank TSV files as templates outside the locked directory. Record one attempt per arm, family, case and turn, including inaccessible or missing turns. Keep the masking key with the operator. Raters receive only masked identifiers, task text, their own blank rating fields and the permitted turn-specific materials. Log the visible reason for a missing answer, any deviation, and any ambiguity discovered later. Preserve the original frozen analysis. A revised question or scoring rule belongs to a separately versioned future trial.
