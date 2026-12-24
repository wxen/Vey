# Apple UI verification

Use a designated, existing iOS simulator with no app data. The harness never erases a simulator or a profile. Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID>` to exercise the complete service and chat path without an external API key. The test leaves its own Vey profile on this test simulator.

The test enters a localhost endpoint through the normal service editor. It first cancels the disclosure sheet and checks that the editable prompt remains. Then it approves the same prompt. A loopback server checks that no key was supplied, sends a tool call split into short event-stream chunks and accepts the next request only if it contains the expected matching ID and the actual calculator output. A successful run has one initial request and one subsequent request. Neither the server nor the response fixtures are included in the application.

For the memory workflow on a separate empty test profile, use `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testIncludedNotes`. The test creates a synthetic note using the editor. The local endpoint checks for its actual text in the initial user message before returning a reply. Open the note from that reply, change its title, disable it, reopen it and delete it. No new provider request should be triggered. These scenarios require a designated test profile and leave the simulator itself intact.

Additional tests in the Vey scheme cover local arithmetic, branching, service navigation, appearance and icon selection. The icon tests invoke the actual system API, terminate the app, launch it again and inspect its reported icon. Some OS versions throttle consecutive icon dialogs. Test one icon per fresh device session, checking that a previously unselected icon becomes selected, and restore Script afterwards. A skipped change is inconclusive. Devices that report no support should expose no picker.


Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testResearchChoice` on an empty test profile. The scenario saves two synthetic documents on the same topic, selects only the first one and rejects any observed text from the second. It switches to two analyses, changes the first angle and checks that network tools remain unavailable for local research. The local service verifies both worker requests. It marks one answer as cut off. The synthesis is accepted only if it contains the original entrance, the completed report and a missing-report marker while excluding the incomplete report. The final check opens the source and verifies that the excluded pass is identified. No external service or real document is used.

Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testModelChange` to configure two keyless loopback models and select the optional next-model behavior. The test server issues an explicit terminal refusal with no text. The current turn ends. The test enters a new draft and checks that the review sheet names only the original local model. The local policy takes precedence over the global fallback setting. Cancelling must retain that draft and the observed number of HTTP POSTs must be exactly one.

Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testOfficialProviders` on a separate clean profile. It verifies both bundled entries, local prefilled fields, a synthetic key, explicit model discovery, one chat, persistence across a relaunch and uninstalling one connector while keeping the other. The known fixture string has no authority outside the loopback test. No Sub2API account or external gateway is contacted.

Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testLocalThreadProtection` to create a local chat and a branch, try to select an external destination on both and verify the block. A separate new chat can select that destination. The test cancels its review before any send to the reserved test domain.


Use `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testResearchReviewOnly` on a clean profile to inspect a keyless preset. The test compares the SDK settings for all three analysis modes, confirms that the nondefault setting cannot be remembered and cancels the delivery sheet. It does not authorize a generation request.

The opt-in `testWebToolsSettings` uses a fresh profile. It selects Tavily's trial for reading only, saves, restarts and checks the three independent choices. No connection test or send action is performed.

Use `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testContextSettings` on a fresh profile. The scenario manually selects the exact 1,000,000-token preset in the model editor, opts into longer-context offers and changes the developer input budget to 1,000,000. After termination and relaunch it checks the values on the disclosure sheet and cancels. No generation request is authorized. See the [screens and setting paths](../../docs/context-windows.md).

Use `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testVoiceEntryPoints` on a fresh profile. It enters a draft, opens the voice page from the composer menu, verifies the empty setup and returns to the same draft. Then it reopens voice chat from Voice and input and checks the reading control. The test does not start a call, use audio or submit the draft.

Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID> testInlineCanvas` on an empty profile. The normal chat stream contains an uppercase HTML fence in one reply and two distinct sources in the next. The UI test opens the source, selects the second page, checks that the original reply and reading action are intact, and verifies that neither scripts nor the web preview started. Only the two chat requests should reach localhost.
