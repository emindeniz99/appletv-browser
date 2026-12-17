//
//  AllTabsTests.swift
//  BrowserUITests
//
//  All Tabs with more tabs than fit on the screen (docs/bugs/2026-11-14-held-menu-rows-missing.md).
//  With more than 12 tabs the lazy grid had not made the current tab's card, last in the grid, when
//  All Tabs opened, so focus opened on the first card, the grid stayed at the top, and the phone's
//  screen list could not reach the current tab's card. Focus must open on the current tab's card,
//  on screen, on either side of the switch. The grid stays lazy (it scrolls to the card first), so
//  only the cards near it exist.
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
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBTestTabs", String(Self.tabCount),
            ]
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
        let current = cards.matching(NSPredicate(format: "selected == true")).firstMatch
        let found = current.waitForExistence(timeout: 5) && ToolbarPath.waitForFocus(on: current, timeout: 5)
        if !found { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(found, "focus did not open on the current tab's card on \(what)", file: file, line: line)
        // The current tab is the last: no card lies below or after it.
        let frame = current.frame
        let later = cards.allElementsBoundByIndex.filter {
            $0.frame.minY > frame.maxY || ($0.frame.minY == frame.minY && $0.frame.minX > frame.minX)
        }
        XCTAssertTrue(later.isEmpty, "the focused card is not the last tab's on \(what)", file: file, line: line)
        XCTAssertTrue(
            app.windows.firstMatch.frame.contains(frame), "the current tab's card is off screen on \(what): \(frame)",
            file: file, line: line)
    }
}
