# Measuring Vey's contribution

Treat two questions separately. Does Vey improve the response when the model and evidence stay fixed? Can a person finish a task that needs more than one capability without switching applications?

## Existing evidence and limits

- [Media routing](../tests/media-routing/README.md) tested actual first responses with the original and updated tool inventories. Both intended permission prompts were reached in 1/9 and 7/9 cases respectively. No permission was granted. The media services received nothing. This result concerns complementary availability and intent recognition, with visual quality still unmeasured.
- [Repeated passage comparison](../tests/document-references/README.md) found fewer input tokens on two models. One correct answer was lost in six changed hosted pairs. Keep literal document results.
- The [local document study](../tests/document-benefit/README.md) compares a direct question, a manually chosen source and ordinary Vey access. Both methods with evidence scored 18/18. One parallel lookup also sent two unnecessary notes.
- The [history experiment](../tests/context-benefit/README.md) used 18 synthetic dialogues. Under the simulated short limit DeepSeek Flash passed six. With approved longer history it passed 18, tying the manual full transcript. Qwen3 0.6B passed two in every arm. The short and longer routes had different evidence, so this comparison supports context delivery only.
- The [equal-evidence prompt study](prompt-study.md), [first decision trial](initiative-trial.md) and [replication](decision-replication.md) cover different conditions. The web surfaces do not expose a reliable match for every backend or inference budget. Preserve the negative inventory example and the second trial's ceiling effects.
- The [scheduling comparison](../tests/research-schedules/README.md) measures response quality, latency, calls and context separately. Parallel work beat equivalent serial scheduling but tied the single answer on the content score. The parent consumed more input than a single answer in that experiment.
- A request that reaches an appropriate service is routing evidence. A retained document or a well-formed artifact is input or delivery evidence. None of those alone establishes that the answer, image or video is better.

## Next study A · matched model

Freeze the provider, model ID and revision when known, account class, endpoint, configuration, evidence, input and output ceilings, native effort, tool definitions, date and task language. Randomize paired order and use fresh conversations. Compare the direct API, Vey with the same evidence, and one prespecified change at a time. Record web clients separately when exact parity cannot be verified.

Use new English, Chinese and Japanese tasks with one objectively checkable deliverable each. Include conflicting project versions, sparse notes, a mistaken assumption, a valid reason to ask a question, a case where asking wastes time, and a long thread with a correction near the middle. Publish the task set and grading key independently of responses. A primary pass requires all critical constraints, no unsupported decisive claim and a usable deliverable. Score omissions, initiative and unsupported claims independently. Two blind evaluations and a blinded tie review precede unmasking. Count timeouts and declined requests in completion rates. Record latency percentiles, calls, tokens and cost where known. Keep the task, not the number of scored statements, as the comparison unit.

## Next study B · complementary capabilities

Compare the best configured single-provider workflow with Vey's selected combination and a manual workflow using the exact same services. Use an eligible image service and an eligible video service as candidate roles. Recheck the actual supported operations and entitlements before assigning either role. A brand is not a quality ranking.

For example, prepare a product still from an owned brief, then make a short motion asset preserving the approved subject, palette and orientation. In a matched downstream comparison, provide identical approved input bytes to both video paths. Independently grade task completion, identity and layout fidelity, motion quality, editability, handoff errors, user interventions, total time and monetary cost. Include a missing video entitlement, a changed source image and refusal to transfer an asset. No additional recipient may receive an image without approval. A missing capability counts as an availability gap and cannot be scored as a bad visual output.

The local document and calculator study above covers the first stage. For the next comparison use a separately approved web source. Preserve the exact original material, tool outputs, missing or altered rows, final answer and output file hashes. Record whether the extra service filled a necessary gap or merely added work.

## Reporting rule

Register a practical margin and primary endpoints before a fresh comparison. Report wins, ties, losses, uncertainty, failed operations and differences in model access. Describe a gain only for the measured workload. Do not claim universal parity, fewer errors, cheaper work or better media from integration alone. No live image-versus-video quality comparison is reported in this plan.
