import Network
import XCTest

final class Smoke: XCTestCase {
    private var app: XCUIApplication!
    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    }
    private func find(_ key: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: key).firstMatch
    }
    private func press(_ key: String, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let node = find(key)
        XCTAssertTrue(node.waitForExistence(timeout: 8), key, file: file, line: line)
        node.tap()
    }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func launchWithoutChatModel() throws {
        app.launch()
        guard find("connect-model").waitForExistence(timeout: 16) else {
            throw XCTSkip("This scenario needs a fresh profile with no chat model.")
        }
    }
    func testLocalChatAndBranch() throws {
        try launchWithoutChatModel()
        shot("First launch")
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("18 * 24")
        press("send-Send")
        XCTAssertTrue(app.staticTexts["432"].waitForExistence(timeout: 8))
        shot("Local calculator")
        press("Branch")
        XCTAssertTrue(app.staticTexts["432"].waitForExistence(timeout: 6))
        press("new-chat")
        XCTAssertTrue(find("connect-model").waitForExistence(timeout: 5))
        press("connect-model")
        XCTAssertTrue(find("add-service").waitForExistence(timeout: 6))
        shot("Service list")
        press("done-panel")
    }
    func testNotebookSearch() throws {
        app.launch()
        press("chat-actions")
        let open = app.buttons["Search chats"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        press("destination-memory")
        press("new-notebook-entry")
        let name = "QA" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)
        let title = find("notebook-title")
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        title.tap()
        title.typeText(name)
        let note = find("notebook-body")
        XCTAssertTrue(note.waitForExistence(timeout: 4))
        note.tap()
        note.typeText("A local reference about a lighthouse.")
        app.buttons["Save"].firstMatch.tap()
        let query = find("notebook-query")
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.tap()
        query.typeText(name)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        shot("Filtered notebook")
        let deletions = app.buttons.matching(identifier: "Delete")
        let erase = deletions.firstMatch
        guard deletions.count == 1, erase.exists,
            row.label.contains(name)
        else { return XCTFail("Cannot identify the filtered test article") }
        erase.tap()
        let confirm = app.alerts.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["No matching entries"].waitForExistence(timeout: 5))
        press("done-panel")
    }
    func testPortablePreview() throws {
        app.launch()
        openSettingsPage("destination-transfer")
        let appearance = find("transfer-appearance")
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        let review = find("transfer-review")
        XCTAssertTrue(review.exists)
        XCTAssertFalse(review.isEnabled)
        let position = appearance.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        position.tap()
        let enabled = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: review)
        wait(for: [enabled], timeout: 4)
        XCTAssertTrue(review.isEnabled)
        review.tap()
        XCTAssertTrue(find("transfer-save").waitForExistence(timeout: 5))
        shot("Appearance selection before encryption")
        press("transfer-cancel")
        XCTAssertTrue(review.waitForExistence(timeout: 4))
        XCTAssertFalse(review.isEnabled)
        press("done-panel")
    }
    private func connectToFixture(withBackup: Bool = false) throws {
        guard let raw = ProcessInfo.processInfo.environment["VEY_UI_PORT"], let port = UInt16(raw), port > 1024
        else { throw XCTSkip("Start the opt-in localhost fixture before running this case.") }
        try launchWithoutChatModel()
        press("connect-model")
        let url = "http://127.0.0.1:\(port)/v1"
        addChatService(url: url, model: "local-fixture")
        if withBackup {
            addChatService(url: url, model: "local-backup")
            let picker = find("select-next-after-refusal")
            XCTAssertTrue(picker.waitForExistence(timeout: 8))
            picker.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        press("done-panel")
    }
    private func addChatService(url: String, model: String) {
        press("add-service")
        let choice = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "add-chat", "Chat")
        ).firstMatch
        let available = choice.waitForExistence(timeout: 6)
        shot("Service choices")
        XCTAssertTrue(available)
        choice.tap()
        replaceChatEndpoint(url)
        let id = find("model-id")
        XCTAssertTrue(id.waitForExistence(timeout: 5))
        id.tap()
        id.typeText(model)
        XCTAssertEqual(id.value as? String, model)
        shot("Endpoint")
        press("save-service")
        XCTAssertTrue(find("add-service").waitForExistence(timeout: 8))
    }
    private func replaceChatEndpoint(_ url: String) {
        let endpoint = find("endpoint")
        XCTAssertTrue(endpoint.waitForExistence(timeout: 6))
        endpoint.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.50)).tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 2) { endpoint.tap() }
        let existing = endpoint.value as? String ?? ""
        endpoint.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count))
        endpoint.typeText(url)
        XCTAssertEqual(endpoint.value as? String, url)
    }
    /// Use strict review explicitly in scenarios that inspect the recipient
    /// sheet. The ordinary text path must never depend on this setting.
    private func requireSendReview() {
        press("chat-actions")
        press("chat-settings")
        let strict = app.switches["confirm-each-model"].firstMatch
        for _ in 0..<4 where !strict.isHittable { app.swipeUp() }
        XCTAssertTrue(strict.isHittable)
        if strict.value as? String == "0" {
            strict.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        XCTAssertEqual(strict.value as? String, "1")
        press("done-panel")
    }

    func testModelChange() throws {
        try connectToFixture(withBackup: true)
        requireSendReview()
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Test a stopped turn")
        press("send-Send")
        press("approve-transfer")
        XCTAssertTrue(app.staticTexts["The provider declined the request."].waitForExistence(timeout: 12))
        field.tap()
        field.typeText("Check the selection")
        press("send-Send")
        let caption = "Only the selected local service receives this turn. Network helpers and backups are off."
        XCTAssertTrue(app.staticTexts[caption].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["local-fixture"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["local-backup"].firstMatch.exists)
        shot("A stopped local request stays on this device")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertTrue((field.value as? String ?? "").contains("Check the selection"))
    }
    func testLocalThreadProtection() throws {
        guard let raw = ProcessInfo.processInfo.environment["VEY_UI_PORT"], let port = UInt16(raw), port > 1024
        else { throw XCTSkip("Start the opt-in localhost fixture before running this case.") }
        app.launch()
        XCTAssertTrue(find("connect-model").waitForExistence(timeout: 12))
        press("connect-model")
        addChatService(url: "http://127.0.0.1:\(port)/v1", model: "local-fixture")
        addChatService(url: "https://test.invalid/v1", model: "external-fixture")
        press("done-panel")
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Calculate 6 * 7")
        press("send-Send")
        XCTAssertFalse(find("approve-transfer").exists)
        XCTAssertTrue(app.staticTexts["Local result 42"].waitForExistence(timeout: 10))
        func chooseExternal() {
            press("choose-model")
            let selection = app.buttons["external-fixture"].firstMatch
            XCTAssertTrue(selection.waitForExistence(timeout: 6))
            selection.tap()
        }
        func verifyBlocked() {
            chooseExternal()
            let reason = "Start a new chat to use an online model. This chat stays on this device."
            XCTAssertTrue(app.alerts.staticTexts[reason].firstMatch.waitForExistence(timeout: 6))
            shot("Protected local conversation")
            app.alerts.buttons["OK"].firstMatch.tap()
        }
        verifyBlocked()
        press("Branch")
        XCTAssertTrue(app.staticTexts["Local result 42"].waitForExistence(timeout: 8))
        verifyBlocked()
        press("new-chat")
        XCTAssertTrue(find("composer").waitForExistence(timeout: 8))
        requireSendReview()
        chooseExternal()
        XCTAssertFalse(app.alerts.firstMatch.exists)
        field.tap()
        field.typeText("Review this new draft")
        press("send-Send")
        XCTAssertTrue(app.staticTexts["test.invalid"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["Local result 42"].exists)
        app.buttons["Cancel"].firstMatch.tap()
    }

    func testOfficialProviders() throws {
        guard let raw = ProcessInfo.processInfo.environment["VEY_UI_PORT"], let port = UInt16(raw), port > 1024
        else { throw XCTSkip("Start the local test server before this case.") }
        func openCatalog() {
            press("compose-options")
            let plugins = app.buttons["Tools and plugins"].firstMatch
            XCTAssertTrue(plugins.waitForExistence(timeout: 6))
            plugins.tap()
        }
        func install(_ identifier: String) {
            let node = find("install-official:" + identifier)
            for _ in 0..<3 where !node.isHittable { app.swipeUp() }
            press("install-official:" + identifier)
            let confirm = app.alerts.buttons["Install"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 6))
            confirm.tap()
            XCTAssertTrue(find("endpoint").waitForExistence(timeout: 7))
        }
        app.launch()
        guard find("connect-model").waitForExistence(timeout: 12) else {
            throw XCTSkip("The scenario requires an empty profile.")
        }
        openCatalog()
        XCTAssertTrue(find("install-official:local-text").waitForExistence(timeout: 6))
        XCTAssertTrue(find("install-official:sub2api").exists)
        shot("Two bundled connectors")
        install("local-text")
        let root = find("endpoint")
        XCTAssertEqual(root.value as? String, "http://127.0.0.1:19648/v1")
        XCTAssertEqual(find("model-id").value as? String, "vey-local")
        XCTAssertFalse(app.secureTextFields["Backup key for rate limits"].exists)
        XCTAssertFalse(app.secureTextFields["Or paste an HTTPS proxy URL"].exists)
        root.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.5)).tap()
        root.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "http://127.0.0.1:19648/v1".count))
        let url = "http://127.0.0.1:\(port)/v1"
        root.typeText(url)
        XCTAssertEqual(root.value as? String, url)
        let key = find("service-key")
        for _ in 0..<2 where !key.isHittable { app.swipeUp() }
        key.tap()
        key.typeText("vey-device-fixture")
        let test = find("test-service")
        for _ in 0..<2 where !test.isHittable { app.swipeUp() }
        test.tap()
        let status = find("connection-result")
        XCTAssertTrue(status.waitForExistence(timeout: 7))
        XCTAssertTrue(status.label.contains("Connected"))
        shot("Local catalog connection")
        press("save-service")
        if !find("save-service").waitForNonExistence(timeout: 4) {
            shot("Issue saving local credential")
            XCTFail("The service editor is still visible.")
            return
        }
        XCTAssertTrue(find("configure-official:local-text").waitForExistence(timeout: 6))
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let prompt = system.buttons.matching(NSPredicate(format: "label IN %@", ["Not Now", "以后", "今はしない"])).firstMatch
        if prompt.waitForExistence(timeout: 3) {
            shot("Unexpected system offer")
            prompt.tap()
            XCTFail("A password save offer was shown for the fixture token.")
            return
        }
        install("sub2api")
        XCTAssertFalse((find("endpoint").value as? String ?? "").contains("127.0.0.1"))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(find("configure-official:sub2api").waitForExistence(timeout: 6))
        XCTAssertTrue(find("configure-official:local-text").exists)
        shot("Separate installed connectors")
        press("done-panel")
        requireSendReview()
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Run the private fixture")
        press("send-Send")
        XCTAssertTrue(app.staticTexts["Vey Local Text"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "127.0.0.1:")).count, 1)
        shot("Local recipient only")
        press("approve-transfer")
        XCTAssertTrue(app.staticTexts["Local chat confirmed"].firstMatch.waitForExistence(timeout: 12))
        app.terminate()
        app.launch()
        XCTAssertTrue(find("composer").waitForExistence(timeout: 10))
        openCatalog()
        XCTAssertTrue(find("configure-official:sub2api").waitForExistence(timeout: 6))
        XCTAssertTrue(find("configure-official:local-text").exists)
        press("remove-official:sub2api")
        let remove = app.alerts.buttons["Uninstall"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 6))
        remove.tap()
        XCTAssertTrue(find("install-official:sub2api").waitForExistence(timeout: 6))
        XCTAssertTrue(find("configure-official:local-text").exists)
        press("done-panel")
    }

    func testIncludedNotes() throws {
        try connectToFixture()
        press("chat-actions")
        let open = app.buttons["Search chats"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 6))
        open.tap()
        press("destination-memory")
        let toggle = find("enable-notebook")
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        press("new-notebook-entry")
        let entry = find("notebook-body")
        XCTAssertTrue(entry.waitForExistence(timeout: 6))
        entry.tap()
        entry.typeText("Solandra has berth 312.")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(find("notebook-query").waitForExistence(timeout: 6))
        press("done-panel")
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Which berth for vessel Solandra?")
        press("send-Send")
        XCTAssertFalse(find("approve-transfer").exists)
        XCTAssertTrue(app.staticTexts["Checked the supplied note"].waitForExistence(timeout: 10))
        press("review-initial-notes")
        XCTAssertTrue(app.staticTexts["Solandra has berth 312."].waitForExistence(timeout: 6))
        shot("Current note")
        press("edit-included-note")
        let title = find("included-note-title")
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        title.tap()
        title.typeText("Corrected")
        press("save-included-note")
        XCTAssertTrue(app.staticTexts["Corrected"].waitForExistence(timeout: 6))
        press("disable-included-note")
        XCTAssertTrue(app.staticTexts["Disabled"].waitForExistence(timeout: 6))
        shot("Reviewed and disabled")
        press("close-included-notes")
        press("review-initial-notes")
        XCTAssertTrue(app.staticTexts["Disabled"].waitForExistence(timeout: 6))
        press("delete-included-note")
        let confirm = app.alerts.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        confirm.tap()
        XCTAssertTrue(find("included-note-unavailable").waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["Solandra has berth 312."].exists)
        shot("Reference after deletion")
        press("close-included-notes")
    }
    /// A service can be created without a credential, and no connection test
    /// or send operation is authorized by these controls.
    func testInlineCanvas() throws {
        try connectToFixture()
        func send(_ question: String) {
            let field = find("composer")
            XCTAssertTrue(field.waitForExistence(timeout: 6))
            field.tap()
            field.typeText(question)
            press("send-Send")
            XCTAssertFalse(find("approve-transfer").exists)
        }
        func confirmSource(_ expected: String, excluding: String) {
            let source = find("canvas-source")
            XCTAssertTrue(source.waitForExistence(timeout: 7))
            let value = source.value as? String ?? ""
            XCTAssertTrue(value.contains(expected))
            XCTAssertFalse(value.contains(excluding))
            XCTAssertEqual(app.webViews.count, 0)
            let toggle = app.switches["canvas-script-toggle"].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            XCTAssertEqual(toggle.value as? String, "0")
            shot("Selected Canvas source")
            press("done-panel")
        }
        send("Show a sample page")
        XCTAssertTrue(find("open-in-canvas").waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["Read aloud"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(find("canvas-source").exists)
        shot("Ordinary reply with Canvas")
        press("open-in-canvas")
        confirmSource("Morning garden", excluding: "Open this example")
        send("Show two more examples")
        XCTAssertTrue(find("choose-canvas-source").waitForExistence(timeout: 12))
        press("choose-canvas-source")
        XCTAssertTrue(find("canvas-item-2").waitForExistence(timeout: 6))
        shot("Multiple HTML sources")
        press("canvas-item-2")
        confirmSource("Northern trail", excluding: "Western trail")
        XCTAssertTrue(find("choose-canvas-source").waitForExistence(timeout: 6))
    }

    private func openSettingsPage(_ key: String) {
        press("chat-actions")
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 6))
        settings.tap()
        XCTAssertTrue(find("destination-theme").waitForExistence(timeout: 6))
        let link = find(key)
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        press(key)
    }

    private func checkPicker(_ key: String, shows text: String) {
        let item = find(key)
        XCTAssertTrue(item.waitForExistence(timeout: 6), key)
        let matches = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)
        wait(for: [expectation(for: matches, evaluatedWith: item)], timeout: 5)
    }

    /// A missing voice service must leave setup reachable without inviting a call.
    func testVoiceEntryPoints() throws {
        try launchWithoutChatModel()
        XCTAssertFalse(find("send-Voice chat").exists)
        press("compose-options")
        let plugins = app.buttons["Tools and plugins"].firstMatch
        XCTAssertTrue(plugins.waitForExistence(timeout: 6))
        XCTAssertFalse(find("compose-live").exists)
        shot("No voice call on an empty profile")
        // Open the bundled catalog to close the menu without choosing a mode.
        plugins.tap()
        press("done-panel")
        let input = find("composer")
        XCTAssertTrue(input.waitForExistence(timeout: 6))
        input.tap()
        let text = "Keep this draft"
        input.typeText(text)
        XCTAssertTrue(find("send-Send").waitForExistence(timeout: 6))
        openSettingsPage("destination-shortcuts")
        XCTAssertTrue(find("auto-read-replies").waitForExistence(timeout: 6))
        XCTAssertTrue(find("destination-live").waitForExistence(timeout: 6))
        shot("Voice and automatic reading")
        press("destination-live")
        XCTAssertTrue(find("voice-mode").waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Connect a live model to talk."].firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(find("turns-start").exists)
        shot("Voice setup without a model")
        press("done-panel")
        XCTAssertTrue(input.waitForExistence(timeout: 6))
        XCTAssertEqual(input.value as? String, text)
    }

    /// This route never checks the connection, starts a call or submits the draft.
    func testOrdinaryToolsAndBudget() throws {
        try launchWithoutChatModel()
        press("connect-model")
        addChatService(url: "https://test.invalid/v1", model: "ordinary-fixture")
        press("done-panel")

        let field = find("composer")
        let draft = "Keep this ordinary draft"
        func checkDraft() {
            XCTAssertTrue(field.waitForExistence(timeout: 6))
            XCTAssertEqual(field.value as? String, draft)
            XCTAssertTrue(find("send-Send").exists)
            XCTAssertFalse(find("edit-research-plan").exists)
        }
        func openTools(calculator: Bool) {
            press("compose-tools")
            XCTAssertTrue(find("manage-chat-tools").waitForExistence(timeout: 6))
            var names = ["local_time", "web_search", "page_read", "calendar_list"]
            if calculator { names.append("calculate") }
            let items = app.descendants(matching: .any).matching(
                NSPredicate(format: "identifier BEGINSWITH %@", "available-tool-")
            )
            // The same identifier can appear on both parts of a SwiftUI Label.
            let actual = Set(items.allElementsBoundByIndex.map(\.identifier))
            XCTAssertEqual(actual, Set(names.map { "available-tool-" + $0 }))
        }
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertTrue([field.placeholderValue, field.label, field.value as? String].contains("Message Vey"))
        XCTAssertFalse(find("connect-model").exists)
        XCTAssertTrue(find("send-Voice chat").exists)
        field.tap()
        field.typeText(draft)
        checkDraft()
        openTools(calculator: true)
        shot("Available tools in ordinary chat")
        press("manage-chat-tools")
        let tools = app.switches["chat-tools-enabled"].firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout: 6))
        XCTAssertEqual(tools.value as? String, "1")
        let calculator = app.switches["chat-tool-calculate"].firstMatch
        XCTAssertTrue(calculator.waitForExistence(timeout: 6))
        XCTAssertTrue(calculator.isEnabled)
        XCTAssertEqual(calculator.value as? String, "1")
        calculator.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let disabled = expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: calculator)
        wait(for: [disabled], timeout: 5)
        shot("Calculator turned off")
        press("done-panel")
        checkDraft()

        press("compose-depth")
        press("configure-sustained")
        checkPicker("sustained-tokens", shows: "Disabled")
        XCTAssertFalse(find("sustained-minutes").exists)
        press("sustained-tokens")
        let limit = app.buttons["32,768"].firstMatch
        XCTAssertTrue(limit.waitForExistence(timeout: 6))
        limit.tap()
        checkPicker("sustained-tokens", shows: "32,768")
        XCTAssertTrue(find("sustained-minutes").waitForExistence(timeout: 6))
        shot("Sustained thinking with 32,768 output tokens")
        press("done-panel")
        checkDraft()

        press("compose-options")
        press("compose-live")
        XCTAssertTrue(find("turns-start").waitForExistence(timeout: 6))
        shot("Voice turns available with a chat model")
        press("done-panel")
        checkDraft()
        shot("Unsent ordinary draft")

        // Drafts are in memory. Only the service and preferences should persist.
        app.terminate()
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 16))
        checkPicker("compose-depth", shows: "32,768")
        openSettingsPage("destination-toolSettings")
        XCTAssertTrue(calculator.waitForExistence(timeout: 6))
        XCTAssertEqual(calculator.value as? String, "0")
        press("done-panel")
        openSettingsPage("destination-sustained")
        checkPicker("sustained-tokens", shows: "32,768")
        shot("Saved budget in Settings")
        press("done-panel")
        openTools(calculator: false)
        shot("Available tools after relaunch")
        press("done-panel")

        press("compose-options")
        press("compose-research")
        let plan = find("edit-research-plan")
        XCTAssertTrue(plan.waitForExistence(timeout: 6))
        XCTAssertTrue(plan.label.contains("Plan · Auto"))
        plan.tap()
        XCTAssertTrue(find("research-count").waitForExistence(timeout: 6))
        let automatic = app.buttons["Auto"].firstMatch
        XCTAssertTrue(automatic.waitForExistence(timeout: 6))
        XCTAssertTrue(automatic.isSelected)
        XCTAssertFalse(find("research-worker-settings").exists)
        shot("Research defaults to Auto")
        press("save-research-plan")
    }

    func testContextSettings() throws {
        func show(_ key: String) {
            let control = find(key)
            for _ in 0..<4 where !control.isHittable { app.swipeUp() }
            XCTAssertTrue(control.waitForExistence(timeout: 6),key)
        }
        func chooseMillion(_ key: String) {
            show(key)
            press(key)
            let option = app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@", "1M")).firstMatch
            for _ in 0..<3 where option.exists && !option.isHittable {
                app.swipeUp()
            }
            if !option.waitForExistence(timeout: 3) { shot("Available limits") }
            XCTAssertTrue(option.exists)
            XCTAssertTrue(option.isHittable)
            shot("Token count menu " + key)
            option.tap()
            checkPicker(key, shows: "1M · 1,000,000")
        }
        func budget() {
            openSettingsPage("destination-advanced")
            show("context-input-budget")
        }
        app.launch()
        guard find("connect-model").waitForExistence(timeout: 12) else {
            throw XCTSkip("An empty test profile is required.")
        }
        press("connect-model")
        let provider = app.buttons["DeepSeek"].firstMatch
        XCTAssertTrue(provider.waitForExistence(timeout: 6))
        provider.tap()
        replaceChatEndpoint("https://test.invalid/v1")
        XCTAssertTrue(find("model-context-window").waitForExistence(timeout: 6))
        chooseMillion("model-context-window")
        shot("One million total tokens on the model")
        app.buttons["save-service"].firstMatch.tap()
        XCTAssertTrue(find("model-id").waitForNonExistence(timeout:5))
        let control = app.switches["long-context-routing"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 6))
        XCTAssertEqual(control.value as? String,"0")
        control.coordinate(withNormalizedOffset: CGVector(dx:0.94,dy:0.5)).tap()
        let enabled = expectation(for: NSPredicate(format:"value == '1'"), evaluatedWith: control)
        wait(for:[enabled],timeout:5)
        XCTAssertEqual(control.value as? String,"1")
        shot("Opt-in longer context")
        press("done-panel")
        budget()
        chooseMillion("context-input-budget")
        shot("One million input tokens")
        press("done-panel")
        XCTAssertTrue(find("composer").waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        budget()
        checkPicker("context-input-budget", shows: "1,000,000")
        press("done-panel")
        requireSendReview()
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Check this draft.")
        press("send-Send")
        let review = find("context-review")
        XCTAssertTrue(review.waitForExistence(timeout: 6))
        XCTAssertGreaterThanOrEqual(review.label.components(separatedBy:"1,000,000").count,3)
        XCTAssertTrue(review.label.contains("asked"))
        shot("Context settings after restart")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue((field.value as? String ?? "").contains("Check this draft"))
    }

    /// No network operation. Configure one trial for reading only and verify persistence.
    func testWebToolsSettings() throws {
        app.launch()
        guard find("connect-model").waitForExistence(timeout: 12) else {
            throw XCTSkip("An empty test profile is required.")
        }
        let choice = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "add-search", "Web search")
        ).firstMatch
        func expandChoices() {
            let control = app.buttons["Web tools"].firstMatch
            for _ in 0..<2 where !control.isHittable { app.swipeUp() }
            XCTAssertTrue(control.waitForExistence(timeout: 6))
            control.tap()
            shot("Web services by operation")
        }
        func inspectChoices() {
            let reader = find("choose-web-read")
            XCTAssertTrue(reader.waitForExistence(timeout: 6))
            let display = reader.label + " " + ((reader.value as? String) ?? "")
            XCTAssertTrue(display.contains("Tavily"))
            for key in ["choose-web-search", "choose-web-research"] {
                let current = find(key)
                XCTAssertTrue(current.waitForExistence(timeout: 5))
                let displayed = current.label + " " + ((current.value as? String) ?? "")
                XCTAssertFalse(displayed.contains("Tavily"))
            }
        }
        press("connect-model")
        press("add-service")
        XCTAssertTrue(choice.waitForExistence(timeout: 6))
        choice.tap()
        press("service-api-format")
        let tavily = app.buttons["Tavily"].firstMatch
        XCTAssertTrue(tavily.waitForExistence(timeout: 7))
        tavily.tap()
        let button = find("web-trial")
        XCTAssertTrue(button.waitForExistence(timeout: 6))
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.50)).tap()
        XCTAssertTrue(find("service-key").waitForNonExistence(timeout: 4))
        XCTAssertTrue((find("endpoint").value as? String ?? "").contains("api.tavily.com"))
        shot("Tavily trial with no key")
        press("save-service")
        XCTAssertTrue(find("add-service").waitForExistence(timeout: 7))
        expandChoices()
        let reader = find("choose-web-read")
        for _ in 0..<2 where !reader.isHittable { app.swipeUp() }
        press("choose-web-read")
        let endpoint = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Tavily")).firstMatch
        XCTAssertTrue(endpoint.waitForExistence(timeout: 6))
        endpoint.tap()
        inspectChoices()
        shot("One reader, separate chat and research sources")
        press("done-panel")
        XCTAssertTrue(find("connect-model").waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        press("connect-model")
        expandChoices()
        inspectChoices()
        shot("Source settings after restart")
    }

    private func saveDeepSeekPreset(customRoot: String? = nil) throws {
        try launchWithoutChatModel()
        press("connect-model")
        let deepseek = app.buttons["DeepSeek"].firstMatch
        XCTAssertTrue(deepseek.waitForExistence(timeout: 7))
        deepseek.tap()
        XCTAssertTrue(find("endpoint").waitForExistence(timeout: 6))
        XCTAssertEqual(find("endpoint").value as? String, "https://api.deepseek.com")
        if let customRoot { replaceChatEndpoint(customRoot) }
        XCTAssertEqual(find("model-id").value as? String, "deepseek-flash")
        press("save-service")
        XCTAssertTrue(find("add-service").waitForExistence(timeout: 6))
        press("done-panel")
        XCTAssertTrue(find("composer").waitForExistence(timeout: 6))
        XCTAssertFalse(find("connect-model").exists)
    }

    /// Leave the official preset keyless. No connection check, call or submission.
    func testKeylessOfficialPreset() throws {
        try saveDeepSeekPreset()
        XCTAssertFalse(find("compose-tools").exists)
        XCTAssertFalse(find("compose-depth").exists)
        XCTAssertFalse(find("send-Voice chat").exists)
        XCTAssertFalse(app.buttons["Research"].firstMatch.exists)
        XCTAssertFalse(app.buttons["Talk"].firstMatch.exists)
        XCTAssertTrue(find("finish-model-setup").exists)
        shot("Official preset missing a key")
        let composer = find("composer")
        composer.tap()
        composer.typeText("Keep this draft local")
        press("send-Send")
        XCTAssertTrue(find("add-service").waitForExistence(timeout: 6))
        press("done-panel")
        XCTAssertTrue(composer.waitForExistence(timeout: 6))
        XCTAssertEqual(composer.value as? String, "Keep this draft local")
        press("compose-options")
        XCTAssertTrue(find("compose-calculate").waitForExistence(timeout: 6))
        for key in [
            "compose-live", "compose-research", "compose-canvas",
            "compose-image", "compose-video", "compose-speech",
        ] {
            XCTAssertFalse(find(key).exists, key)
        }
        shot("Only available shortcuts on a keyless preset")
    }

    /// A custom destination permits Standard analysis only. Cancel at review.
    func testResearchReviewOnly() throws {
        try saveDeepSeekPreset(customRoot: "https://test.invalid/v1")
        press("compose-options")
        press("compose-research")
        press("edit-research-plan")
        XCTAssertTrue(find("research-count").waitForExistence(timeout: 6))
        let three = app.buttons["3"].firstMatch
        XCTAssertTrue(three.waitForExistence(timeout: 6))
        three.tap()
        let summary = find("research-worker-settings")
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        XCTAssertTrue(summary.label.contains("Independent analyses · 3"))
        XCTAssertTrue(summary.label.contains("2048") && summary.label.contains("reasoning_effort = high"))
        XCTAssertFalse(find("research-worker-mode").exists)
        let settings = summary.label
        let angle = find("research-angle-0")
        XCTAssertTrue(angle.waitForExistence(timeout: 6))
        angle.tap()
        angle.typeText("Compare setup time")
        shot("Three standard analyses with a custom angle")
        press("save-research-plan")
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Compare two ways to organize a reading list.")
        press("send-Send")
        let receipt = find("research-worker-receipt")
        XCTAssertTrue(receipt.waitForExistence(timeout: 6))
        XCTAssertEqual(receipt.label, settings)
        XCTAssertFalse(app.switches["Remember this choice for these routes"].exists)
        shot("One-turn analysis confirmation")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue((field.value as? String ?? "").contains("reading list"))
    }

    func testResearchChoice() throws {
        try connectToFixture()
        press("chat-actions")
        let open = app.buttons["Search chats"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 6))
        open.tap()
        press("destination-documents")
        let toggle = find("enable-knowledge")
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        press("new-notebook-entry")
        let title = find("notebook-title")
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        title.tap()
        title.typeText("Ember Theatre")
        let entry = find("notebook-body")
        entry.tap()
        entry.typeText("Ember Theatre uses the north service door.")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(find("notebook-query").waitForExistence(timeout: 6))
        press("new-notebook-entry")
        title.tap()
        title.typeText("Additional access log")
        entry.tap()
        entry.typeText("Ember Theatre has an unrelated east side annex.")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(find("notebook-query").waitForExistence(timeout: 6))
        press("done-panel")
        press("compose-options")
        press("compose-research")
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Which door for Ember Theatre?")
        press("edit-research-plan")
        let two = app.buttons["2"].firstMatch
        XCTAssertTrue(two.waitForExistence(timeout: 6))
        two.tap()
        XCTAssertFalse(find("research-permit-web").exists)
        let label = "This research uses only the local model and permitted local sources."
        XCTAssertTrue(app.staticTexts[label].firstMatch.waitForExistence(timeout: 6))
        let choose = find("research-choose-documents")
        for _ in 0..<3 where !choose.isHittable { app.swipeUp() }
        press("research-choose-documents")
        let options = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "research-document-"))
        XCTAssertTrue(options.element(boundBy: 1).waitForExistence(timeout: 8))
        XCTAssertEqual(options.count, 2)
        let accept = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "research-apply-documents", "Apply")
        ).firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 5))
        shot("Empty document selection")
        let inactive = expectation(for: NSPredicate(format: "enabled == false"), evaluatedWith: accept)
        wait(for: [inactive], timeout: 4)
        XCTAssertFalse(accept.isEnabled)
        let row = options.matching(NSPredicate(format: "label CONTAINS %@", "north service door")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let active = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: accept)
        wait(for: [active], timeout: 4)
        XCTAssertTrue(accept.isEnabled)
        shot("Local document selection")
        accept.tap()
        XCTAssertTrue(choose.waitForExistence(timeout: 6))
        XCTAssertTrue(choose.label.contains("1"))
        let automatic = find("research-auto-documents")
        for _ in 0..<2 where !automatic.isHittable { app.swipeUp() }
        XCTAssertTrue(automatic.waitForExistence(timeout: 6))
        shot("Selected library scope")
        let angle = find("research-angle-0")
        for _ in 0..<2 where !angle.isHittable { app.swipeDown() }
        angle.tap()
        angle.typeText("Check the doors")
        shot("Two analyses")
        press("save-research-plan")
        press("send-Send")
        XCTAssertTrue(app.staticTexts["1. Check the doors"].waitForExistence(timeout: 6))
        let approved = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "approved-document-"))
        // SwiftUI may assign one label's identifier to both its image and its text.
        let selectedIDs = Set(approved.allElementsBoundByIndex.map(\.identifier))
        XCTAssertEqual(selectedIDs.count, 1)
        XCTAssertTrue(app.staticTexts["Ember Theatre"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Additional access log"].firstMatch.exists)
        shot("Review chosen documents")
        press("approve-transfer")
        if !find("review-research").waitForExistence(timeout: 14) { shot("Unexpected research result") }
        press("review-research")
        XCTAssertTrue(app.staticTexts["Excluded from synthesis"].waitForExistence(timeout: 5))
        press("research-material-S1")
        let original = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "north service door"))
        XCTAssertTrue(original.firstMatch.waitForExistence(timeout: 6))
        shot("Research sources")
        press("close-research-review")
    }
    func testZStreaming() throws {
        try connectToFixture()
        sendLocalQuestion("Calculate 6 * 7", expecting: "Local result 42")
        shot("Completed tool loop")
    }
    func testLocalizedHome() throws {
        for (code, region, label) in [("en", "en_US", "What’s on your mind?"),
                                     ("zh-Hans", "zh_CN", "想聊点什么？"),
                                     ("ja", "ja_JP", "何を話しましょうか？")] {
            app.launchArguments = ["-AppleLanguages", "(" + code + ")", "-AppleLocale", region]
            try launchWithoutChatModel()
            XCTAssertTrue(app.staticTexts[label].firstMatch.waitForExistence(timeout: 8))
            XCTAssertTrue(find("composer").exists)
            XCTAssertFalse(find("compose-tools").exists)
            shot("Home " + code)
            app.terminate()
        }
    }

    func testUnsentDraftIsolation() throws {
        try launchWithoutChatModel()
        let field = find("composer")
        // An older software keyboard may still be sending its final characters
        // when the previous XCUITest event returns. Verify each short segment
        // without correcting or retyping an unexpected value.
        func enter(_ parts: [String]) {
            field.tap()
            var expected = ""
            for part in parts {
                field.typeText(part)
                expected += part
                let typed = expectation(for: NSPredicate(format: "value == %@", expected), evaluatedWith: field)
                wait(for: [typed], timeout: 5)
            }
        }
        let text = "Call the stage manager"
        enter(["Call ", "the ", "stage ", "manager"])
        press("new-chat")
        let notReplayed = expectation(for: NSPredicate(format: "value != %@", text), evaluatedWith: field)
        wait(for: [notReplayed], timeout: 7)
        XCTAssertFalse(find("confirm-chat-departure").exists)
        let draft = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'restore-draft-'")).firstMatch
        if !draft.isHittable {
            if !find("show-chat-list").isHittable { press("choose-model") }
            press("show-chat-list")
        }
        XCTAssertTrue(draft.waitForExistence(timeout: 6))
        shot("Unsent draft entry")
        draft.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        wait(for: [expectation(for: NSPredicate(format: "value == %@", text), evaluatedWith: field)], timeout: 6)
        press("chat-actions")
        press("start-private-chat")
        XCTAssertTrue(app.staticTexts["Private chat"].firstMatch.waitForExistence(timeout: 6))
        let privateText = "Private rehearsal"
        enter(["Private ", "rehearsal"])
        press("new-chat")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        shot("Private departure warning")
        alert.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertEqual(field.value as? String, privateText)
        press("new-chat")
        press("confirm-chat-departure")
        XCTAssertTrue(find("connect-model").waitForExistence(timeout: 6))
        XCTAssertNotEqual(field.value as? String, privateText)
        app.terminate()
        try launchWithoutChatModel()
        XCTAssertNotEqual(field.value as? String, text)
        XCTAssertFalse(draft.exists)
    }

    func testPaletteAndHome() throws {
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        try launchWithoutChatModel()
        XCTAssertTrue(app.staticTexts["想聊点什么？"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(find("compose-tools").exists)
        shot("Chinese home")
        func inspect() {
            press("chat-actions")
            press("chat-settings")
            press("destination-theme")
        }
        func choose(_ id: String) {
            let target = find(id)
            for _ in 0..<3 where !target.isHittable { app.swipeUp() }
            XCTAssertTrue(target.waitForExistence(timeout: 5))
            target.tap()
        }
        inspect()
        let black = find("accent-000000")
        XCTAssertTrue(black.waitForExistence(timeout: 6))
        XCTAssertEqual(black.value as? String, "已选择")
        shot("Black by default")
        choose("accent-2466D7")
        press("done-panel")
        XCTAssertTrue(find("composer").waitForExistence(timeout: 6))
        app.terminate()
        app.launch()
        XCTAssertTrue(find("composer").waitForExistence(timeout: 12))
        inspect()
        let blue = find("accent-2466D7")
        XCTAssertTrue(blue.waitForExistence(timeout: 6))
        XCTAssertEqual(blue.value as? String, "已选择")
        choose("accent-000000")
        let dark = app.buttons["深色"].firstMatch
        for _ in 0..<2 where !dark.isHittable { app.swipeDown() }
        XCTAssertTrue(dark.waitForExistence(timeout: 6))
        dark.tap()
        press("done-panel")
        XCTAssertTrue(find("composer").waitForExistence(timeout: 6))
        shot("Chinese dark home")
    }

    func testAppearance() throws {
        app.launchArguments.append("--preview-appearance")
        app.launch()
        guard find("icon-Script").waitForExistence(timeout: 10) else {
            throw XCTSkip("Alternate application icons are unavailable")
        }
        for name in ["Fold", "Bloom", "Script"] { XCTAssertTrue(find("icon-" + name).exists) }
        let selected = ["Fold", "Bloom", "Script"].filter { find("icon-" + $0).value as? String == "Selected" }
        XCTAssertEqual(selected.count, 1)
        shot("Appearance")
        press("done-panel")
    }
    // Simulator versions can throttle successive system icon confirmation dialogs.
    // Run each test in a separate device session to verify persistent OS state.
    func testFoldIcon() throws { try changeIcon("Fold") }
    func testBloomIcon() throws { try changeIcon("Bloom") }
    func testPrimaryIcon() throws { try changeIcon("Script") }
    private func changeIcon(_ choice: String) throws {
        app.launchArguments.append("--preview-appearance")
        app.launch()
        let target = find("icon-" + choice)
        guard target.waitForExistence(timeout: 10) else { throw XCTSkip("No alternate icon API on this host") }
        if target.value as? String != "Selected" {
            press("icon-" + choice)
            let alert = app.alerts.firstMatch
            if alert.waitForExistence(timeout: 3) {
                let text = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
                shot("Request-" + choice)
                XCTAssertTrue(text.contains("Vey") || text.contains("icon"))
                alert.buttons.firstMatch.tap()
                if text.contains("system is busy") {
                    throw XCTSkip("OS is temporarily rejecting further icon requests. Repeat in a fresh session.")
                }
            }
            shot("Selected-" + choice)
        }
        app.terminate()
        app.launch()
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        shot("Relaunch-" + choice)
        XCTAssertEqual(target.value as? String, "Selected", choice + " should persist after relaunch")
        press("done-panel")
    }
}

extension Smoke {
    private func sendLocalQuestion(_ text: String, expecting answer: String, fixture: LocalChatFixture? = nil) {
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText(text)
        let typed = expectation(for: NSPredicate(format: "value == %@", text), evaluatedWith: field)
        wait(for: [typed], timeout: 5)
        let send = find("send-Send")
        XCTAssertTrue(send.waitForExistence(timeout: 6))
        XCTAssertTrue(send.isEnabled && send.isHittable)
        send.tap()
        XCTAssertFalse(find("approve-transfer").exists, "One local model should answer ordinary text directly.")
        let replied = app.staticTexts[answer].firstMatch.waitForExistence(timeout: 12)
        if !replied { shot("Unexpected local chat result") }
        XCTAssertTrue(replied, fixture?.diagnostic ?? "The localhost fixture did not complete the tool call.")
        XCTAssertTrue(find("send-Stop").waitForNonExistence(timeout: 5))
    }

    /// A new disposable profile. Only four loopback requests are accepted,
    /// each with a checked context and a small synthetic reply.
    func testOnDeviceNoteScope() throws {
        executionTimeAllowance = 235
        try launchWithoutChatModel()
        let fixture = try LocalChatFixture(noteScope: true)
        addTeardownBlock { fixture.stop() }
        let url = try fixture.start()
        press("connect-model")
        addChatService(url: url, model: LocalChatFixture.model)
        press("done-panel")

        func library() {
            press("chat-actions")
            let link = app.buttons["Search chats"].firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 6))
            link.tap()
        }
        func turn(_ n: Int) {
            sendLocalQuestion(LocalChatFixture.noteQuestions[n], expecting: LocalChatFixture.noteAnswers[n],
                              fixture: fixture)
            XCTAssertEqual(fixture.verifiedCount, n + 1, fixture.diagnostic)
        }
        func capture(_ label: String) {
            guard app.state == .runningForeground else { XCTFail("App left foreground"); return }
            let a = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            a.name = label
            a.lifetime = .keepAlways
            add(a)
        }

        library()
        press("destination-memory")
        let memory = find("enable-notebook")
        XCTAssertTrue(memory.waitForExistence(timeout: 6))
        memory.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        press("new-notebook-entry")
        let box = find("notebook-body")
        XCTAssertTrue(box.waitForExistence(timeout: 6))
        box.tap()
        box.typeText(LocalChatFixture.note)
        let typedNote = expectation(for: NSPredicate(format: "value == %@", LocalChatFixture.note), evaluatedWith: box)
        wait(for: [typedNote], timeout: 5)
        press("save-notebook-entry")
        XCTAssertTrue(find("notebook-query").waitForExistence(timeout: 6))
        press("done-panel")
        turn(0)
        press("review-initial-notes")
        press("ignore-included-note")
        XCTAssertTrue(find("allow-included-note").waitForExistence(timeout: 6))
        capture("Note ignored here")
        press("close-included-notes")
        turn(1)
        press("new-chat")
        turn(2)
        XCTAssertTrue(find("review-initial-notes").exists)
        capture("Note available in another chat")
        library()
        let original = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", LocalChatFixture.noteQuestions[0]))
        XCTAssertTrue(original.firstMatch.waitForExistence(timeout: 6))
        let target = try XCTUnwrap(original.allElementsBoundByIndex.first(where: { $0.isHittable }))
        target.tap()
        XCTAssertTrue(app.staticTexts[LocalChatFixture.noteAnswers[1]].waitForExistence(timeout: 8))
        library()
        press("destination-memory")
        let canRestore = find("restore-notebook-entry").waitForExistence(timeout: 8)
        if !canRestore { capture("Missing notebook control") }
        XCTAssertTrue(canRestore)
        let undo = find("restore-notebook-entry")
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(undo.isHittable && delete.isHittable)
        XCTAssertGreaterThanOrEqual(undo.frame.width, 44)
        XCTAssertGreaterThanOrEqual(undo.frame.height, 44)
        XCTAssertGreaterThanOrEqual(delete.frame.width, 44)
        XCTAssertGreaterThanOrEqual(delete.frame.height, 44)
        XCTAssertFalse(undo.frame.intersects(delete.frame))
        capture("Note can be restored")
        press("restore-notebook-entry")
        XCTAssertTrue(find("restore-notebook-entry").waitForNonExistence(timeout: 6))
        press("done-panel")
        turn(3)
        capture("Note allowed again")
    }

    private func checkToolActivity(_ offered: Int, _ proposed: Int, _ started: Int) {
        let row = find("message-tool-activity")
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        for value in ["Tools in the first request · \(offered)", "Tool calls proposed · \(proposed)",
                      "Tool calls started · \(started)"] {
            XCTAssertTrue(row.label.contains(value), value)
        }
        XCTAssertEqual(row.label.contains("Vey offered tools."), offered > 0 && proposed == 0)
        XCTAssertEqual(row.label.contains("Vey received a tool call."), proposed > 0 && started == 0)
        XCTAssertEqual(row.label.contains("Vey sent the first request without tools."), offered == 0 && proposed == 0)
    }

    /// Run alone on a disposable iPhone profile. The model lives in this UI test runner.
    func testOnDeviceLocalStreaming() throws {
        executionTimeAllowance = 120
        try launchWithoutChatModel()
        let fixture = try LocalChatFixture()
        addTeardownBlock { fixture.stop() }
        let url = try fixture.start()
        press("connect-model")
        addChatService(url: url, model: LocalChatFixture.model)
        press("done-panel")

        sendLocalQuestion(LocalChatFixture.question, expecting: LocalChatFixture.answer, fixture: fixture)
        XCTAssertEqual(fixture.verifiedCount, 2, fixture.diagnostic)
        shot("Ordinary chat after a local calculator call")
        press("assistant-actions")
        XCTAssertFalse(app.buttons["Stop reading"].firstMatch.exists)
        press("message-details")
        XCTAssertTrue(find("message-usage").waitForExistence(timeout: 6))
        XCTAssertTrue(find("message-usage").isHittable)
        checkToolActivity(2, 1, 1)
        shot("Usage shown below the latest reply")
        press("new-chat")
        XCTAssertTrue(app.staticTexts[LocalChatFixture.answer].firstMatch.waitForNonExistence(timeout: 5))
        press("compose-tools")
        XCTAssertTrue(find("available-tool-calculate").waitForExistence(timeout: 6))
        XCTAssertTrue(find("available-tool-local_time").exists)
        XCTAssertFalse(find("available-tool-web_search").exists)
        shot("Local tools before disabling Calculator")
        press("manage-chat-tools")
        let calculator = app.switches["chat-tool-calculate"].firstMatch
        XCTAssertTrue(calculator.waitForExistence(timeout: 6))
        XCTAssertEqual(calculator.value as? String, "1")
        calculator.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let disabled = expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: calculator)
        wait(for: [disabled], timeout: 5)
        shot("Calculator disabled for the next ordinary chat")
        press("done-panel")
        sendLocalQuestion(LocalChatFixture.followUp, expecting: LocalChatFixture.lastAnswer, fixture: fixture)
        press("assistant-actions")
        press("message-details")
        checkToolActivity(1, 0, 0)
        shot("Only the local clock was offered")
        XCTAssertEqual(fixture.verifiedCount, 3, fixture.diagnostic)
        // Refocusing the composer used to spin the lazy transcript's
        // appearance callbacks indefinitely during keyboard presentation.
        let draft = find("composer")
        draft.tap()
        draft.typeText("Next")
        XCTAssertTrue(draft.waitForExistence(timeout: 4))
        XCTAssertEqual(draft.value as? String, "Next")
    }
}

