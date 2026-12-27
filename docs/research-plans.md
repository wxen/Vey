# Plan a research turn

A configured model can search, read and calculate in ordinary chat. An untouched research plan uses the main agent alone for a focused request. It may add two or three independent analyses for separable questions. An explicit worker count takes priority. Use the research control near the composer when separate lines of inquiry could help. Start with ordinary chat for a short, focused question. [Six controlled examples](../tests/research-schedules/README.md) had the same total content score for three parallel analyses and a single reply. The single reply was faster on four questions.

<p align="center">
  <img src="screenshots/iphone-en-worker-fast.png" width="31%" alt="Provider settings and the cost of three analyses">
  <img src="screenshots/iphone-en-document-picker.png" width="31%" alt="One selected document and an unrelated document left unchecked">
  <img src="screenshots/iphone-en-source-review.png" width="31%" alt="The completed and excluded analyses with one source excerpt">
</p>

These captures use the iPhone simulator and fictional material. The first shows a keyless preview canceled at review. The other two use a separate loopback test service.

## Count and settings

On Apple devices, **Plan → Auto** keeps a simple question on the main model. Select a number to open the individual angles and worker settings. Selecting three explicitly asks for three analyses. An explicit document selection, custom angle or worker effort keeps the plan manual. To switch the count back to Auto, clear those edits first. The count control preserves your separate choices for web, memory and knowledge.

Choose one to three angles. Each gets its own copy of the question and the permitted excerpts. A final request compares the findings. Three analyses normally need four model requests. Search, tools, retries and optional helpers can add cost. A higher ceiling is the maximum the client requests. It does not predict how many tokens a service will bill or how much the model will write.

| Setting | Apple | Windows and Android |
| --- | --- | --- |
| Compatibility | The previous per-analysis ceiling of 2,048 output tokens or the custom service limit. The medium setting can map to high. | Retains the provider and conversation defaults. Many requests let the service choose the limit. |
| Extended or Fixed limit | Requests 8,192 for each analysis on recognized models. | Requests 8,192 with the medium mapping where supported and different from Compatibility. This can raise or lower the usual limit. |
| Fast | Disables thinking for the individual analyses and requests 2,048 tokens. | Uses the same two settings. |

Fast applies only to the official DeepSeek endpoint and the `deepseek-flash` and `deepseek-v4-flash` identifiers. These extra modes are unavailable on unknown endpoints, same-device models or when a custom ceiling takes precedence. A per-service HTTPS proxy can still carry a request to an official API. The original and final requests keep their own reasoning settings.

A nondefault setting is for one run. Review its effect before sending. Changing the model clears that setting. Canceling the confirmation keeps the draft. If every analysis explicitly ends at an output limit, narrow the angles or try a different ceiling. A refusal or a broken connection needs a different diagnosis. Vey does not replay a research worker automatically. [Windows and Android details](../platforms/shared/README.md) include the limits on the text retained for synthesis.

## What each analysis contributes

On Apple devices, an explicit count of three with the otherwise unchanged plan on the official DeepSeek Flash or V4 Flash service asks each analysis for one pivotal finding or evidence gap. The request asks for at most 70 words and keeps the original source IDs, units and exceptions. The provider can still use its full 2,048-token allowance. The three angles, review, permitted sources and final model stay the same. Automatic planning, custom angles, alternate endpoints, plugin services and custom budgets keep their existing instructions.

When original excerpts fit in the final request, the primary model can use any of those records, even if every worker overlooked one. Labels in an independent report cannot make a missing excerpt available. A completed analysis means a report arrived. Inspect its sources separately to judge whether the conclusion holds.

## Choose particular documents on Apple devices

1. Enable knowledge, save documents you want to use and enter your question in a regular chat.
2. Select **Deep research → Plan → Choose documents**. This opens a local search. Matches include the ordinary candidates and, when the evidence supports it, a separate list of possible name matches. Repeated headings and similar names can still be misleading. Check the excerpts.
3. Choose up to eight items, tap **Apply**, then finish editing the plan. Leave the picker without applying a selection to retain your previous choice.
4. Review the selected titles and recipients. A new confirmation is required on each turn while the selection is active. Opening the picker alone has no effect on automatic retrieval.

The selection limits saved library documents for both analysis and follow-up document tools. It remains in this chat's research plan across follow-up questions. Changing a query does not remove the selection. A follow-up without a keyword match uses a bounded excerpt of that selected document. The preview may differ from the passages used for a later question. The current attachment takes its own slot. Older attachments, text already in the conversation, memories and optional web tools are governed separately.

Turn off knowledge to pause library access. Re-enabling it restores the same selection in the current plan. Choose **Use automatic document search** to remove the restriction deliberately. Leaving research, changing chats or resetting the plan also clears the selection. Temporary chats cannot use the library.

If a chosen document changed, was deleted, became unavailable to this chat or expired, reselect the current records. If they do not fit, reduce the selection or increase the context budget. A check before committing the draft protects against changes during confirmation. Another check before dispatch protects future requests. Data already sent cannot be withdrawn.

## What the evidence supports

The [selection tests](../tests/apple-research-modes/README.md) and [precision study](../tests/apple-research-inputs/precision/README.md) explain the distinction between suggestions and selected inputs. The [paired attribution study](../tests/research-attribution/README.md) stopped after two service failures. It did not justify changing the default instruction. These are controlled checks of a limited set of cases.

## When one more page cannot fit

During a supported DeepSeek turn on Apple devices, Vey can reserve room for a useful extract before starting another automatic public page read. If an earlier search has already supplied results and the new page cannot fit, Vey shows a notice and uses its existing final response allowance. A page skipped this way is unread. Check whether the earlier results actually support the answer.

This check applies only before the new batch starts, on the same eligible route and with no visible text yet. It does not remove earlier exchanges, spend an extra round, substitute another account or turn a denied operation into an approval. Mixed batches, reviewed or private requests and sustained turns keep their existing limits. Escaping can add bytes to the actual response. An unusual result can still exceed the budget after a read starts.

## When every analysis reaches its output ceiling

If every analysis in an automatically sized plan reaches the output limit, Vey discards every unfinished report and keeps the single planned primary request. It uses the original question and any permitted evidence. It never retries workers to increase the budget. A refusal, cancellation or transport failure cannot trigger this path.

Starting in 1.6.1, the approved main request can also answer after a count-only choice of two or three standard analyses. Each analysis must have ended solely at its output limit. A custom angle, a failed pre-search, a custom cap or an incompatible route prevents this recovery. The shared client requires the current confirmation to describe this behavior. A previous grant cannot enable it.

This recovery runs the main model once with the original question and the permitted material that fits. It omits unfinished reports, starts no new tool round and cannot select a backup. Review the completed count before relying on independent verification. If the service spends the entire allowance on reasoning, a larger per-analysis ceiling can leave space for visible findings. Check the limit and possible cost before sending.
