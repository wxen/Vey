# Verification record · 24 December 2026 UTC

| Area | Evidence | Boundary |
| --- | --- | --- |
| Agent and tool loops | [Paired diagnostics and holdouts](https://github.com/wxen/agents-sdk/blob/main/docs/evaluation.md), three service families, synthetic memory, bounded research and a three-turn stock lookup | The direct baseline was an API call. This cannot establish equivalence to a commercial app. |
| Provider codecs | [C++ implementation and tests](https://github.com/wxen/ai-providers-sdk). Tool loops exercised real streams through a C interface and Swift transport. All three calculator results matched. | Availability of a model in a catalog does not guarantee access to paid jobs. |
| Local history | Transaction rollback, two-writer merge ordering, Unicode lookup, paging, deletion and 20 simultaneous claims. One dispatch was granted and remained claimed across reopen. | One local Mac batch wrote 10,000 small synthetic records in 186 ms. Fifty pages of 50 records took 87 ms. These timings are illustrative. |
| Media | Live transport upgrades, offline audio capture state machines, image limits, video polling and response decoding | No live microphone recordings or paid media generation were used for these tests. |
| Messaging | [IM gateway](https://github.com/wxen/im-gateway-sdk) recovery, concurrent connections, deduplication and offline platform adapters | No messages were sent to real recipients. Matrix encrypted rooms remain unsupported. |
| Apple | Mac build and signature, iPhone and iPad simulator launch, iPhone development installation, local calculator and branch UI, alternate icons across separate simulator boots | A rapid second icon change can be rejected by the OS. See [sync and parser tests](apple-integration.md) for scope. |
| Windows | An x64 Windows 11 host launched the portable build. The 1.0.1 network layer loaded the two public catalogs. The application refreshed the online catalog. | ARM64 was cross-built and verified by package extraction. A portable run is not Microsoft certification. |
| Android | Development APK verified on ARM64 hardware. A local TLS fixture exercised streaming, calculator calls, interruption, recovery and branching. | The hardware used an older Android version with a fixed icon. See [platform evidence](../platforms/shared/VERIFICATION.md). |

## Additional evidence

The [equal-evidence prompt study](prompt-study.md) removed unequal memory access. A second [official client spot check](official-clients.md) ran the same eight questions in guest ChatGPT, incognito Claude and Vey. The combined measurements do not establish general parity.

The [long-context study](long-context-study.md) and [follow-up](history-recovery.md) separate missing evidence from inference mistakes. The Apple app also has [voice path documentation](voice.md) and a [widget integration checklist](widget-integration.md). For a simulator-only test of the actual service editor, user permission and tool response path, see the [loopback harness](../tests/apple-ui/README.md).

[Parallel research measurements](research-quality.md) compare one high-effort answer with equivalent serial and concurrent workers. [The current host](agent-controls.md) now omits incomplete worker answers and handles report overflow locally. The earlier measurements remain tied to their tested build.

## Reproduction

Use Xcode with Swift 6.2 or newer for native Liquid Glass. Install a C++17 compiler and SQLite development headers for the local store. The examples below use only synthetic data.

```sh
python3 scripts/vendor_sdks.py --check
scripts/test-store.sh
platforms/shared/tests/build.sh
tests/apple-files/run.sh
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