/// A single serial queue owns the listener, the current request and the bounded test transcript.
private final class LocalChatFixture: @unchecked Sendable {
    static let model = "local-ui-fixture"
    static let question = "How many seats are in 18 rows of 24?"
    static let answer = "There are 432 seats."
    static let followUp = "Suggest a name for a small boat."
    static let lastAnswer = "I would call it Driftwood."
    static let note = "Solandra has berth 312."
    static let noteQuestions = [
        "Which berth for vessel Solandra?", "Can you check the berth for Solandra again?",
        "Where is the Solandra berth?", "Please check the Solandra berth once more.",
    ]
    static let noteAnswers = [
        "Saved note supplied.", "No note this time.", "Note available in this chat.", "Note available again.",
    ]
    private static let callID = "seats-1"
    private typealias JSON = [String: Any]
    private enum Issue: Error {
        case listener, endpoint, transport, headers, body, model, tools, systemPrompt, messages, toolResult
    }
    private let queue = DispatchQueue(label: "VeyUITests.LocalChatFixture")
    private let listener: NWListener
    private var active: NWConnection?
    private var count = 0
    private var failure: Issue?

    private let noteScope: Bool
    init(noteScope: Bool = false) throws {
        self.noteScope = noteScope
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
    }

    func start() throws -> String {
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: ready.signal()
            case .failed:
                self?.failure = .listener
                ready.signal()
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success, let port = listener.port, port.rawValue > 1024 else {
            throw Issue.listener
        }
        return "http://127.0.0.1:\(port.rawValue)/v1"
    }

