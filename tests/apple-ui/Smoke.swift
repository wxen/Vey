import XCTest

final class Smoke: XCTestCase {
    private var app:XCUIApplication!
    override func setUpWithError() throws {
        continueAfterFailure=false
        app=XCUIApplication()
        app.launchArguments=["-AppleLanguages","(en)","-AppleLocale","en_US"]
    }
    private func find(_ key:String) -> XCUIElement {
        app.descendants(matching:.any).matching(identifier:key).firstMatch
    }
    private func press(_ key:String,_ file:StaticString=#filePath,_ line:UInt=#line) {
        let node=find(key)
        XCTAssertTrue(node.waitForExistence(timeout:8),key,file:file,line:line)
        node.tap()
    }
    private func shot(_ name:String){
        let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)
    }
    func testLocalChatAndBranch() throws {
        app.launch()
        XCTAssertTrue(find("connect-model").waitForExistence(timeout:16))
        shot("First launch")
        let field=find("composer")
        XCTAssertTrue(field.waitForExistence(timeout:5))
        field.tap()
        field.typeText("18 * 24")
        press("send-Send")
        XCTAssertTrue(app.staticTexts["432"].waitForExistence(timeout:8))
        shot("Local calculator")
        press("Branch")
        XCTAssertTrue(app.staticTexts["432"].waitForExistence(timeout:6))
        press("new-chat")
        XCTAssertTrue(find("connect-model").waitForExistence(timeout:5))
        press("connect-model")
        XCTAssertTrue(find("add-service").waitForExistence(timeout:6))
        shot("Service list")
        press("done-panel")
    }
    func testAppearance() throws {
        app.launchArguments.append("--preview-appearance")
        app.launch()
        guard find("icon-Script").waitForExistence(timeout:10) else {
            throw XCTSkip("Alternate application icons are unavailable")
        }
        for name in ["Fold","Bloom","Script"] {XCTAssertTrue(find("icon-"+name).exists)}
        let selected=["Fold","Bloom","Script"].filter{find("icon-"+$0).value as? String=="Selected"}
        XCTAssertEqual(selected.count,1)
        shot("Appearance")
        press("done-panel")
    }
    // Simulator versions can throttle successive system icon confirmation dialogs.
    // Run each test in a separate device session to verify persistent OS state.
    func testFoldIcon() throws {try changeIcon("Fold")}
    func testBloomIcon() throws {try changeIcon("Bloom")}
    func testPrimaryIcon() throws {try changeIcon("Script")}
    private func changeIcon(_ choice:String) throws {
        app.launchArguments.append("--preview-appearance")
        app.launch()
        let target=find("icon-"+choice)
        guard target.waitForExistence(timeout:10) else {throw XCTSkip("No alternate icon API on this host")}
        if target.value as? String != "Selected" {
            press("icon-"+choice)
            let alert=app.alerts.firstMatch
            if alert.waitForExistence(timeout:3) {
                let text=alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator:" ")
                shot("Request-"+choice)
                XCTAssertTrue(text.contains("Vey") || text.contains("icon"))
                alert.buttons.firstMatch.tap()
                if text.contains("system is busy") {throw XCTSkip("OS is temporarily rejecting further icon requests. Repeat in a fresh session.")}
            }
            shot("Selected-"+choice)
        }
        app.terminate()
        app.launch()
        XCTAssertTrue(target.waitForExistence(timeout:10))
        shot("Relaunch-"+choice)
        XCTAssertEqual(target.value as? String,"Selected",choice+" should persist after relaunch")
        press("done-panel")
    }
}
