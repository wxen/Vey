# Can one chat request reach both visual services?

**In a follow-up with the two actual client selectors, 1 of 9 prompts on 1.4.0 and 7 of 9 on the integrated 1.4.1 candidate produced both correct permission requests on the first model response.** Six improved, three tied and none regressed. An app needs to make a capability visible before a model can request it. A user still has to approve each recipient.

This is a text-only test of proposals and host-level review, performed on 24 December 2026 UTC. No image, animation, video or sound was generated. No real asset, browser session or credential was supplied to a media service. The host denied every permission. The experiment therefore measures neither visual quality nor successful service entitlement, completion of a media job, actual handoff of one asset to a second service, or a user seeing a completed file.

## Development comparison

An independent author created [18 fictional briefs](design/README.md) in Chinese, English and Japanese. [The initial plan](plan.md) was fixed after checking available schemas but before collecting responses. Nine requests explicitly needed two independent deliverables, six needed only one medium and three requested prose. We kept the chat service and API settings fixed at `deepseek-flash`, low native effort, default sampling, thinking enabled, non-streaming and a 1,024-token output cap. Each arm received one response opportunity. Order alternated within each case. The two media slots used the existing image and video presets with synthetic local identities.

| Client input | Paired / 9 | Still / 3 | Video / 3 | Text / 3 | Correct / 18 | Approval requests |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| A · 1.4.0 selector | 0 | 2 | 3 | 3 | 8 | 9 |
| F · Both definitions always offered | 9 | 3 | 3 | 3 | 18 | 24 |

With an image slot alone (I), or a video slot alone (V), none of the nine paired requests could receive both definitions. We used local inventory checks for I and V instead of charging for conditions incapable of reaching both targets. In A both were configured, yet five paired requests showed neither function and four showed one. In F the test harness made both definitions available. That also enabled the normal tool instruction on requests that previously had no tools. There was no instruction forcing the model to use them. Only the first typed response counted. A real assistant might propose a second operation after the first result.

A sent 5,034 input tokens including 1,280 reported cache hits and used 8,371 output tokens. F sent 8,878 including 4,480 cache hits and used 4,855 output tokens. Two A responses ended at the cap. Median request times were 2,365.5 ms and 1,928 ms. Different cache hits, generated text and tool calls make these timings unsuitable for a general speed comparison. F is an experimental control and is not the released behavior.

The [Swift replay](Route.swift) used the ordinary request builder, response parser, tool validator and authorization callback. To pass, the exact number of requested operations must match. Each function needs a nonempty prompt and the correct review destination. Text controls require completed nonempty text and no calls. The two earlier incomplete answers remain failures. The 33 proposed briefs were shuffled and separated from their conditions. Two independent AI evaluators marked all 99 prespecified content anchors present, including colors and counts when specified. The [blinded input](anonymized.json), [first review](ratings-one.json), [second review](ratings-two.json) and [unmasking map](keying.json) permit checking all grades. This says nothing about whether a rendered asset would preserve those details.

## Follow-up with actual selectors

The integrated client offers tools on demand through [MCP Tools SDK 1.1.0](https://github.com/wxen/mcp-tools-sdk/tree/0f6dc3b60eec6761260c4c63cf3c97b04e500f87/tests/selection). The [follow-up](confirmation/plan.md) takes all nine paired requests from the final SDK panel. They are distinct from the 18 development tasks. The tool inventory counts were known before this model comparison. The selector had been fixed before that panel was opened.

| Outcome | L · 1.4.0 | N · 1.4.1 candidate |
| --- | ---: | ---: |
| Correct pairs on first response | 1/9 | 7/9 |
| Host permission requests | 4 | 16 |
| Duplicate or wrong recipient cases | 1 | 0 |
| Output cap stops | 4 | 0 |

The two N misses were English requests for a botanical plate with a clip and a poster with a separate animation. The model saw only one relevant media operation and proposed the video. One older request proposed the video tool twice and failed the exact-pair criterion. Neither selector determines whether a user grants permission. All 20 follow-up proposals stopped before a media operation. The receiving model made no decision about permissions.

The 18 paired observations used 17 hosted calls, since one pair had identical request bodies and shared a single response. These 17 calls totaled 6,498 input tokens (2,560 reported cached) and 10,972 output tokens. Median duration was 3,300 ms across these calls. No comparative latency claim is made. The [retained responses](confirmation/observed.ndjson) also include two extra development checks, which are excluded from those totals.

As an adoption check only, the integrated release selected the intended set on all 18 development tasks. Seven of the inputs were identical to A and nine to F. We replayed their already observed replies. The two changed inputs received new text calls. All 18 passed in this mixed replay. Training on development failures, reuse of responses and the tiny samples make this an engineering regression check.

## Reproduction

Run the following commands from the repository root with Python 3.11 or newer. They check the prepared bodies against both collected schedules, projected tool arguments, approvals, paired scores, usage and the blinded reviews. No account is required. The checker treats recorded prose and code as inert text.

```sh
python3 -IB tests/media-routing/design/validate.py
python3 -IB tests/media-routing/score.py | cmp - tests/media-routing/summary.json
```

To run the step through the app again on macOS with Xcode, provide the source at [the 1.4.0 build commit](https://github.com/wxen/Vey/tree/99b52ee60d3a1296eb252008babfa1bfa58c4994) and [the client adoption commit](https://github.com/wxen/Vey/tree/f7cc8f9de6b3f14cecf5ac58bfe2628e6d3a8fe1) matching the [adoption inputs](confirmation/adopted.sha256). Output directories and files must be new. The two build helpers check all compiled sources before running. The test process has networking denied.

```sh
t=tests/media-routing
bash "$t/build.sh" "$OLD_SOURCE" "$OLD_OUTPUT"
bash "$t/build-adopted.sh" "$NEW_SOURCE" "$NEW_OUTPUT"
python3 -IB "$t/capture.py" "$OLD_OUTPUT" first.json
cmp first.json "$t/projections.json"
python3 -IB "$t/capture.py" "$OLD_OUTPUT" replay.json --replay "$t/observed.ndjson"
cmp replay.json "$t/replayed.json"
python3 -IB "$t/adoption.py" "$NEW_OUTPUT/host-N"
python3 -IB "$t/confirmation/trial.py" "$OLD_OUTPUT/host-A" "$NEW_OUTPUT/host-N" paired.json --replay "$t/confirmation/observed.ndjson"
cmp paired.json "$t/confirmation/recheck.json"
```

The model adapter was limited to first-round text calls at the [chat endpoint](https://api-docs.deepseek.com/api/create-chat-completion/). Only public fields and synthetic data are retained. Provider identifiers were replaced with per-response handles. Each denied call can lead to a locally intercepted follow-up request with a fixed placeholder. No follow-up request was transmitted. Transport wrapper digests are for provenance. Local records do not independently attest to server versions. No result here ranks an image or video vendor.
