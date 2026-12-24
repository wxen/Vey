# Apple UI verification

Use a designated, existing iOS simulator with no app data. The harness never erases a simulator or a profile. Run `tests/apple-ui/run-loopback.sh <booted-simulator-UDID>` to exercise the complete service and chat path without an external API key. The test leaves its own Vey profile on this test simulator.

The test enters a localhost endpoint through the normal service editor. It first cancels the disclosure sheet and checks that the editable prompt remains. Then it approves the same prompt. A loopback server checks that no key was supplied, sends a tool call split into short event-stream chunks and accepts the next request only if it contains the expected matching ID and the actual calculator output. A successful run has one initial request and one subsequent request. Neither the server nor the response fixtures are included in the application.

Additional tests in the Vey scheme cover local arithmetic, branching, service navigation, appearance and icon selection. The icon tests invoke the actual system API, terminate the app, launch it again and inspect its reported icon. Some OS versions throttle consecutive icon dialogs. Test one icon per fresh device session, checking that a previously unselected icon becomes selected, and restore Script afterwards. A skipped change is inconclusive. Devices that report no support should expose no picker.