    var verifiedCount: Int? { queue.sync { failure == nil ? count : nil } }
    var diagnostic: String {
        queue.sync {
            if let failure { return "Local fixture rejected \(failure) after \(count) verified POSTs." }
            return "\(count) verified POSTs"
        }
    }

    func stop() {
        queue.sync {
            listener.cancel()
            active?.cancel()
            active = nil
        }
    }

    private func accept(_ connection: NWConnection) {
        guard case .hostPort(.ipv4(let address), _) = connection.endpoint,
            address.rawValue == IPv4Address.loopback.rawValue, active == nil, count < (noteScope ? Self.noteQuestions.count : 3), failure == nil
        else {
            failure = failure ?? .endpoint
            connection.cancel()
            return
        }
        active = connection
        connection.start(queue: queue)
        receive(connection, buffered: Data())
    }

    private func receive(_ connection: NWConnection, buffered: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] bytes, _, end, error in
            guard let self, self.active === connection else { return }
            do {
                guard error == nil, let bytes, !bytes.isEmpty else { throw Issue.transport }
                var data = buffered
                data.append(bytes)
                guard let port = self.listener.port else { throw Issue.listener }
                guard let request = try Self.parse(data, port: port.rawValue) else {
                    guard !end else { throw Issue.body }
                    self.receive(connection, buffered: data)
                    return
                }
                let frames = try self.validateAndReply(request)
                self.count += 1
                self.active = nil
                for frame in frames.dropLast() { connection.send(content: frame, completion: .idempotent) }
                connection.send(
                    content: frames.last, contentContext: .finalMessage, isComplete: true,
                    completion: .contentProcessed { [weak self] error in
                        if error != nil { self?.failure = .transport }
                        connection.cancel()
                    })
            } catch {
                self.failure = error as? Issue ?? .body
                connection.cancel()
                self.active = nil
            }
        }
    }

    /// Accept one bounded HTTP/1.1 JSON request per connection. Never log headers or body content.
    private static func parse(_ data: Data, port: UInt16) throws -> JSON? {
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else {
            guard data.count <= 16_384 else { throw Issue.headers }
            return nil
        }
        guard split.lowerBound <= 16_384 else { throw Issue.headers }
        let lines = String(decoding: data[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        guard lines.first == "POST /v1/chat/completions HTTP/1.1" else { throw Issue.endpoint }
        var headers = [String: String]()
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw Issue.headers }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard headers[key] == nil, !key.contains("auth"), !key.contains("token"), !key.hasSuffix("key"),
                key != "cookie", key != "transfer-encoding"
            else { throw Issue.headers }
            headers[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["host"] == "127.0.0.1:\(port)",
            headers["content-type"]?.lowercased().hasPrefix("application/json") == true,
            let length = Int(headers["content-length"] ?? ""), (1...262_144).contains(length)
        else { throw Issue.headers }
        let body = data[split.upperBound...]
        guard body.count >= length else { return nil }
        guard body.count == length, let request = try JSONSerialization.jsonObject(with: body) as? JSON
        else { throw Issue.body }
        return request
    }

    private func validateAndReply(_ request: JSON) throws -> [Data] {
        guard request["model"] as? String == Self.model, request["stream"] as? Bool == true,
            let messages = request["messages"] as? [JSON], let tools = request["tools"] as? [JSON]
        else { throw Issue.model }
        let enabled = count < 2
        let expected: Set<String> = enabled ? ["calculate", "local_time"] : ["local_time"]
        let names = tools.compactMap { tool -> String? in
            guard tool["type"] as? String == "function" else { return nil }
            return (tool["function"] as? JSON)?["name"] as? String
        }
        if noteScope {
            let available = count != 1
            let current = (messages.last?["content"] as? String) ?? ""
            guard current.hasSuffix(Self.noteQuestions[count]),
                  current.contains(Self.note) == available,
                  !current.contains("ignored_notes") && !current.contains("excludedNoteIds")
            else { throw Issue.messages }
            let menu: Set<String> = available ? ["calculate","local_time","memory_search"] : ["calculate","local_time"]
            guard Set(names) == menu && tools.count == menu.count else { throw Issue.tools }
            return try stream([["role":"assistant"],["content":Self.noteAnswers[count]]], finish:"stop")
        }
        guard tools.count == expected.count, Set(names) == expected else { throw Issue.tools }
        if !enabled {
            let schemas = try JSONSerialization.data(withJSONObject: tools)
            guard !String(decoding: schemas, as: UTF8.self).lowercased().contains("calculate") else {
                throw Issue.tools
            }
        }
        let roles = count == 1 ? ["system", "user", "assistant", "tool"] : ["system", "user"]
        guard messages.map({ $0["role"] as? String }) == roles,
            messages[1]["content"] as? String == (enabled ? Self.question : Self.followUp)
        else { throw Issue.messages }
        let remote = [
            "web_search", "page_read", "calendar_list", "image_generate", "video_generate", "speech_synthesize",
        ]
        guard let system = (messages[0]["content"] as? String)?.lowercased(), system.contains("local_time"),
            system.contains("calculate") == enabled, !remote.contains(where: system.contains)
        else { throw Issue.systemPrompt }

        if count == 0 {
            let first: JSON = [
                "index": 0, "id": Self.callID, "type": "function",
                "function": ["name": "calculate", "arguments": "{\"expression\":\"18"],
            ]
            let rest: JSON = ["index": 0, "function": ["arguments": "*24\"}"]]
            return try stream(
                [["role": "assistant", "tool_calls": [first]], ["tool_calls": [rest]]],
                finish: "tool_calls")
        }
        if count == 1 {
            guard let calls = messages[2]["tool_calls"] as? [JSON], calls.count == 1,
                calls[0]["id"] as? String == Self.callID,
                (calls[0]["function"] as? JSON)?["name"] as? String == "calculate",
                messages[3]["tool_call_id"] as? String == Self.callID, messages[3]["content"] as? String == "432"
            else { throw Issue.toolResult }
        }
        let answer = enabled ? Self.answer : Self.lastAnswer
        return try stream([["role": "assistant"], ["content": answer]], finish: "stop")
    }

    private func stream(_ deltas: [JSON], finish: String) throws -> [Data] {
        let header = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-store\r\n"
        var frames = [Data]()
        for delta in deltas + [[:]] {
            var choice: JSON = ["index": 0, "delta": delta, "finish_reason": NSNull()]
            if delta.isEmpty { choice["finish_reason"] = finish }
            let event: JSON = [
                "id": "local-\(count)", "object": "chat.completion.chunk",
                "model": Self.model, "choices": [choice],
            ]
            var frame = Data("data: ".utf8)
            frame.append(try JSONSerialization.data(withJSONObject: event))
            frame.append(Data("\n\n".utf8))
            frames.append(frame)
        }
        frames.append(Data("data: [DONE]\n\n".utf8))
        let length = frames.reduce(0) { $0 + $1.count }
        frames.insert(Data((header + "Content-Length: \(length)\r\nConnection: close\r\n\r\n").utf8), at: 0)
        return frames
    }
}
