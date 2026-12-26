# Tool selection and sustained thinking

The 1.5.0 preview exposes these controls beside the message field. The defaults let the model choose from its available tools and finish as soon as it has an answer.

## Set the capabilities once

| Client | Tool settings | Long-turn settings |
| --- | --- | --- |
| Mac, iPhone and iPad | Tools → Manage tools, or Settings → Manage tools | Thinking depth → Sustained thinking, or Settings → Sustained thinking |
| Android and Windows | Tools → Manage tools, or Settings → Tools | Reasoning effort → Sustained thinking, or Settings → Advanced |

The composer shows a tool summary for a configured chat. On Apple devices the summary also checks local library eligibility, attachments and explicit restrictions in the current draft. It lists candidate MCP servers separately. Vey performs discovery when sending. The summary never contacts a provider or an MCP server. A message can still narrow access further and a service can be unavailable at dispatch time.

An enabled capability still needs a working service or device implementation. A normal question receives the same eligible tools whether the user asks for an inventory, a calculation or an explanation. The model can use several in a single conversation or answer immediately. Selecting a tool does not execute it. Spending limits, recipient checks, temporary chat boundaries and approvals still apply.

Apple has individual switches for calculation, device time, calendar, saved notes, documents, web search, page reading, image generation, video generation, speech synthesis and MCP. Images, video and speech need compatible configured services. Disabling saved notes or document search in the chat controls also withholds automatic context from the corresponding library. A deliberately attached file remains part of the message.

Android and Windows have independent calculation, time and MCP controls. Keep using the separate search and page choices, including Off. The shared clients have a different built-in set from Apple. Neither host creates a local shell or code executor simply because a model requests one. For code, terminal, media or any other connector operation, enter the server's original case-sensitive method names one per line in the MCP service's exclusion field, or disable the whole connector. A different server offering a similar function needs its own setting.

Vey validates eligible definitions and sorts their wire names consistently. At most 128 functions may be attached. If the list is too large, reduce the configured set. No keyword ranking silently drops a function. Apple still honors any discovery keywords that the user explicitly entered for an MCP server. Leave that field empty to keep the server eligible regardless of the current question. Explicit exclusions such as a request to work without the web can narrow the set. Ordinary wording cannot re-enable a disabled tool.

## Give the main agent more room

Sustained thinking starts **off**. Choose a nonzero total to enable it for the main hosted reply. Keep the app running. Providers may charge for each continuation. A normal answer with no pending operations finishes immediately. No setting forces a minimum number of calls.

| Limit | Values and effect |
| --- | --- |
| Output total | 32,768, 65,536, 131,072 or 262,144 reported output tokens, including counted model thinking, shared across requests in one main turn |
| Elapsed time | 15, 30, 60 or 120 minutes. The running client uses a continuous deadline and cancels waiting work at expiry. |
| Tool rounds | 1 through 64 batches. Multiple functions can belong to one batch. The controller admits at most 128 client calls and eight additional verified provider resumptions. |
| One request | At most 65,536 automatic output tokens for supported models, a quarter of a known window and the remaining allowance, whichever applies first. Explicit provider overrides stay binding and an incompatible override prevents additional work. |
| Context | [The input ceiling](context-windows.md) remains independent. An authorized turn can still end early if history, tool results or required continuation data no longer fit. |

Start with **32,768** and **15 minutes** for a bounded trial. For a substantially larger analysis, give it more time and increase the input allowance only if the selected model can accommodate the history and output reserve. Separate preliminary analyses, optional narration and other services have separate usage. The web cap stays at two searches and two reads per user send on the automatic DeepSeek route. Cancellation cannot undo work already dispatched or guarantee that a service will stop billing.

Automatic effort in sustained mode selects maximum effort for supported first-party DeepSeek and Claude profiles. Other supported routes start from high and map it to provider fields. Manual effort choices take precedence. A larger budget gives the model room to reason. It cannot guarantee a better result, override the provider's own limits or recover an unsupported interruption.

