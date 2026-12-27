# Apple UI verification

## Offline composer checks

In Xcode, select the Vey scheme and a designated iPhone or simulator with an empty Vey profile. Run individual methods under VeyUITests → Smoke in the Test navigator. These scenarios use the English interface and need no server or credentials. A skipped test gives no verification. The tests leave their data on the device.

- Run `testVoiceEntryPoints` before adding any model. The empty composer should have no voice call button or voice menu item. Settings → Voice and input still offers setup and the automatic reading switch. The test returns to the original draft without starting a call or using audio.
- Run `testLocalChatAndBranch` with no model connected to check that ordinary input evaluates `18 * 24` to `432` locally. It also branches the conversation, opens a new chat and visits Services.
- Run `testOrdinaryToolsAndBudget` after the model-free checks, or use a separate empty profile. The test adds a keyless OpenAI-compatible chat service at `https://test.invalid/v1` with the default tool settings. It never checks the connection, starts a call or sends a prompt. The loopback script does not run this scenario.
- Run `testKeylessOfficialPreset` on a separate empty profile. It saves the official DeepSeek preset without a key. The composer should hide chat tools, thinking depth, voice and research while keeping the local calculator in the menu. This scenario never checks the connection or submits a message.

The ordinary chat check starts a draft without selecting a mode. The available tools should be Calculator, local date and time, web search, page reading and calendar events. Unconfigured image, video and speech tools should be absent. The test disables Calculator, opens Thinking depth and changes the sustained thinking budget from Disabled to 32,768 output tokens. It checks the draft after both panels and after opening voice turns.

After relaunch, the test checks the saved Calculator switch and budget through Settings, verifies the updated list in the composer and opens a research plan to confirm that Auto is selected. The draft check applies to the original session only. Screenshots are attached to the Xcode test report.

On an empty device, `testPaletteAndHome` launches in Simplified Chinese, records the normal home, checks the black default and verifies that an explicit blue choice persists across a relaunch. It then restores black and opens the dark home. Use a separate, disposable profile. This test leaves that profile in dark mode.

## On-device streaming

Run `VeyUITests/Smoke/testOnDeviceLocalStreaming` on its own in the Vey scheme with a fresh, disposable iPhone profile. The test runner starts an OpenAI-compatible fixture on an ephemeral port at `127.0.0.1`. It needs no Mac server, credentials or external services. The listener stops at teardown. The test leaves two local chats, an inactive endpoint and Calculator turned off in that profile.

The test enters a question about seating in ordinary chat. The first POST must offer only `calculate` and `local_time`. The runner splits the calculator arguments for `18 * 24` across two server-sent events. The second POST must return `432` with the same call ID before the runner sends the answer. The test then starts a new chat, disables Calculator through the composer and asks for a boat name. Only `local_time` should remain in the tool definitions and system instructions. The runner checks exactly three POSTs and rejects credentials or an unexpected route. Neither chat should need a mode choice or a delivery confirmation. The Xcode report includes screenshots.

## On-device note scope

Run `VeyUITests/Smoke/testOnDeviceNoteScope` on an empty disposable iPhone or iPad profile. The runner supplies a local chat endpoint. The app creates a synthetic note through the normal editor. Four checked POSTs must show the note in the first chat, omit it after the user excludes it, include it in a new chat and include it in the original chat after undo through the notebook. The endpoint checks the initial context, user input and complete tool names on each request. Calculator and local time remain available while the only eligible memory disappears. The fixture rejects authentication and never contacts a provider. Its four window captures stay in the local test result. Dispose of the profile afterwards.

Ordinary sends wait for the actual draft and an enabled, hittable Send control. Each question gets one tap. Tests that require a delivery sheet for inspection explicitly enable strict review. The memory workflow and canvas tests reject an unexpected prompt.

## Simulator loopback scenarios

Use a designated, existing iOS simulator with no app data. The harness never erases a simulator or a profile. Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID>` to exercise the complete service and chat path without an external API key. The test leaves its own Vey profile on this test simulator.

The default `testZStreaming` case enters a single localhost endpoint through the normal service editor. An ordinary text prompt goes directly to the selected local model without a disclosure sheet. The loopback server checks that no key was supplied, sends a tool call split into short event-stream chunks and accepts the next request only if it contains the expected matching ID and the calculator result `42`. A successful run has one initial request and one subsequent request. Neither the server nor the response fixtures are included in the application.

For the memory workflow on a separate empty test profile, use `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testIncludedNotes`. The test creates a synthetic note using the editor. The local endpoint checks for its actual text in the initial user message before returning a reply. Open the note from that reply, change its title, disable it, reopen it and delete it. No new provider request should be triggered. These scenarios require a designated test profile and leave the simulator itself intact.

Additional tests in the Vey scheme cover local arithmetic, branching, service navigation, appearance and icon selection. The icon tests invoke the actual system API, terminate the app, launch it again and inspect its reported icon. Some OS versions throttle consecutive icon dialogs. Test one icon per fresh device session, checking that a previously unselected icon becomes selected, and restore Script afterwards. A skipped change is inconclusive. Devices that report no support should expose no picker.


Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testResearchChoice` on an empty test profile. The scenario saves two synthetic documents on the same topic, selects only the first one and rejects any observed text from the second. It switches to two analyses, changes the first angle and checks that network tools remain unavailable for local research. The local service verifies both worker requests. It marks one answer as cut off. The synthesis is accepted only if it contains the original entrance, the completed report and a missing-report marker while excluding the incomplete report. The final check opens the source and verifies that the excluded pass is identified. No external service or real document is used.

Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testModelChange` to configure two keyless loopback models and select the optional next-model behavior. The test server issues an explicit terminal refusal with no text. The current turn ends. The test enters a new draft and checks that the review sheet names only the original local model. The local policy takes precedence over the global fallback setting. Cancelling must retain that draft and the observed number of HTTP POSTs must be exactly one.

Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testOfficialProviders` on a separate clean profile. It verifies both bundled entries, local prefilled fields, a synthetic key, explicit model discovery, one chat, persistence across a relaunch and uninstalling one connector while keeping the other. The known fixture string has no authority outside the loopback test. No Sub2API account or external gateway is contacted.

Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testLocalThreadProtection` to create a local chat and a branch, try to select an external destination on both and verify the block. A separate new chat can select that destination. Before selecting the external endpoint, the test enables strict review. It cancels the review before sending to the reserved test domain.


Use `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testResearchReviewOnly` on a clean profile. The test changes the DeepSeek adapter's address to `https://test.invalid/v1` and leaves the key blank. It changes Auto to three independent analyses, verifies the Standard settings available on a custom endpoint and enters a custom angle. The disclosure must show the same settings without an option to remember this plan. The test cancels the disclosure and checks that the draft remains. No model request is authorized.

The opt-in `testWebToolsSettings` uses a fresh profile. It selects Tavily's trial for reading only, saves, restarts and checks the three independent choices. No connection test or send action is performed.

Use `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testContextSettings` on a fresh profile. The scenario manually selects the exact 1,000,000-token preset in the model editor, opts into longer-context offers and changes the developer input budget to 1,000,000. After termination and relaunch it checks the values on the disclosure sheet and cancels. No generation request is authorized. See the [screens and setting paths](../../docs/context-windows.md).

Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testInlineCanvas` on an empty profile. The normal chat stream contains an uppercase HTML fence in one reply and two distinct sources in the next. The UI test opens the source, selects the second page, checks that the original reply and reading action are intact, and verifies that neither scripts nor the web preview started. Only the two chat requests should reach localhost.
