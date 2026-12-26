# Verification record

## Early releases · 24 December 2026 UTC

| Area | Evidence | Boundary |
| --- | --- | --- |
| Agent and tool loops | [Paired diagnostics and holdouts](https://github.com/wxen/agents-sdk/blob/main/docs/evaluation.md), three service families, synthetic memory, bounded research and a three-turn stock lookup | The direct baseline was an API call. This cannot establish equivalence to a commercial app. |
| Provider codecs | [C++ implementation and tests](https://github.com/wxen/ai-providers-sdk). Tool loops exercised real streams through a C interface and Swift transport. All three calculator results matched. | Availability of a model in a catalog does not guarantee access to paid jobs. |
| Local history | Transaction rollback, two-writer merge ordering, Unicode lookup, paging, deletion and 20 simultaneous claims. One dispatch was granted and remained claimed across reopen. | One local Mac batch wrote 10,000 small synthetic records in 186 ms. Fifty pages of 50 records took 87 ms. These timings are illustrative. |
| Media | Live transport upgrades, offline audio capture state machines, image limits, video polling and response decoding | No live microphone recordings or paid media generation were used for these tests. |
| Messaging | [IM gateway](https://github.com/wxen/im-gateway-sdk) recovery, concurrent connections, deduplication and offline platform adapters | No messages were sent to real recipients. Matrix encrypted rooms remain unsupported. |
| Apple | Mac build and signature, iPhone and iPad simulator launch, iPhone development installation, local calculator and branch UI, alternate icons across separate simulator boots | A rapid second icon change can be rejected by the OS. See [sync and parser tests](apple-integration.md) for scope. |
| Windows | An x64 Windows 11 host launched the portable build. The 1.1.0 release refreshed the official catalog. All 18 portable x64 files matched the packaged payload. | ARM64 was cross-built and verified by package extraction. A portable run is not Microsoft certification. |
| Android | Development APK verified on ARM64 hardware. A local TLS fixture exercised streaming, calculator calls, interruption, recovery and branching. | The hardware used an older Android version with a fixed icon. See [platform evidence](../platforms/shared/VERIFICATION.md). |

## Vey 1.6.0

| Check | Observation | Scope |
| --- | --- | --- |
| iPhone and iPad | Three localized home screens, fresh and restored drafts, cancel and confirm on private departure, local streaming and calculator result, message details, excluded tool on the next request | XCUITest on a physical iPhone XR and iPad (10th generation) using an isolated signing identifier. The model endpoint ran inside the test runner. |
| Model settings | The iPhone selected the million-token window and input budget. The iPad retained an ordinary draft through tool and sustained-budget changes. | Settings verification does not imply a provider accepts a particular token count. |
| Mac | A universal app, ZIP and mounted disk image passed signature and resource checks. A separate app identifier was used to capture the localized home screens. | Local development signing. |
| Android | A physical ARM64 phone ran the three-language interface, tools, budget and recovery checks. | The renderer callback was simulated. The checks did not use a microphone or play audio. |
| Windows | Native host contracts, isolated browser layouts and package readback covered x64 and ARM64. | These checks do not certify Windows installation or audio hardware. |
| Providers | Buffered replies, event streams, a depleted key, a failed backup, a late error after output or a tool result, and an unrelated error message | [Routing fixtures](../tests/apple-research-modes/Quota.swift) and [SDK test suite](https://github.com/wxen/ai-providers-sdk/tree/main/tests). |
| Runtime | [Large history and stream pressure](../tests/runtime-stress/README.md), [tool receipts near the context limit](../tests/apple-page-budget/README.md), [per-chat draft state](../tests/apple-navigation/README.md) | Generated inputs, loopback servers and disposable storage. |

The README shows a physical Mac and a real iPad application window. The Android example uses a local test model. These examples contain no service accounts or personal conversations.

## Additional evidence

The [document lookup study](../tests/document-benefit/README.md) includes 62 attempts and 93 model calls. Automatic lookup matched manual selection with more requests. A separate exploratory variation lost one arithmetic task.

The [history comparison](../tests/context-benefit/README.md) includes 108 recorded model responses and offline verification of every transmitted message array. The [aggregation plan](aggregation-evaluation.md) distinguishes preserved evidence from improvements to a model's reasoning.

The 1.1.0 Apple build passed the [local share intake](apple-sharing.md), [encrypted transfer](transfer.md) and [OCR checks](../tests/apple-ocr/README.md). A test Mac opened a localized sample from the operating system, appended its reviewed text to the composer and preserved that draft when a second file was cancelled. A separate file generated by the Web Crypto implementation opened directly into an unchecked import preview. The test discarded it without changing the application database. An iPhone simulator reached transfer review through Settings and cleared the selected appearance on cancellation. The 41 document checks passed. Vision's first accurate recognition took about 36 seconds on one Mac run. Under forced failure of the accurate engine, all 16 Chinese and Japanese controls were withheld, so the local fast fallback cannot be treated as reliable CJK recognition.


The [equal-evidence prompt study](prompt-study.md) removed unequal memory access. A second [official client spot check](official-clients.md) ran the same eight questions in guest ChatGPT, incognito Claude and Vey. The combined measurements do not establish general parity.

The [long-context study](long-context-study.md) and [follow-up](history-recovery.md) separate missing evidence from inference mistakes. The Apple app also has [voice path documentation](voice.md) and a [widget integration checklist](widget-integration.md). For a simulator-only test of the actual service editor, user permission and tool response path, see the [loopback harness](../tests/apple-ui/README.md).

[Parallel research measurements](research-quality.md) compare one high-effort answer with equivalent serial and concurrent workers. [The current host](agent-controls.md) now omits incomplete worker answers and handles report overflow locally. The earlier measurements remain tied to their tested build.

The [blinded comparison](paired-clients.md) observed 39 complete answers in four configurations. Independent reviews agreed on 121 of 124 points. One guest client observation was missing. The different interfaces and backend deployments prevent an overall non-inferiority claim.

## Reproduction

Use Xcode with Swift 6.2 or newer for native Liquid Glass. Install a C++17 compiler and SQLite development headers for the local store. The examples below use only synthetic data.

```sh
python3 scripts/vendor_sdks.py --check
scripts/test-store.sh
platforms/shared/tests/build.sh
tests/apple-files/run.sh
tests/apple-ocr/run.sh
tests/apple-transfer/run.sh
tests/apple-share/run.sh
sh platforms/shared/tests/transfer.sh
node platforms/shared/tests/history.cjs
tests/apple-media/run.sh
tests/apple-messaging/run.sh
tests/apple-voice/run.sh
tests/apple-voice/turns/run.sh
tests/apple-host/run.sh
tests/apple-settings/run.sh
platforms/apple-extensions/Tests/run.sh
tests/apple-sync/run.sh --loopback
```

Use the Vey scheme and a designated, existing empty test simulator to run the UI tests. Disable parallel testing for a single device. Tests can change the icon and create local sample conversations. A simulator can fail to present an OS icon alert on repeated changes. Inspect the effective system icon after relaunch and report denied changes separately. The primary icon is Script.

## 1.2.0 verification

The later [client trial](initiative-trial.md) has twelve fresh cases, ninety complete observations and two blinded AI reviewers. The [retrieval study](recall-precision.md) measures query preparation independently of a model answer. Its last unseen set contains 96 checks. The release host reproduced the same selected facts, scores and omissions across the four sets (402 cases with budget variants). Previously seen examples are regression checks. Correct retrieval does not imply correct reasoning.

- The [Model Lab fixture](../tests/apple-effort/README.md) checks 38 model and endpoint profiles, each with five slider values, with and without Vey instructions. A custom service can interpret identical fields differently.
- [Apple interface checks](../tests/apple-ui/README.md) observed one supplied note through correction, disabling and deletion without another request. In a separate fixture, a two-analysis plan excluded a clipped report while preserving the document. An explicit refusal on a third fixture produced one POST. A fresh draft displayed the backup recipient and remained editable on cancellation.
- Both a physical Android 12 ARM64 phone and an x64 Windows 11 host exercised the three interface languages with 24 synthetic model calls and three approved loopback searches per host. The staged builds used no personal notes, model account, or paid search. Tests checked a real excerpt and an unmatched label. A separate deployment verified the production data and executable hashes. See the [shared-client record](../platforms/shared/VERIFICATION.md).
- The public Mac application built for ARM64 and x86-64. The desktop [launcher](icons.md) carries Script only. An iPhone XR accepted the signed internal development app and reported 1.2.0 build 6. These observations do not establish App Store approval, a real voice call or a physical Android 13+ launcher change.

## Research follow-ups

The [six-case scheduling comparison](../tests/research-schedules/README.md) separated parallelism from additional model work. With three fast workers and high-effort synthesis, parallel work was quicker than serial execution on six of six cases. The single answer matched the parallel content score and took less time on four. The [paired wording check](../tests/research-attribution/README.md) stopped after two failed cases with only three complete pairs. Keep the existing synthesis paragraph.

The [document preflight](../tests/apple-research-inputs/README.md) and [precision check](../tests/apple-research-inputs/precision/README.md) distinguish missing documents from unrelated additions. Expanded matching has a usable role in a local picker, but it adds unrelated documents if used automatically. Both checks measure input coverage before generation. The sensitivity checks include deliberately ambiguous notebooks and cannot estimate how frequently this occurs in the field.

The [capability backlog](capability-research.md) separates proposed web, document and artifact work from verified behavior.

## Development verification for 1.3.1

- [Worker settings and exact library scope](../tests/apple-research-modes/README.md) cover approval changes and actual provider bodies with synthetic data. Six new invalidations blocked a dispatch, including a change that kept the same time stamp. Disabling the knowledge library does not clear the user's narrower selection.
- [Web evidence tests](../tests/apple-host/WebEvidenceChecks.swift) verify partial-page signaling at a UTF-8 byte limit, result normalization and complete JSON under heavy escaping. The [shared native test](../platforms/shared/tests/engine.cpp) failed when a highlights-only response yielded no text. It then passed for regular chat, temporary chat and both research contexts. No external search credits were consumed by those tests.
- [Excerpt selection](../tests/research-excerpts/README.md) covers 4,320 synthetic reports in three languages and two formats. The 25,920 policy projections were replayed through 21,266 unique in-memory requests after removing duplicates within each report. The results measure text retention and local input-size estimates.

## Context and web controls in 1.4

See [input ceilings and routing](context-windows.md), [web choices](web-routing.md), the [follow-up list](product-followups.md) and the [comparison plan](aggregation-evaluation.md). A check of message retention is separate from measuring whether a model uses the retained evidence.

The 1.3.1 Windows and Android packages matched all six local candidate artifacts and seven isolated test files. The x64 Windows host verified 31 payload files. Three isolated programs returned success. The Huawei ARM64 device completed a staging regression, context checks and a loopback transport test. Both hosts exercised English, Simplified Chinese and Japanese. ARM64 Windows was cross-built and checked by extraction. These results describe 1.3.1 only. Its shared Settings footer still displayed the preceding 1.3.0 text. The 1.4 source includes a [version consistency check](../scripts/check_versions.py).

## Follow-up · 1.4.1

The [built-in web check](../tests/apple-built-in-web/README.md) verified an official result and two method names without a paid web API. The [media exercise](../tests/media-routing/README.md) checks actual first-response proposals and their serialized tool arguments before permission. The [repeated passage study](../tests/document-references/README.md) kept literal results after a correct answer was lost. Tests used synthetic inputs and no live media generation.

An existing iPhone simulator with a disposable app identifier opened both [voice entry points](voice.md) in 37.355 seconds, restored the same draft and issued no loopback model request. The native voice boundary test used synthetic callbacks. Runtime audio and hardware interruptions were outside that test. Windows and Android retain their explicit, user-selected search and link actions and do not use the Apple media selector.

The current chat source also passed [149 Canvas assertions](../tests/apple-canvas/README.md), complete Swift concurrency checking in Swift 5 language mode with warnings as errors for 78 sources on both Apple SDKs, and a replay of every observed media approval after the tool delivery type change. The [gateway shortcut](provider-sign-in.md) received only synthetic destination checks.