### When a reply ends before the answer appears

First check the finish reason and the reported output. Reasoning can use the entire allowance before any text is ready. The input window, the effort choice and the maximum output are independent.

For an ordinary Apple chat with the default official DeepSeek Flash profile, select **High** in the chat's thinking-depth control to try a 16,384-token request without enabling continuations. An automatic turn resolved to Medium can request 8,192 even when both choices map to the provider's [High effort](https://api-docs.deepseek.com/guides/thinking_mode/). The actual response may stop well before the limit. A small model window or a custom service limit can change these numbers.

For a longer task, keep High selected if you want that effort and enable a larger total in **Sustained thinking**. Check any manually configured output limit first. Increasing the total cannot raise a fixed service cap. New requests also require a supported continuation or a valid tool result. A completed but unsatisfactory answer does not trigger an automatic retry.

If a fixed per-request limit exceeds half of the remaining total, the initial request can still answer within its allowance, but the host cannot reserve another full request for tool results. For example, a fixed 20,000-token limit within a 32,768-token total leaves the first request answer-only. A fixed 16,384-token limit within the same total permits a tool round and a follow-up. Clearing the fixed override lets the automatic limit shrink as the turn proceeds.

The host uses completed usage reports. An opening token estimate on a [Messages stream](https://platform.claude.com/docs/en/build-with-claude/streaming) cannot fund another request. For [Gemini GenerateContent](https://aistudio.google.com/api-reference/generate-content), output includes both candidate tokens and the separately reported thought tokens. When a provider already counts reasoning in its total output, the host charges it once.

## What continues

- **Completed answer.** The controller stops immediately. It does not synthesize a follow-up request or send an extra grading pass.
- **Tool calls.** The entire batch must be complete, permitted and within budget. The next request receives the actual results on the approved route. Speculative incremental execution is disabled during sustained turns.
- **Eligible Claude Messages.** The client can request [Resumable Messages](https://platform.claude.com/docs/en/build-with-claude/resumption) on supported official routes. A valid continuation can preserve completed blocks across a length limit, server timeout or pause. The codec suppresses an already displayed prefix. Ordinary [server tool pauses](https://platform.claude.com/docs/en/build-with-claude/handling-stop-reasons) follow their own complete-block protocol. No random socket disconnect or plain length stop on a gateway is treated as permission to resume.
- **OpenAI Responses.** Vey keeps [ordered response items](https://developers.openai.com/api/docs/guides/reasoning) in the exchange with storage disabled. It preserves the visible assistant phases and tool-result order. This setting does not request a hosted background job or a 24-hour persistent task.
- **Unsupported stop.** The app keeps delivered partial text separate from a successful answer. Missing or unusable usage blocks a paid follow-up or tool action. A refusal, changed route, stale source or cancellation cannot reopen the exchange.

The long-turn state exists only while the operation is active. Opening a saved conversation does not resume a provider job. No raw provider continuation data belongs in the chat transcript, settings, diagnostic export or long-term memory.

## Verification

[Apple fixtures](../tests/apple-research-modes/Sustained.swift) and [shared fixtures](../platforms/shared/tests/sustained.cpp) exercise synthetic model transport through the actual coordinator and C++ codecs. They cover time, output accounting, action limits, cancellation, multi-step work, pause and replay, unsupported stops, ordered Responses history and final delivery. They do not establish live beta availability or operating-system background execution.

One Messages fixture uses the combined limits in a single turn. Eight server pauses precede 64 batches of two calculations, then one final answer. The model reports 3,600 tokens for each of the first 72 requests. The last request can spend only the 2,944 tokens left from 262,144. Both hosts validate the 128 calculation results in order and finish on request 73. The simulated text is small. This tests the budget and sequencing rules without measuring the cost of rendering a quarter-million tokens or waiting two hours.
