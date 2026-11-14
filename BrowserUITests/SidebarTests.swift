//
//  SidebarTests.swift
//  BrowserUITests
//
//  The sidebar (DESIGN.md, The sidebar; design stage 6b), reached until part B through the test
//  route: with `-WBTestSidebar wide|narrow` the menu's All Tabs opens it (`TestMode.sidebar`).
//  These check what the owner decided and a simulator can show: focus on the current tab's row,
//  the rows for one and two profiles, each side of the switch, the hint, the widths, and that
//  Play/Pause returns to the page without closing anything.
//
//  The held menu (Close Tab, Move) is not pressed here: XCUIRemote's long press does not open a
//  context menu (FocusTransitions, 2026-11-07). The phone presses its items as accessibility
//  actions (docs/remote.md, The screen list), and engine.md's sidebar section says how Move and
//  Close Tab were checked.
//
//  Needs the test server, as FocusTransitions does (`mise run ui:only` starts one).
//

import BrowserRemote
import XCTest

nonisolated final class SidebarTests: XCTestCase {
    /// ProfileTests' alpha profile: a second profile with a fixed id, so runs do not fill the list.
    static let secondProfile = "aaaaaaa1"

    override func setUp() {
        continueAfterFailure = false
    }

    /// Focus lands on the current tab's row, which is marked as selected; the rows sit in the 640 pt panel with their content on the safe area, and
    /// Bookmarks, History and Settings are pinned under the tabs. Play/Pause returns to the page
    /// and closes nothing.
    @MainActor
    func testOpensOnTheCurrentTabRow() {
        let app = launch(page: "/find")
        openNewTab(app)
        openSidebar(app)
        let rows = app.buttons.matching(identifier: "sidebar.tab")
        XCTAssertEqual(rows.count, 2)
        // The new tab is current and second: focus opens on it, not on the first row.
        XCTAssertTrue(rows.element(boundBy: 1).hasFocus, "focus did not open on the current tab's row")
        XCTAssertTrue(rows.element(boundBy: 1).isSelected, "the current tab's row is not marked current")
        XCTAssertFalse(rows.element(boundBy: 0).isSelected)

        // The row's platter is 616 pt from x 52: a 640 pt panel 40 pt in, 12 pt padding; its icon
        // then starts 28 pt inside, on the 80 pt safe area. The focused row is drawn a little larger.
        let first = rows.element(boundBy: 0).frame
        XCTAssertEqual(first.minX, 52, accuracy: 2)
        XCTAssertEqual(first.width, 616, accuracy: 2)
        XCTAssertEqual(first.height, 66, accuracy: 2)
        let settings = app.buttons["sidebar.settings"].frame
        XCTAssertGreaterThan(app.buttons["sidebar.bookmarks"].frame.minY, rows.element(boundBy: 1).frame.maxY)
        XCTAssertEqual(settings.maxY, 1020, accuracy: 4, "Settings does not end on the safe area's foot")

        XCUIRemote.shared.press(.playPause)
        // The current tab is the new one, so its start page is what Play/Pause returns to.
        expectFocus(app, on: "start.first", "the current tab's start page, after Play/Pause in the sidebar")
        openSidebar(app)
        XCTAssertEqual(rows.count, 2, "Play/Pause closed a tab")
    }

    /// Down from the last tab row reaches the pinned rows, and Select on History opens History.
    @MainActor
    func testPinnedRowsOpenTheirScreens() {
        let app = launch(page: "/find")
        openSidebar(app)
        choose(app, "sidebar.history")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Find on Page'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "History did not open from the sidebar")
    }

    /// The first time the sidebar opens it teaches the hold; `-hints.seen ""` clears the memory of it.
    @MainActor
    func testTeachesTheHold() {
        let app = launch(page: "/find", arguments: ["-hints.seen", ""])
        openSidebar(app)
        let hint = app.descendants(matching: .any)["hint.toast"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "the sidebar did not teach Hold Select to close a tab")
        XCTAssertFalse(hint.label.isEmpty)
    }

    /// The Private side lists no normal tab and offers New Private Tab; the tab it opens is private,
    /// and the sidebar then opens on the Private side with focus on that tab.
    @MainActor
    func testPrivateSide() {
        let app = launch(page: "/find")
        openSidebar(app)
        let privateSide = app.buttons["sidebar.side.private"]
        choose(app, "sidebar.side.private")
        let rows = app.buttons.matching(identifier: "sidebar.tab")
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 0"), object: rows)], timeout: 5)
        XCTAssertTrue(privateSide.isSelected, "the Private segment is not the chosen one")
        let newTab = app.buttons["sidebar.newTab"]
        XCTAssertEqual(newTab.label, "New Private Tab")
        choose(app, "sidebar.newTab")
        expectFocus(app, on: "start.first", "a new private tab's start page")

        openSidebar(app)
        XCTAssertTrue(privateSide.isSelected, "the sidebar did not open on the current tab's side")
        XCTAssertEqual(rows.count, 1, "the Private side lists a normal tab")
        XCTAssertTrue(rows.firstMatch.hasFocus && rows.firstMatch.isSelected, "focus is not on the private tab")
        XCTAssertEqual(app.buttons["sidebar.side.normal"].label, "1 Tab")
        XCTAssertEqual(privateSide.label, "Private 1")
    }

    /// From the second profile on, the profile row comes first, above the switch. That none shows
    /// with one profile is `SidebarTests` in BrowserCore: a pool simulator keeps ProfileTests' test
    /// profiles, so it may never have one profile again.
    @MainActor
    func testProfileRowFromTheSecondProfile() {
        let app = launch(page: "/find", arguments: ["-WBProfile", Self.secondProfile])
        openSidebar(app)
        let profile = app.buttons["sidebar.profile"]
        XCTAssertTrue(profile.exists, "no profile row with two profiles")
        XCTAssertLessThan(profile.frame.maxY, app.buttons["sidebar.side.normal"].frame.minY)
    }

    /// The narrow sidebar, to compare on the TV: a 490 pt panel, so rows of 466 pt from x 52.
    @MainActor
    func testNarrowWidth() {
        let app = launch(page: "/find", width: "narrow")
        openSidebar(app)
        let row = app.buttons.matching(identifier: "sidebar.tab").firstMatch
        XCTAssertEqual(row.frame.minX, 52, accuracy: 2)
        XCTAssertEqual(row.frame.width, 466, accuracy: 12, "the narrow row is not 466 pt (focus draws it larger)")
    }

    // MARK: Helpers

    static let surface = "browser.surface"

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(page: String, width: String = "wide", arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            ["-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBTestSidebar", width]
            + PhoneClient.portArguments + arguments + ["-WBOpenURL", server + page]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        expectFocus(app, on: Self.surface, "the page after launch", timeout: 10)
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    /// The menu, then its All Tabs, which the test route sends to the sidebar.
    @MainActor
    private func openSidebar(_ app: XCUIApplication) {
        XCUIRemote.shared.press(.playPause)
        if !app.descendants(matching: .any)["menu.address"].waitForExistence(timeout: 3) {
            XCUIRemote.shared.press(.playPause)
        }
        expectFocus(app, on: "menu.address", "the menu")
        choose(app, "menu.tabs")
        expectFocus(app, onAnyOf: ["sidebar.tab", "sidebar.newTab"], "the sidebar")
    }

    @MainActor
    private func openNewTab(_ app: XCUIApplication) {
        XCUIRemote.shared.press(.playPause)
        expectFocus(app, on: "menu.address", "the menu")
        choose(app, "menu.newTab")
        expectFocus(app, on: "start.first", "the start page of a new tab")
    }

    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 3), "\(identifier) is not on screen")
        for _ in 0..<24 {
            if target.hasFocus { break }
            let from = focusedElement(app)
            guard from.exists else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(identifier)")
        XCUIRemote.shared.press(.select)
    }

    @MainActor
    private func focusedElement(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        expectFocus(app, onAnyOf: [identifier], what, timeout: timeout, file: file, line: line)
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, onAnyOf identifiers: Set<String>, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        var seen = "nothing"
        repeat {
            let element = focusedElement(app)
            if element.exists {
                seen = "\(element.identifier)|\(element.label)"
                if identifiers.contains(element.identifier) { return }
            }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
        XCTFail("Focus is wrong on \(what): \(seen) holds it", file: file, line: line)
    }
}
