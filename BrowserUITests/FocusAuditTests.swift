//
//  FocusAuditTests.swift
//  BrowserUITests
//
//  The focus audit of 2026-11-16 (main 50b06fed, tvOS 27.2 simulator): the places where a press
//  went nowhere, landed on the wrong item, or left focus on something dimmed. The rule each test
//  holds is tvOS's, as Apple's own apps behave (DESIGN.md, Focus): a press moves focus to the
//  nearest item that way; closing returns to the opener; focus never stays on something dimmed,
//  hidden or gone; a shelf remembers the item you left.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200` from the
//  repository (TEST_RUNNER_WB_SERVER overrides the address; `mise run ui:only` starts one).
//  Simulator only. See docs/testing.md.
//

import XCTest

nonisolated final class FocusAuditTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    static let surface = "browser.surface"

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches the app afresh with one tab on `page` from the test server (or what `arguments`
    /// open), no hints, and the touch surface moving the pointer unless `smartFocus`.
    @MainActor
    @discardableResult
    private func launch(page: String?, smartFocus: Bool = false, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        let surface = smartFocus ? [] : ["-settings.touchSurface", "movePointer"]
        app.launchArguments =
            ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"] + surface + PhoneClient.portArguments
            + arguments
        if let page { app.launchArguments += ["-WBOpenURL", server + page] }
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        if page != nil {
            expectFocus(app, on: Self.surface, "the page after launch", timeout: 10)
            Thread.sleep(forTimeInterval: 1.5)
        }
        return app
    }

    /// Moves focus to the element with `identifier` and selects it.
    @MainActor
    private func choose(
        _ app: XCUIApplication, _ identifier: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen", file: file, line: line)
        moveFocus(app, to: target, file: file, line: line)
        XCUIRemote.shared.press(.select)
    }

    /// Presses arrows toward `target` until it has focus.
    @MainActor
    private func moveFocus(
        _ app: XCUIApplication, to target: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        for _ in 0..<24 {
            if target.hasFocus { return }
            guard let from = FocusLook.focused(app) else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(
            target.hasFocus, "could not move focus to \(target.identifier) \(target.label)", file: file, line: line)
    }

    /// Presses `button`, at most `presses` times, until an element matching `predicate` has focus.
    @MainActor
    private func press(
        _ button: XCUIRemote.Button, _ app: XCUIApplication, until predicate: NSPredicate, presses: Int = 20
    ) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<presses {
            if match.exists { return true }
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return match.exists
    }

    /// On Settings' first page, opens the page whose row starts with `title`.
    @MainActor
    private func openSettingsPage(_ app: XCUIApplication, _ title: String) {
        let row = NSPredicate(format: "hasFocus == true AND (label == %@ OR label BEGINSWITH %@)", title, title + ",")
        XCTAssertTrue(
            press(.up, app, until: row, presses: 12) || press(.down, app, until: row, presses: 16),
            "Settings has no \(title) page")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        FocusLook.wait(app, what, timeout: timeout, file: file, line: line) { $0 == identifier }
    }

    /// Waits until the focused element's label matches `predicate` (rows with no identifier).
    @MainActor
    @discardableResult
    private func expectFocusedLabel(
        _ app: XCUIApplication, _ what: String, timeout: TimeInterval = 5, file: StaticString = #filePath,
        line: UInt = #line, accepts: @escaping (String) -> Bool
    ) -> String {
        FocusLook.wait(
            app, what, timeout: timeout, file: file, line: line, identifier: { FocusLook.focused($0)?.label },
            accepts: accepts)
    }

    @MainActor
    private func ringLabel(_ app: XCUIApplication) -> String {
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        return ring.exists ? ring.label : ""
    }

    @MainActor
    private func expectRing(
        _ app: XCUIApplication, _ label: String, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: ring)
        XCTAssertEqual(
            XCTWaiter().wait(for: [match], timeout: 5), .completed,
            "\(what): the ring is on '\(ringLabel(app))', not '\(label)'", file: file, line: line)
    }

    // MARK: 1. History: Down from Clear History returns to the list

    /// Up from a History row lands on Clear History, at the header's trailing end. A list panel's
    /// content is a 1160 pt column on the leading side, so nothing lay under the button and Down
    /// did nothing: only Back left it, and Back closes History. Down goes back to the list.
    @MainActor
    func testHistoryDownFromClearHistoryReturnsToTheList() {
        let app = launch(page: "/find")
        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.history"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Find on Page'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "History lists no page")
        moveFocus(app, to: row)
        XCUIRemote.shared.press(.up)
        expectFocus(app, on: "history.clear.destructive", "Clear History after Up from the first row")
        XCUIRemote.shared.press(.down)
        expectFocusedLabel(app, "a History row after Down from Clear History") { $0.contains("Find on Page") }
    }
}

// MARK: 2. Toolbar: focus leaves a control that just dimmed

extension FocusAuditTests {
    /// Back until the first page dims Back, and Forward until the last dims Forward. Focus stayed
    /// on the dimmed button, where Select does nothing; it moves to the nearest control that
    /// applies (DESIGN.md, Focus: never on something dimmed).
    @MainActor
    func testToolbarFocusLeavesBackAndForwardWhenTheyDim() {
        let app = launch(page: "/link-actions", smartFocus: true)
        expectRing(app, "Target one", "the ring starts on the first link")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Link target one"), "the link did not open")
        ToolbarPath.raise(app)
        choose(app, "toolbar.back")
        expectEnabledControl(app, notOn: "toolbar.back", "the toolbar after Back reached the first page")
        choose(app, "toolbar.forward")
        expectEnabledControl(app, notOn: "toolbar.forward", "the toolbar after Forward reached the last page")
    }

    /// Focus is on a toolbar control other than `dimmed`, and that control applies.
    @MainActor
    private func expectEnabledControl(
        _ app: XCUIApplication, notOn dimmed: String, _ what: String, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        FocusLook.wait(app, what, timeout: 5, file: file, line: line) { $0.hasPrefix("toolbar.") && $0 != dimmed }
        XCTAssertEqual(
            FocusLook.focused(app)?.isEnabled, true, "\(what): focus is on a dimmed control", file: file, line: line)
    }
}

