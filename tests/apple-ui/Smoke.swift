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
    func testLocalChatAndBranch() throws {
        app.launch()
        XCTAssertTrue(find("connect-model").waitForExistence(timeout: 16))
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
        press("chat-actions")
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(find("destination-theme").waitForExistence(timeout: 6))
        for _ in 0..<3 where !find("destination-transfer").isHittable { app.swipeUp() }
        press("destination-transfer")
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
        app.launch()
        guard find("connect-model").waitForExistence(timeout: 12) else {
            throw XCTSkip("The scenario requires an empty app profile.")
        }
        press("connect-model")
        try addFixture(port: port, model: "local-fixture")
        if withBackup {
            try addFixture(port: port, model: "local-backup")
            let picker = find("select-next-after-refusal")
            XCTAssertTrue(picker.waitForExistence(timeout: 8))
            picker.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        press("done-panel")
    }
    private func addFixture(port: UInt16, model: String, online: Bool = false) throws {
        press("add-service")
        let choice = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "add-chat", "Chat")
        ).firstMatch
        let available = choice.waitForExistence(timeout: 6)
        shot("Service choices")
        XCTAssertTrue(available)
        choice.tap()
        let endpoint = find("endpoint")
        XCTAssertTrue(endpoint.waitForExistence(timeout: 6))
        endpoint.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.50)).tap()
        let existing = endpoint.value as? String ?? ""
        endpoint.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count))
        let url = online ? "https://test.invalid/v1" : "http://127.0.0.1:\(port)/v1"
        endpoint.typeText(url)
        XCTAssertEqual(endpoint.value as? String, url)
        let id = find("model-id")
        id.tap()
        id.typeText(model)
        shot("Endpoint")
        press("save-service")
        XCTAssertTrue(find("add-service").waitForExistence(timeout: 8))
    }
    func testModelChange() throws {
        try connectToFixture(withBackup: true)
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
        try addFixture(port: port, model: "local-fixture")
        try addFixture(port: port, model: "external-fixture", online: true)
        press("done-panel")
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Calculate 6 * 7")
        press("send-Send")
        press("approve-transfer")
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
        root.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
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
        press("approve-transfer")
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
            if find("approve-transfer").waitForExistence(timeout: 4) { press("approve-transfer") }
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

    func testVoiceEntryPoints() throws {
        app.launch()
        let input = find("composer")
        XCTAssertTrue(input.waitForExistence(timeout: 14))
        input.tap()
        let text = "Keep this draft"
        input.typeText(text)
        XCTAssertTrue(find("send-Send").waitForExistence(timeout: 6))
        press("compose-options")
        XCTAssertTrue(find("compose-live").waitForExistence(timeout: 6))
        shot("Live voice with a draft")
        press("compose-live")
        XCTAssertTrue(find("voice-mode").waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Connect a live model to talk."].firstMatch.waitForExistence(timeout: 6))
        shot("Choose a voice mode")
        press("done-panel")
        XCTAssertTrue((input.value as? String ?? "").contains(text))
        press("chat-actions")
        press("Settings")
        press("destination-shortcuts")
        XCTAssertTrue(find("auto-read-replies").waitForExistence(timeout: 6))
        XCTAssertTrue(find("destination-live").waitForExistence(timeout: 6))
        shot("Voice and automatic reading")
        press("destination-live")
        XCTAssertTrue(find("voice-mode").waitForExistence(timeout: 6))
        press("done-panel")
        XCTAssertTrue((input.value as? String ?? "").contains(text))
    }

    func testContextSettings() throws {
        func show(_ key: String) {
            let control = find(key)
            for _ in 0..<4 where !control.isHittable { app.swipeUp() }
            XCTAssertTrue(control.waitForExistence(timeout: 6),key)
        }
        func inspect(_ key: String, _ text: String) {
            let item = find(key)
            let matches = NSPredicate(format:"label CONTAINS %@ OR value CONTAINS %@", text, text)
            let reading = expectation(for:matches, evaluatedWith:item)
            wait(for:[reading], timeout:5)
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
            inspect(key,"1M · 1,000,000")
        }
        func budget() {
            press("chat-actions")
            let settings = app.buttons["Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 6))
            settings.tap()
            XCTAssertTrue(find("destination-theme").waitForExistence(timeout: 6))
            show("destination-advanced")
            press("destination-advanced")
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
        inspect("context-input-budget","1,000,000")
        press("done-panel")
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

    /// Save an uncredentialed built-in preset in an isolated test profile.
    /// Stop at review. This case never approves a model request.
    func testResearchReviewOnly() throws {
        app.launch()
        guard find("connect-model").waitForExistence(timeout: 12) else {
            throw XCTSkip("An empty test profile is required.")
        }
        press("connect-model")
        let deepseek = app.buttons["DeepSeek"].firstMatch
        XCTAssertTrue(deepseek.waitForExistence(timeout: 7))
        deepseek.tap()
        XCTAssertTrue(find("endpoint").waitForExistence(timeout: 6))
        XCTAssertEqual(find("model-id").value as? String, "deepseek-flash")
        press("save-service")
        XCTAssertTrue(find("add-service").waitForExistence(timeout: 6))
        press("done-panel")
        press("compose-options")
        press("compose-research")
        press("edit-research-plan")
        let summary = find("research-worker-settings")
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        XCTAssertTrue(summary.label.contains("2048") && summary.label.contains("reasoning_effort = high"))
        for (option, field) in [("Extended", "8192"), ("Fast", "thinking.type = disabled")] {
            press("research-worker-mode")
            let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", option)).firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            choice.tap()
            let changed = expectation(for: NSPredicate(format: "label CONTAINS %@", field), evaluatedWith: summary)
            wait(for: [changed], timeout: 5)
            shot("Analysis " + option)
        }
        let settings = summary.label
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
        let field = find("composer")
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Calculate 6 * 7")
        press("send-Send")
        XCTAssertTrue(find("approve-transfer").waitForExistence(timeout: 6))
        shot("Review")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue((field.value as? String ?? "").contains("Calculate"))
        press("send-Send")
        press("approve-transfer")
        let reply = app.staticTexts["Local result 42"]
        if !reply.waitForExistence(timeout: 10) { shot("Unexpected result") }
        XCTAssertTrue(reply.exists)
        shot("Completed tool loop")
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
