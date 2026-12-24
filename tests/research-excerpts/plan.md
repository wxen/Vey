# Fixed comparison protocol · December 24

The prior head/tail policy and its six known examples are excluded from corpus design and count as supplementary checks only. No trial scores have been run. The corpus generator, policies and pass cutoffs are frozen before the first comparison. No adaptive changes to the pass criteria.

Input units are UTF-8 bytes. All reports of 4,096 bytes or less are unchanged. Larger reports retain complete code points around omissions.

* Historical reference P takes a prefix of at most 4,096 bytes.
* Shipped candidate A retains 2,033 and 2,034 bytes around the existing 29-byte divider.
* B allocates the remaining 4,058 bytes equally to a head, byte midpoint and tail (1,353, 1,352, 1,353). It marks both gaps with " [omitted locally] " (19 bytes each).
* C retains 1,773 bytes at each end and 512 bytes around the midpoint with the same two gaps.
* D keeps C's 1,773-byte edges and uses a 496-byte midpoint. It leaves 16 bytes of headroom. If its double-JSON SDK token estimate for this report is less than two units below A, D uses A. Two units cover worst-case rounding when the report joins the containing user message. The byte ceiling stays 4,096. No real tokenizer or billing claims.
* E tries C then D under the same cost guard, then falls back to A. All use literal byte position without interpreting report content as trusted instructions or citation authority.

Compare three languages (English, simplified Chinese and Japanese), two formats (prose and structured data), and six target lengths (4,097, 4,500, 6,200, 8,192, 16,384, 32,768) with a fresh deterministic seed. Per combination use five head/middle/tail reports, 100 separate reports with one uniformly random fact start, ten pressure tests with a fact starting 1,550–2,150 bytes from an edge, and five mixed-script reports with token-dense central content. Random placements are uniform over valid byte starts with exact byte padding. A hit needs the entire fact including its number, units and source label. Track paired wins and losses, per-language changes and failures, and the exact SDK estimate changes for a fixed isolated user message. Test native prepared requests with an in-memory transport for any candidate selected.

Selection gate versus A: all anchored initial and ending facts survive; at least 90% of anchored middle facts survive; the random single-fact hit rate falls by no more than 2 percentage points overall and 4 points in any language; no estimated token increase in any scenario; no malformed UTF-8, missing gap or >4,096-byte result. Edge pressure and token-dense inputs are explicit limitations, not hidden inside the random rate. Among passing designs choose the simplest with the fewest additional code paths. If no trusted improvement clears the gate, retain A. Never increase calls, budgets or source authority.
