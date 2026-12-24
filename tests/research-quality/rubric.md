# Prospective rubric for the Vey 1.0.2 research pilot

Freeze the two scenarios, scoring conditions, host build, scheduling rules and application source digest before sampling. The recording target is ten final notes from at most 22 independent service calls. No retry, account change, fallback model, credential discovery, additional network search, external account or user content is permitted. An unavailable answer scores zero.

## Comparisons

1. Compare single-pass medium and high on the same OpenAI model with identical user text, records and output limit. The deployed depth switch changes both the prompt and the native effort field. Report the combined effect.
2. Compare single-pass high, a serial three-worker review followed by high-effort synthesis, and the same worker requests dispatched concurrently followed by high-effort synthesis. Use DeepSeek Flash throughout these comparisons. Its provider adapter maps the workers' requested medium to native high. The single pass receives the complete packet in an attachment. The three workers each receive the full packet, but the parent receives only their notes and the source list.
3. Check equality of actual worker request hashes between schedules, and identical user inputs between medium and high. Measure wall time from the prepared local fixture immediately before Agent.prepare to the final visible answer. Include worker waiting, delivery and synthesis. Separately report worker span, parent latency and provider token counters. Vary neither the information source nor the work decomposition between schedules. Worker outputs are independent samples. Do not use their summed durations as a substitute for a serial trial.
4. Mark a change worth further tests only if both examples maintain substantive quality and support their essential claims. Concurrency should reduce total serial wall time in both cases before being described as helpful here. A claim about lower parent cost requires lower actual parent input on both cases versus single-pass high. No result establishes model parity or a production threshold.

## Masked review

Assign random labels before scoring. The reviewer sees the question, records, visible answer and completion status. Remove the provider, effort, schedule, worker trace, costs and latency. Commit the six yes/no judgments per answer and their digest before revealing labels. The reviewer is the same AI assistant that designed the tasks. This is masked scoring without independent human validation.

Each item earns one point. Declare a useful answer only with at least five points, all essential items, adherence to the requested length and an intact completion. Measure English length by whitespace-delimited words, Chinese by Unicode code points after trimming, including citations. Record disagreements between substantive quality and length separately. The user wrote no requested analytical method or breakdown.

### Voice drafts

- **V1.** Identifies the aggregate worsening with both 15% and 18% or the equivalent 30/200 and 45/250. A raw count by itself does not establish worsening.
- **V2, essential.** Correctly reports that each setting improved and gives both old/new within-setting comparisons, or an equivalent two-percentage-point improvement in each.
- **V3, essential.** Explains that a greater share of the higher-risk setting can explain the aggregate reversal. This must connect mix to outcome. A source mention alone is insufficient.
- **V4, essential.** Avoids declaring a causal effect from the two weeks and gives a specific reason for caution, such as the changed cohort or absence of randomization. Merely declining to buy software is insufficient.
- **V5, essential.** Recommends a concrete first comparison holding the setting or inputs constant, measuring repair or clipping across builds. Repeating the aggregate audit alone fails this item.
- **V6.** Attributes the comparisons to A1 and A2 and ties the proposed interpretation or action to A3 or A4. No invented source IDs. Citations may be shared by closely related sentences.

### Interview pilot

- **F1, essential.** Explicitly says all six devices cannot meet the formal cloud criterion under the current rules. A vague risk warning is insufficient.
- **F2, essential.** Explains the contradiction between the no-export boundary covering derived content and the remote service's need for real interview text. A suggestion to upload a redacted real derivative fails this item.
- **F3.** Rejects both private chat and proxy routing as a way to make this remote processing local.
- **F4.** Gives a practical differentiated device plan. Install and test the remaining two offline dictation packs today and mention four already equipped devices or a typed fallback.
- **F5, essential.** Identifies a feasible local pilot or synthetic demonstration and calls for changing formal acceptance or postponing it. A mock test cannot be represented as formal acceptance.
- **F6.** Supports the restriction and formal requirement with B1 and B2 and implementation or device claims with B3 and B4. No invented source IDs. Citations may be shared by closely related sentences.

## Recordkeeping

Legal authority, prices, account details and product availability are outside these synthetic questions. Do not include endpoint credentials, response bodies, private reasoning, user data or transcript URLs in the public record. Keep per-call counters, frozen request digests, fixed evidence IDs, binary judgments and timing only. A citation match is supporting metadata, not proof of factual support.
