//
//  SendFeedbackTests.swift
//  BrowserUITests
//
//  Settings > About > Send Feedback (docs/privacy.md, Send Feedback): three choices, each a GitHub
//  address on the QR code screen, and Include This Page's Address off until turned on and never
//  offered in a private tab. The addresses themselves are BrowserCore's (`FeedbackLinkTests`);
//  these check that the app wires the page, the switch and the sheet to them, since a public issue
//  must never get a page the person did not choose to add.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address; `mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class SendFeedbackTests: XCTestCase {
    /// The Debug build's update feed names `example/web-browser` (Config/App.xcconfig), which the
    /// launch below repeats, so feedback goes to the same repository.
    static let issues = "https://github.com/example/web-browser/issues/new?template="

    override func setUp() {
        continueAfterFailure = false
    }

    /// Three choices; the switch starts off and the address has no page; turned on, the problem's
    /// address carries the page; the security choice goes to private reporting, never to issues.
    @MainActor
    func testChoicesAndThePageSwitch() {
        let app = launch(private: false)
        openSendFeedback(app)
        for id in ["feedback.problem", "feedback.idea", "feedback.security"] {
            XCTAssertTrue(element(app, id).exists, "no \(id)")
        }
        let toggle = element(app, "feedback.includePage")
        XCTAssertTrue(toggle.exists, "Include This Page's Address is not offered over a normal tab's page")
        XCTAssertEqual(toggle.value as? String, "0", "Include This Page's Address starts on")

        let off = code(app, opening: "Report a Problem")
        XCTAssertTrue(off.hasPrefix(Self.issues + "bug.yml&version="), "the problem's address: \(off)")
        XCTAssertFalse(off.contains("page="), "the page went in with the switch off: \(off)")

        moveFocus(app, until: "Include This Page's Address")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 0.5)
        let on = code(app, opening: "Suggest an Idea")
        XCTAssertTrue(on.hasPrefix(Self.issues + "idea.yml&"), "the idea's address: \(on)")
        XCTAssertTrue(on.contains("page=http%3A%2F%2F127.0.0.1"), "the page did not go in with the switch on: \(on)")

        let security = code(app, opening: "Report a Security Problem")
        XCTAssertEqual(security, "https://github.com/example/web-browser/security/advisories/new")
    }

    /// Over a private tab the switch is not there, and the address has no page.
    @MainActor
    func testAPrivateTabOffersNoPage() {
        let app = launch(private: true)
        openSendFeedback(app)
        XCTAssertTrue(element(app, "feedback.problem").exists, "no Report a Problem")
        XCTAssertFalse(element(app, "feedback.includePage").exists, "the switch is offered over a private tab")
        let address = code(app, opening: "Report a Problem")
        XCTAssertFalse(address.contains("page="), "a private tab's page went in: \(address)")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(private: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-AppleLanguages", "(en)",
                "-WBUpdateFeedURL", server + "/repos/example/web-browser/releases/latest", "-updates.check", "NO",
                "-WBOpenURL", server + "/find",
            ] + (`private` ? ["-WBTestPrivate", "YES"] : []) + PhoneClient.portArguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Find"), "the test page did not open")
        return app
    }

    @MainActor
    private func openSendFeedback(_ app: XCUIApplication) {
        ToolbarPath.openSettings(app)
        moveFocus(app, until: "About")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        moveFocus(app, until: "Send Feedback")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(element(app, "feedback.problem").waitForExistence(timeout: 5), "Send Feedback did not open")
    }

    /// Selects the row `label`, reads the QR code screen's address (the code's label), and closes it.
    @MainActor
    private func code(_ app: XCUIApplication, opening label: String) -> String {
        moveFocus(app, until: label)
        XCUIRemote.shared.press(.select)
        let picture = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'QR code of '")).firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 5), "\(label) showed no QR code")
        XCTAssertTrue(app.staticTexts[label].exists, "the QR code screen is not titled \(label)")
        let address = String(picture.label.dropFirst("QR code of ".count))
        XCUIRemote.shared.press(.menu)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: picture)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "the QR code screen stayed")
        return address
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// Moves focus up, then down, until the row whose label starts with `label` has it.
    @MainActor
    private func moveFocus(_ app: XCUIApplication, until label: String) {
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true AND label BEGINSWITH %@", label)).firstMatch
        for button in [XCUIRemote.Button.up, .down] {
            for _ in 0..<14 {
                if row.exists { return }
                XCUIRemote.shared.press(button)
                Thread.sleep(forTimeInterval: 0.4)
            }
        }
        if !row.exists { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(row.exists, "no row starting \(label) took focus")
    }
}
