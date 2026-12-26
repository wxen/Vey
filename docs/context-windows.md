# Context windows and model routing

Set the model's total capacity in its service editor. Set a separate input budget to control how much history Vey may send. Raising a limit can improve recall and increase latency, cost and memory use. It cannot enlarge the provider's actual context window.

[Sustained thinking](sustained-turns.md) adds a separate main-turn output budget, time limit and tool-round ceiling. The first reserved output can be larger, leaving less input in the same model window.

## Where to change the settings

| Action | iPhone, iPad, Mac | Windows and Android |
| --- | --- | --- |
| Set the maximum for one model | Settings → Services → chat model → Context window | Settings → Services → model → Total context window |
| Set the input ceiling for chats | Settings → Developer → Context budget | Settings → Advanced → Input budget |
| Offer a longer model | Settings → Services → Offer a longer-context model | Settings → Advanced → Offer a longer-context model |
| Exclude a destination | Turn off the longer-context alternative in its service editor | Turn off eligibility in its model editor |

Input accepts 1,024 to 1,048,576 tokens. The original defaults remain 24,576 on Apple and 16,384 on Windows and Android. Each model can have an exact total of 1,024 to 4,000,000. A larger declared total can still be useful for the output reserve even when the input ceiling is smaller. The optional same-device text companion has its own limits.

**1M is 1,000,000.** The exact integer 1,048,576 is a separate choice. Check the limits for your API and account. For example, [GPT-4.1](https://developers.openai.com/api/docs/models/gpt-4.1) lists 1,047,576 and [GPT-5.4](https://developers.openai.com/api/docs/models/gpt-5.4) lists 1,050,000. See also [GPT-6.3 Astra](https://developers.openai.com/api/docs/models/gpt-6.3-astra), [Claude model capacity](https://platform.claude.com/docs/en/about-claude/models/overview) and [DeepSeek model limits](https://api-docs.deepseek.com/quick_start/pricing/). A gateway can impose a smaller limit.

Apple shows optional hints for a short list of exact model IDs on official API roots. **Unspecified** clears the hint. Unknown model aliases and third-party gateways need an explicit limit. Windows and Android keep unknown limits by default. The current provider decides final token counts. Some services publish an input limit separately. Do not assume such a number includes output or that every deployment supports the same limit.

### iPhone walkthrough

This simulator used a keyless model preset. Selecting 1M for the model leaves the developer budget unchanged. The final review was canceled before sending anything.

| Model capacity | Separate input ceiling | Opt-in routing | Review after relaunch |
| --- | --- | --- | --- |
| ![Select the exact model window](screenshots/iphone-en-model-window.png) | ![Choose an input limit in Developer](screenshots/iphone-en-context-budget.png) | ![Enable one-turn proposals](screenshots/iphone-en-context-routing.png) | ![Both values restored after restart](screenshots/iphone-en-context-review.png) |

## How much can fit

Vey takes the smaller of the developer budget and the total window after reserving output. System instructions, tools, the active question and conversation text all use space. A provider might tokenize the materials differently. The displayed estimate is not a billing measurement.

| Total window | Developer input ceiling | Reply reserve | Maximum estimated input before tool allowance |
| ---: | ---: | ---: | ---: |
| 1,000,000 | 24,576 | 8,192 | 24,576 |
| 1,000,000 | 1,000,000 | 8,192 | 991,808 |
| 1,000,000 | 1,048,576 | 16,384 | 983,616 |
| 1,048,576 | 1,000,000 | 16,384 | 1,000,000 |
| 1,050,000 | 1,048,576 | 8,192 | 1,041,808 |

Ordinary requests with a known total normally reserve 8,192 for output, or 16,384 at high or maximum effort, subject to the provider and a quarter-window cap for small models. A manual output setting can change that reserve. The shared Anthropic adapter retains its existing 8,192 cap. Research has separate analysis and synthesis ceilings.

## When to change models

**Longer-context routing starts off.** The current model remains preferred. When routing is on, Vey estimates the text input before shortening it. If the model cannot hold the portion allowed by your global budget, Vey checks compatible alternatives in priority order. The first known, strictly larger window that can fit that portion after its own reserve is offered for this turn. Disabled, excluded and unknown candidates are skipped. A low global budget alone never triggers a change.

For example, a 128,000-token primary with an 8,192-token output reserve has 119,808 available. A 140,000-token prompt and a developer budget of 200,000 can justify asking for a 200,000-token model. The same prompt with a 65,536 input ceiling will be shortened on the primary. No change of provider can raise that ceiling.

Review the actual model, endpoint and network path before confirming. More history and selected notes can reach the approved service. A refusal of the proposed pre-send change preserves the original draft. The chosen service applies to one turn. Neither a local-only chat nor its branch can fall back to a hosted provider. Images and multi-request research keep their reviewed route. If no eligible model fits, Vey can omit older exchanges or stop when the active request itself cannot fit.

On Apple, a structured input-limit rejection before any answer or tool action can trigger a second, explicit destination review. Approving it permits at most one attempt on the longer model. The initial provider has already received the first request. Windows and Android report the rejection and leave a new send to the user. An exhausted reply cap, an ordinary network error or a rate limit is distinct. The context feature never replays an existing tool chain. A separately enabled network-failure policy remains independent.

## Practical limits and tests

For measured response quality, see the [18-question comparison](../tests/context-benefit/README.md). The hosted model recovered 12 missing answers and tied a manually supplied full transcript. The small local model had no net improvement.

A context window spans messages. It is not a promise that a single paste, file or image can be that large. Apple keeps ordinary message input at 200,000 UTF-8 bytes and research questions at 65,536. The extended SQLite reader scans up to 12,288 records and 5 MiB of payload in a request. It can stop earlier on byte limits and skips unfinished content. Existing history paging and file-import limits remain in effect. The [shared client](../platforms/shared/README.md) uses separate limits for a message, a chat record and the WebView bridge.

- The [Apple fixture](../tests/apple-research-modes/ContextChecks.swift) checks the complete serialized request after reading a synthetic conversation from SQLite. The 1,001-message input is calibrated to exactly 1,000,000 tokens according to the SDK. Each transmitted role and text is compared byte by byte with its source.
- The [shared fixture](../platforms/shared/tests/context-window.cjs) checks the renderer and native coordinator with long English and multilingual histories, an oversized history, saved choices and approval invalidation.
- The [SDK routing contract](https://github.com/wxen/agents-sdk/blob/main/docs/integration.md) documents the estimator. These large fixtures use in-memory responses. No hosted service received a million-token test. They measure capacity and delivery only.
