//
//  AllTabsTests.swift
//  BrowserUITests
//
//  All Tabs with more tabs than fit on the screen (docs/bugs/2026-11-14-held-menu-rows-missing.md).
//  With more than 12 tabs, the grid was lazy: the current tab's card, last in the grid, was never
//  made, so focus opened on the first card, the grid stayed at the top, and the phone's screen list
//  could not reach the current tab's card. Focus must open on the current tab's card, on screen,
//  on either side of the switch.
//
//  The tabs come from `-WBTestTabs 20`: XCUIRemote opens a few tabs a minute.
//  Needs the test server, as FocusTransitions does (`mise run ui:only` starts one).
//

import XCTest

nonisolated final class AllTabsTests: XCTestCase {
    /// More cards than the three rows of four that fit on the screen.
    static let tabCount = 20

    override func setUp() {
        continueAfterFailure = false
    }

    /// Twenty tabs, the last one current: All Tabs opens with focus on its card, on screen.
    @MainActor
    func testOpensOnAFarCurrentTab() {
        let app = launch()
        openAllTabs(app)
        expectFocusOnCurrentCard(app, "the normal side")
    }

    /// The same on the private side: twenty private tabs, the last one current, and All Tabs opens
    /// on the private side with focus on it.
    @MainActor
    func testOpensOnAFarCurrentPrivateTab() {
        let app = launch(arguments: ["-WBTestPrivate", "YES"])
        openAllTabs(app)
        let privateSide = app.descendants(matching: .any)["tabs.side.private"].firstMatch
        XCTAssertTrue(privateSide.waitForExistence(timeout: 5))
        XCTAssertTrue(privateSide.isSelected, "All Tabs did not open on the private side")
        expectFocusOnCurrentCard(app, "the private side")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// The app with the test server's /find page (a private tab with `-WBTestPrivate`) and new
    /// tabs after it up to `tabCount` on its side.
    @MainActor
    private func launch(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            ["-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBTestTabs", String(Self.tabCount)]
            + PhoneClient.portArguments + arguments + ["-WBOpenURL", server + "/find"]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["start.first"].waitForExistence(timeout: 10), "no start page")
        return app
    }

    @MainActor
    private func openAllTabs(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        let button = app.descendants(matching: .any)["toolbar.allTabs"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 3), "the toolbar has no All Tabs")
        for _ in 0..<12 where !button.hasFocus {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(button.hasFocus, "could not move focus to All Tabs")
        XCUIRemote.shared.press(.select)
    }

    /// Focus is on the current tab's card (the selected one, last in the grid), which is on
    /// screen, and every card exists.
    @MainActor
    private func expectFocusOnCurrentCard(
        _ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let cards = app.buttons.matching(identifier: "tabs.card")
        let focused = cards.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        let found = focused.waitForExistence(timeout: 5)
        if !found { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(found, "no card has focus on \(what)", file: file, line: line)
        XCTAssertEqual(cards.count, Self.tabCount, "not every card is in the grid on \(what)", file: file, line: line)
        let last = cards.element(boundBy: Self.tabCount - 1)
        XCTAssertTrue(last.isSelected, "the last card is not the current tab's on \(what)", file: file, line: line)
        XCTAssertTrue(last.hasFocus, "focus did not open on the current tab's card on \(what)", file: file, line: line)
        let screen = app.windows.firstMatch.frame
        XCTAssertTrue(
            screen.contains(last.frame), "the current tab's card is off screen on \(what): \(last.frame)", file: file,
            line: line)
    }
}
