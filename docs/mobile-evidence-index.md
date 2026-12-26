# Evidence index for client behavior

Reviewed 26 December 2026 UTC. Internal Vey paths use baseline commit 2b401c5c5b931effe2096c99d24855a4ae7f9a92. Upstream links identify the exact source revision inspected. Product documentation and OS guides can change. The [source manifest](mobile-sources.json) also records the Git blob IDs of upstream files.

The code entries are observations from selected files. They do not establish how often a feature is used, whether it improves model quality, or whether a commercial client shares the same architecture.

## Vey 1.5.0 baseline

| Reference | File and lines | Observed behavior |
|---|---|---|
| V01 | [tools.cpp L680–698](../vendor/mcp-tools-sdk/src/tools.cpp#L680-L698) | Configured selection bypasses ordinary term scoring and keys exclusions by source and method. |
| V02 | [tools.cpp L805–848](../vendor/mcp-tools-sdk/src/tools.cpp#L805-L848) | Exceeding the configured function cap fails explicitly. The serialized output has deterministic names and a source binding table. |
| V03 | [Services.swift L523–534](../platforms/apple/Settings/Services.swift#L523-L534) | Apple admits up to eight MCP servers after explicit triggers and route checks. |
| V04 | [Connectors.swift L173–196](../platforms/apple/Integrations/Connectors.swift#L173-L196) | MCP cache storage is scoped to stateless responses with valid lifetimes. |
| V05 | [Connectors.swift L217–245](../platforms/apple/Integrations/Connectors.swift#L217-L245) | Apple can return a partial uncached list when byte or cursor limits end a traversal. |
| V06 | [engine.cpp L1218–1251](../platforms/shared/native/engine.cpp#L1218-L1251) | The shared host rejects certain incomplete configured pages with a limit error. |
| V07 | [engine.cpp L2636–2668](../platforms/shared/native/engine.cpp#L2636-L2668) | The shared model route discovers one peer, filters reserved web methods and estimates schema cost. |
| V08 | [app.js L488–518](../platforms/shared/ui/app.js#L488-L518) | A selected eligible official model may provide chat search and reading. The shared interface stores one MCP choice. |
| V09 | [Session.swift L269–316](../platforms/apple/App/Session.swift#L269-L316) | Apple builds a local preview from a policy snapshot rather than performing remote discovery. |
| V10 | [app.js L1984–2004](../platforms/shared/ui/app.js#L1984-L2004) | The former shortcut handler saves the off operation for a tap anywhere on a source chip. |
| V11 | [app.js L2217–2226](../platforms/shared/ui/app.js#L2217-L2226) | An absent service sets the saved destination version to zero. |
| V12 | [app.js L2192–2203](../platforms/shared/ui/app.js#L2192-L2203) | The previous history renderer replaced all visible rows and forced scroll on its non-prepend path. |
| V13 | [app.js L2981–2998](../platforms/shared/ui/app.js#L2981-L2998) | The incremental path decides whether to follow before updating the output. |
| V14 | [app.js L3510–3539](../platforms/shared/ui/app.js#L3510-L3539) | The previous completion and failure paths rebuilt all rows and triggered another scroll. |
| V15 | [ChatPage.swift L354–390](../platforms/apple/UI/ChatPage.swift#L354-L390) | Apple tracks follow mode, provides a return button and scrolls the tail as output grows. |
| V16 | [Session.swift L461–506](../platforms/apple/App/Session.swift#L461-L506) | Switching threads or starting a new one resets current work and clears the composer. |
| V17 | [VeyApp.swift L15–23](../platforms/apple/App/VeyApp.swift#L15-L23) | Mac keyboard commands enter the new chat path. |
| V18 | [Workspace.swift L171–219](../platforms/apple/UI/Workspace.swift#L171-L219) | Sidebar navigation passes through the shared session. |
| V19 | [app.js L1692–1731](../platforms/shared/ui/app.js#L1692-L1731) | Shared clients persist messages, gate navigation during pending work and review draft loss. |
| V20 | [Session.swift L848–913](../platforms/apple/App/Session.swift#L848-L913) | Apple discards late events from former turns. Completed and interrupted response state is assembled before persistence. |
| V21 | [app.js L3440–3464](../platforms/shared/ui/app.js#L3440-L3464) | A user message enters storage pending. The remaining draft is cleared on submission. |
| V22 | [MainActivity.java L128–160](../platforms/android/src/app/wxen/vey/MainActivity.java#L128-L160) | The baseline main renderer sets local assets and a message port without a renderer loss callback. |
| V23 | [ReportView.java L98–117](../platforms/android/src/app/wxen/vey/ReportView.java#L98-L117) | The separate Android report form already handles renderer loss. |
| V24 | [Bridge.java L106–112](../platforms/android/src/app/wxen/vey/Bridge.java#L106-L112) | Closing the Android bridge cancels native work and discards its staged photo. |
| V25 | [MainActivity.java L555–578](../platforms/android/src/app/wxen/vey/MainActivity.java#L555-L578) | Android background and activity destruction have different teardown behavior. |
| V26 | [Session.swift L400–424](../platforms/apple/App/Session.swift#L400-L424) | Apple guards late progress captions and removes the waiting message on the first visible response. |
| V27 | [Activity.swift L70–123](../platforms/apple/Agent/Activity.swift#L70-L123) | Apple summarizes outcomes without giving the optional narrator raw model-private thinking. |
| V28 | [app.js L2951–2987](../platforms/shared/ui/app.js#L2951-L2987) | Shared progress is phase and result driven and clears in event order. |
| V29 | [LiveStatus.swift L46–88](../platforms/apple/Integrations/LiveStatus.swift#L46-L88) | Lock-screen progress skips brief tasks, excludes private conversations and limits update frequency. |
| V30 | [MessageCell.swift L264–309](../platforms/apple/UI/MessageCell.swift#L264-L309) | The Apple view splits fence blocks before applying a streaming plain-text fallback to long prose. |
| V31 | [Wire.swift L238–245](../platforms/apple/Network/Wire.swift#L238-L245) | Dropped stream fragments fail and cancel the request instead of presenting incomplete bytes as success. |
| V32 | [Wire.swift L452–471](../platforms/apple/Network/Wire.swift#L452-L471) | The inbound stream buffer is bounded by fragment count. |
| V33 | [MainActivity.java L489–512](../platforms/android/src/app/wxen/vey/MainActivity.java#L489-L512) | Android acknowledges the queued chunks after handing them to TextToSpeech. |
| V34 | [app.js L2159–2169](../platforms/shared/ui/app.js#L2159-L2169) | The former shared reply button queues playback. The separate stop chip is rendered elsewhere. |
| V35 | [main.cpp L257–264](../platforms/windows/src/main.cpp#L257-L264) | The Windows speech adapter uses an asynchronous voice request and purge operation. |
| V36 | [VoiceReader.swift L49–83](../platforms/apple/Voice/VoiceReader.swift#L49-L83) | Apple toggles the current reply and cancels or replaces playback. |
| V37 | [LivePage.swift L139–161](../platforms/apple/Voice/LivePage.swift#L139-L161) | Apple voice chooses available modes and ends on backgrounding. |
| V38 | [AndroidManifest.xml L17–30](../platforms/android/AndroidManifest.xml#L17-L30) | The main Android activity receives text shares and selected text. |
| V39 | [MainActivity.java L181–202](../platforms/android/src/app/wxen/vey/MainActivity.java#L181-L202) | A single pending string carries incoming text to the renderer. |
| V40 | [app.js L2766–2781](../platforms/shared/ui/app.js#L2766-L2781) | Shared incoming text is appended to the editable draft after basic checks. |
| V41 | [ShareDraftView.swift L12–53](../platforms/apple/Integrations/ShareDraftView.swift#L12-L53) | Apple has a draft handoff guard and single-scene ownership. |
| V42 | [ResearchPlan.swift L12–51](../platforms/apple/Agent/ResearchPlan.swift#L12-L51) | An automatic plan differs from an explicitly selected worker count and can be narrowed. |
| V43 | [app.css L400–413](../platforms/shared/ui/app.css#L400-L413) | Compact-height composer constraints and the reduced motion rule already exist. |
| V44 | [request.hpp L565–575](../vendor/ai-providers-sdk/src/request.hpp#L565-L575) | The shared provider SDK sends stable Responses guidance through top-level instructions with storage disabled. |
| V45 | [responses.hpp L29–47](../vendor/ai-providers-sdk/src/responses.hpp#L29-L47) | The Responses continuation guard locks the request identity and history. |
| V46 | [decoder.hpp L16–45](../vendor/ai-providers-sdk/src/decoder.hpp#L16-L45) | DeepSeek provider hit and miss values take precedence over aliases in the same frame. |
| V47 | [ToolDiscovery.swift L4–55](../platforms/apple/Agent/ToolDiscovery.swift#L4-L55) | Apple catalog cache keys include thread, credential and route context. Private requests do not reuse them. |
| V48 | [ToolDiscovery.swift L128–183](../platforms/apple/Agent/ToolDiscovery.swift#L128-L183) | Configured selection and discovery use separate limits with bounded concurrent requests. |
| V49 | [Tools.swift L328–385](../platforms/apple/Agent/Tools.swift#L328-L385) | Built-in definitions reflect local sources and settings. Discovery is a separate step. |
| V50 | [ChatPage.swift L160–169](../platforms/apple/UI/ChatPage.swift#L160-L169) | New chat and private chat invoke the session from the toolbar. |
| V51 | [Workspace.swift L74–99](../platforms/apple/UI/Workspace.swift#L74-L99) | The Apple split view controls its compact selection independently from sidebar visibility. |
| V52 | [ChatTransport.swift L162–203](../platforms/apple/Agent/ChatTransport.swift#L162-L203) | The Apple streaming bridge treats the first printable content separately from coalesced updates. |

## Kelivo

| Reference | File and lines | Observed behavior |
|---|---|---|
| K01 | [tool_handler_service.dart L342–361](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/features/home/services/tool_handler_service.dart#L342-L361) | Checks model capability and avoids duplicating provider search and fetch operations. |
| K02 | [tool_handler_service.dart L642–684](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/features/home/services/tool_handler_service.dart#L642-L684) | Rechecks an MCP method and its authorization policy after the user response. |
| K03 | [mcp_tool_service.dart L596–653](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/core/services/mcp/mcp_tool_service.dart#L596-L653) | Constructs routes for enabled methods of selected servers. Reserves local names and resolves collisions. |
| K04 | [tool_approval_service.dart L128–161](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/features/home/services/tool_approval_service.dart#L128-L161) | Scopes an approval by conversation and call. Rejects certain conflicting request IDs. |
| K05 | [tool_loop_runner.dart L78–98](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/core/services/api/generation/tool_loop_runner.dart#L78-L98) | Defines a bounded set of tools eligible for overlapping execution. |
| K06 | [tool_loop_runner.dart L284–317](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/core/services/api/generation/tool_loop_runner.dart#L284-L317) | Checks cancellation, available slots and conflicts before dispatch. |
| K07 | [tool_schema_overrides.dart L66–103](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/core/services/tools/tool_schema_overrides.dart#L66-L103) | Restricts description overrides to recognized tools. Copies definitions before updating text. |
| K08 | [request_tool_declarations.dart L60–98](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/core/services/api/request_tool_declarations.dart#L60-L98) | Records provider-visible declarations after filtering. A calling mode can narrow the usable set. |
| K09 | [home_page_controller.dart L539–564](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/features/home/controllers/home_page_controller.dart#L539-L564) | Binds editing state to a conversation with a serial for ownership changes. |
| K10 | [chat_input_bar_conversation_switch_send_test.dart L61–81](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/test/features/home/widgets/chat_input_bar_conversation_switch_send_test.dart#L61-L81) | A cross-conversation regression test checks which draft is sent. |
| K11 | [home_page_controller.dart L4425–4446](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/features/home/controllers/home_page_controller.dart#L4425-L4446) | Lifecycle transitions flush drafts, release inactive caches and gate presentation. |
| K12 | [chat_service.dart L1282–1302](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/core/services/chat/chat_service.dart#L1282-L1302) | Releases inactive messages but prevents treating temporary and streaming state as disposable. |
| K13 | [chat_service.dart L1322–1354](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/core/services/chat/chat_service.dart#L1322-L1354) | Budgets completed cached entries by approximate bytes and count. |
| K14 | [chat_database_repository.dart L8295–8355](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/core/database/chat_database_repository.dart#L8295-L8355) | Pairs each checkpoint sequence with a generation and records the target revision. |
| K15 | [chat_database_repository_streaming_checkpoint_test.dart L110–181](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/test/core/database/chat_database_repository_streaming_checkpoint_test.dart#L110-L181) | Tests dirty-part updates, rollback and tail truncation. |
| K16 | [long_tool_session_bench.dart L28–121](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/test/perf/long_tool_session_bench.dart#L28-L121) | Feeds histories of 10 through 5,000 completed calls to a projection benchmark and counts revisited parts. |
| K17 | [IncomingShareInbox.swift L30–77](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/ios/IncomingShare/IncomingShareInbox.swift#L30-L77) | Uses a per-share directory, atomic manifest, pending enumeration and cleanup for independent processes. |
| K18 | [IncomingShareHandler.kt L151–193](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/android/app/src/main/kotlin/com/psyche/kelivo/IncomingShareHandler.kt#L151-L193) | Distinguishes single and multiple incoming shares. Counts files beyond the app limit. |
| K19 | [MobileBackgroundHandler.swift L351–380](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/ios/Runner/MobileBackgroundHandler.swift#L351-L380) | Sends an expiration event with affected IDs when background runtime runs out. |
| K20 | [BackgroundRuntime.kt L191–238](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/android/app/src/main/kotlin/com/psyche/kelivo/background/BackgroundRuntime.kt#L191-L238) | Reconciles a foreground runtime with active tasks and publishes stop or interruption. |
| K21 | [DeviceLocalToolsHandler.kt L47–95](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/android/app/src/main/kotlin/com/psyche/kelivo/DeviceLocalToolsHandler.kt#L47-L95) | Handles calendar permission checks and detaching an activity with pending callbacks. |
| K22 | [DeviceLocalToolsHandler.swift L22–61](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/ios/Runner/DeviceTools/DeviceLocalToolsHandler.swift#L22-L61) | Separates platform capabilities and permission checks on iOS. |
| K23 | [streaming_tool_events.dart L56–78](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/lib/features/home/controllers/streaming_tool_events.dart#L56-L78) | Uses call IDs when merging progress. A fallback name match can be ambiguous for duplicate concurrent names. |
| K24 | [chat_service_cache_lifecycle_test.dart L136–181](https://github.com/Chevey339/kelivo/blob/2c9c19d3092f4b0cc5fd3f13006a44529a4a32c4/test/core/services/chat/chat_service_cache_lifecycle_test.dart#L136-L181) | Tests protection of an active response, post-completion trimming, background release and reload. |

## Operit

| Reference | File and lines | Observed behavior |
|---|---|---|
| O01 | [ToolProgressBus.kt L7–58](https://github.com/AAswordman/Operit/blob/5311d673a40ab013bec183b727b4ce69e79427b3/app/src/main/java/com/ai/assistance/operit/core/tools/ToolProgressBus.kt#L7-L58) | Combines priority, activity level and completion state to choose the latest visible progress. |
| O02 | [ClassicChatInputSection.kt L392–420](https://github.com/AAswordman/Operit/blob/5311d673a40ab013bec183b727b4ce69e79427b3/app/src/main/java/com/ai/assistance/operit/ui/features/chat/components/style/input/classic/ClassicChatInputSection.kt#L392-L420) | The composer can distinguish task summaries from currently active individual tools. |
| O03 | [RevisableTextStreamRemember.kt L29–65](https://github.com/AAswordman/Operit/blob/5311d673a40ab013bec183b727b4ce69e79427b3/app/src/main/java/com/ai/assistance/operit/ui/features/chat/components/RevisableTextStreamRemember.kt#L29-L65) | Separates checkpoints from rollback in a streaming renderer. Its unbounded replay setting is unsuitable as a Vey default. |
| O04 | [AIForegroundService.kt L288–360](https://github.com/AAswordman/Operit/blob/5311d673a40ab013bec183b727b4ce69e79427b3/app/src/main/java/com/ai/assistance/operit/api/chat/AIForegroundService.kt#L288-L360) | A notification can send the user back to the relevant chat. |
| O05 | [ToolExecutionManager.kt L268–311](https://github.com/AAswordman/Operit/blob/5311d673a40ab013bec183b727b4ce69e79427b3/app/src/main/java/com/ai/assistance/operit/api/chat/enhance/ToolExecutionManager.kt#L268-L311) | Separates cancellation from a tool runtime error. |

## ChatMCP

| Reference | File and lines | Observed behavior |
|---|---|---|
| C01 | [mcp_server_provider.dart L236–257](https://github.com/daodao97/chatmcp/blob/ccfd10a427121a1169ed2d4f7e7040cd61a6787a/lib/provider/mcp_server_provider.dart#L236-L257) | Category switch state and remote listing are separate. The fallback expression is false despite the nearby comment. |
| C02 | [serve_state_provider.dart L49–62](https://github.com/daodao97/chatmcp/blob/ccfd10a427121a1169ed2d4f7e7040cd61a6787a/lib/provider/serve_state_provider.dart#L49-L62) | The server state view synchronizes its enabled flags from category preferences. |

## RikkaHub

| Reference | File and lines | Observed behavior |
|---|---|---|
| R01 | [AgentLoop.kt L50–84](https://github.com/rikkahub/rikkahub/blob/abf370ac8d7028b463b21495eb0aa6d649b49967/ai/src/main/java/me/rerere/ai/agent/AgentLoop.kt#L50-L84) | Distinguishes completed, paused, approval and limit stops. |
| R02 | [AgentLoop.kt L176–210](https://github.com/rikkahub/rikkahub/blob/abf370ac8d7028b463b21495eb0aa6d649b49967/ai/src/main/java/me/rerere/ai/agent/AgentLoop.kt#L176-L210) | Associates execution, start and finish with a tool call ID. |
| R03 | [ChatScrollAnchor.kt L40–104](https://github.com/rikkahub/rikkahub/blob/abf370ac8d7028b463b21495eb0aa6d649b49967/app/src/main/java/me/rerere/rikkahub/ui/pages/chat/ChatScrollAnchor.kt#L40-L104) | Maintains a message anchor and distinguishes self-scrolling from user scrolling. |
| R04 | [ChatScrollAnchor.kt L181–198](https://github.com/rikkahub/rikkahub/blob/abf370ac8d7028b463b21495eb0aa6d649b49967/app/src/main/java/me/rerere/rikkahub/ui/pages/chat/ChatScrollAnchor.kt#L181-L198) | Restores a pinned position after layout settles, including completion changing tail height. |
| R05 | [ChatGenerationForegroundService.kt L82–133](https://github.com/rikkahub/rikkahub/blob/abf370ac8d7028b463b21495eb0aa6d649b49967/app/src/main/java/me/rerere/rikkahub/service/ChatGenerationForegroundService.kt#L82-L133) | Tracks active work by generation ID and handles service release without assuming a stopped process can repeat work. |

## Open WebUI

| Reference | File and lines | Observed behavior |
|---|---|---|
| S01 | [Messages.svelte L69–97](https://github.com/open-webui/open-webui/blob/8f8ff29b4c6e869049ccc915b2d73ab5ff3f03d4/src/lib/components/chat/Messages.svelte#L69-L97) | Tracks first-message position over history prepends. |
| S02 | [Messages.svelte L505–523](https://github.com/open-webui/open-webui/blob/8f8ff29b4c6e869049ccc915b2d73ab5ff3f03d4/src/lib/components/chat/Messages.svelte#L505-L523) | Checks proximity to the end before automatic scrolling. |

## OpenAI Agents SDK

| Reference | File and lines | Observed behavior |
|---|---|---|
| A01 | [mcp.md L474–519](https://github.com/openai/openai-agents-python/blob/9df823344a055f074ff9758cf97e3887b0f0c586/docs/mcp.md#L474-L519) | Documents explicit static method allow/block lists separately from dynamic filtering. |
| A02 | [mcp.md L581–596](https://github.com/openai/openai-agents-python/blob/9df823344a055f074ff9758cf97e3887b0f0c586/docs/mcp.md#L581-L596) | Documents cursor traversal, catalog caching and invalidation. |
| A03 | [streaming.md L5–34](https://github.com/openai/openai-agents-python/blob/9df823344a055f074ff9758cf97e3887b0f0c586/docs/streaming.md#L5-L34) | Distinguishes a message event from the end of a run. Recommends selecting public progress data. |

## Codex

| Reference | File and lines | Observed behavior |
|---|---|---|
| X01 | [app_tool_policy.rs L289–337](https://github.com/openai/codex/blob/2c3aa99b28a441c46d5ccff3deb0e794d7cef93b/codex-rs/connectors/src/app_tool_policy.rs#L289-L337) | Computes effective approval independently of whether the connector and method are enabled. |

## Product and platform documentation

| Reference | Publisher and guide | Observed contract |
|---|---|---|
| D01 | [OpenAI · Search in ChatGPT](https://help.openai.com/en/articles/9237897-searching-the-web-with-chatgpt) | Automatic search is possible. A manual control and source review are also documented. |
| D02 | [OpenAI · Deep research in ChatGPT](https://help.openai.com/en/articles/10500283-deep-research-in-chatgpt) | An editable plan, source choices, progress, interruption and citations define the research workflow. |
| D03 | [OpenAI · Voice dictation FAQ](https://help.openai.com/en/articles/12168547-voice-dictation-faq) | Dictation produces editable text before sending. |
| D04 | [OpenAI · Classic mobile experience](https://help.openai.com/en/articles/8142208-using-the-chatgpt-mobile-app-classic-experience) | This guide distinguishes the classic mobile experience. The guide cautions about switching while work is active. |
| D05 | [Anthropic via Apple · Claude by Anthropic, iPad product listing](https://apps.apple.com/us/app/claude-by-anthropic/id6473753684?platform=ipad) | Publisher listing describes multilingual spoken conversations and iterative writing. No service login or authenticated session was involved. |
| D06 | [Google · Gemini Live on Android](https://support.google.com/gemini/answer/15274899?co=GENIE.Platform%3DAndroid&hl=en) | Voice supports interruptions and hold. Screen sharing ceases on hold or lock. Background features have prerequisites. |
| D07 | [Google · Gemini Live on iPhone and iPad](https://support.google.com/gemini/answer/15274899?co=GENIE.Platform%3DiOS&hl=en) | Hold, screen sharing, camera and background states have distinct behavior. |
| D08 | [Doubao · Memory FAQ](https://www.doubao.com/legal/memory_faq) | Settings and individual removal are visible. Explicit memories and inferred summaries may diverge. |
| D09 | [MCP · Tools, 2026-07-28](https://modelcontextprotocol.io/specification/2026-07-28/server/tools) | Covers deterministic ordering, caller-dependent capabilities, pagination, caching, change notifications and name collision handling. |
| D10 | [MCP · Progress, 2026-07-28](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/progress) | A progress token belongs to a request. Values increase even when the total is unknown. |
| D11 | [DeepSeek · Context caching](https://api-docs.deepseek.com/guides/kv_cache/) | Persisted prefix boundaries and time to persist affect matching. Observations include separate cache hit and miss fields. |
| D12 | [OpenAI · API prompt caching](https://developers.openai.com/api/docs/guides/prompt-caching) | The guide lists schema order and effort as possible cache inputs. For GPT-5.6 and newer it distinguishes top-level instructions and cacheable leading developer content. |
| D13 | [Apple · Memory report and memory graph](https://developer.apple.com/documentation/xcode/gathering-information-about-memory-use) | Xcode memory views and simulator limitations inform device experiments. |
| D14 | [Apple · Finishing tasks in the background](https://developer.apple.com/videos/play/wwdc2025/227/) | Ordinary apps can be suspended when backgrounded. The session introduces continued foreground work on iOS and iPadOS 26. |
| D15 | [Apple · Long-running tasks on iOS and iPadOS](https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados) | Continued processing starts in the foreground and uses progress reporting, system cancellation and expiration. Admission can queue or fail. |
| D16 | [Apple · NavigationSplitView](https://developer.apple.com/documentation/swiftui/navigationsplitview) | Compact presentation collapses the columns and can use a preferred compact column to follow selection. |
| D17 | [Apple · Scroll geometry changes](https://developer.apple.com/documentation/swiftui/view/onscrollgeometrychange(for:of:action:)) | Transform frequently changing geometry into the information the UI actually needs. |
| D18 | [Apple · Motion design](https://developer.apple.com/design/human-interface-guidelines/motion) | Brief feedback and respect for motion preferences support comprehension. |
| D19 | [Apple · Reduced Motion evaluation](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/reduced-motion-evaluation-criteria) | Test the system motion preference in the actual product. |
| D20 | [Android · Manage WebView objects](https://developer.android.com/develop/ui/views/layout/webapps/managing-webview) | A renderer may exit because of memory reclamation or a crash. |
| D21 | [Android · WebViewClient renderer termination](https://developer.android.com/reference/android/webkit/WebViewClient#onRenderProcessGone(android.webkit.WebView,%20android.webkit.RenderProcessGoneDetail)) | On API 26 and later, each affected WebView requires cleanup. Multiple views can share a renderer. |
| D22 | [Android · Manage app memory](https://developer.android.com/topic/performance/memory/manage-app-memory) | Focus on UI-hidden and background pressure signals. Service and lifecycle behavior can change when they arrive. |
| D23 | [Android · Memory management overview](https://developer.android.com/topic/performance/memory-overview) | Physical memory attribution and proportional set size differ from logical heap size. |
| D24 | [Android · Configuration and continuity](https://developer.android.com/guide/topics/large-screens/configuration-and-continuity) | Rotation, resizing and attached input devices can cause configuration changes. |
| D25 | [Android · TextToSpeech](https://developer.android.com/reference/android/speech/tts/TextToSpeech) | Speaking is queued asynchronously. Acceptance does not signal completed playback. |
| D26 | [Android · Utterance progress callbacks](https://developer.android.com/reference/android/speech/tts/UtteranceProgressListener) | Completion, error and stop signals belong to individual utterances. |
| D27 | [Android · Receiving shared data](https://developer.android.com/training/sharing/receive) | Incoming text, binary and multiple shares use different handling paths. |
| D28 | [Android · Foreground service types](https://developer.android.com/develop/background-work/services/fgs/service-types) | Declared service types and prerequisite permissions constrain background execution. |
| D29 | [Apple · Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities) | Live Activities have multiple presentation surfaces and reduced-width states. |
