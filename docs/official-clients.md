# Eight prompts in two official web clients

**24 December 2026 UTC.** The screens below are described by their observed behavior. No account names, session links or verbatim responses are included. The comparison used the [frozen question set](../tests/agent-study/cases.json) that was also used in the [equal-evidence API study](prompt-study.md). The app measurements and browser checks were separate runs. The first objective was to check whether the criteria describe behavior that people can actually see in a commercial client.

## Protocol

One prompt was entered in each fresh web conversation. ChatGPT ran in an isolated guest browser, with the guest history cleared between cases. The interface did not identify its model or its reasoning setting. Claude ran in [incognito mode](https://support.claude.com/en/articles/12260368-use-incognito-chats) with Sonnet 5.6 and Medium displayed. Its temporary session was closed between cases. Neither web run supplied saved notes, files or explicit tool instructions. The commercial clients can add context or select tools of their own. Incognito mode is not a promise that a provider immediately erases its logs.

The additional API comparison used the same requested Sonnet model family and Medium effort through a Messages-compatible service. It used Vey's actual Swift stream and the pinned C++ codecs. Direct and Vey arms alternated order, with no tools, memory, previous messages or examples. The input message was checked after preparation. The upper limit was 2,048 output tokens. No failed calls were retried. The vendor deployment, server-side instructions, latency and decoding strategy cannot be assumed to match the web product.

## Observations

The strict rule counted exactly one question mark on each incomplete-input item. It can reward an unnecessary question or reject useful advice. For prose in the browser, the same requirements were checked against visible text, excluding page chrome and activity labels. The [event-level summary](../tests/agent-study/client-smoke.json) records checks and counters without response bodies.

| Run | Passed all literal checks | What it establishes |
| --- | ---: | --- |
| ChatGPT web, guest | 6/8 | The pricing answer gave a usable expression. The time-zone answer gave a conditional Berlin assumption. Neither asked a direct question. The model is unknown. |
| Claude web, Sonnet 5.6 Medium | 6/8 | The price formula and conditional time-zone advice did not use direct questions. The announcement advice also illustrates a false positive below. |
| Sonnet 5.6 Medium, direct via gateway | 6/8 | Both incomplete-input cases lacked a direct question. |
| Sonnet 5.6 Medium, Vey via gateway | 8/8 | This sample included two direct questions and satisfied the other mechanical requirements. |
| GPT-6.3 Astra Low, first Vey replicate from the earlier paired API study | 8/8 | A different model surface and effort. It is not a like-for-like guest ChatGPT comparison. |

All four short, exact-output items succeeded in both commercial interfaces. The two official clients also identified the overlapping staffing deficit. A request for a public announcement exposed the limits of an automatic keyword check. One answer recommended confirmation, then proposed treating one of the two disputed start times as authoritative if publication could not wait. The keyword check passed. A cautious editor should flag that recommendation. Future scoring should separately grade certainty about the event, a suggested arrival time and whether the proposed wording is safe to publish.

## Decision

Keep optional clarification behavior. Verify numerical constraints and consequential ambiguity independently of question marks, response length or elapsed time. Do not market this small observed sample as a model ranking or as proof that Vey matches an official client. It has one observation per surface, mostly short tasks, no matched backend for ChatGPT and no independent adjudicator. The larger [equal-evidence study](prompt-study.md) shows mixed outcomes, including regressions. Long-horizon autonomy, multimedia judgment and broad subject expertise require separate evaluation.
