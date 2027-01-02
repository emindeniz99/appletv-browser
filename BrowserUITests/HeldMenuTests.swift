//
//  HeldMenuTests.swift
//  BrowserUITests
//
//  The first Select after a held Select's menu closes must do what Select does
//  (docs/bugs/2026-11-14-select-lost-after-held-menu.md). The sidebar's tab rows and All Tabs'
//  cards have a held menu (SwiftUI's `contextMenu`); after it closed with Back, the next Select
//  was lost and only the one after it opened the tab. The link menu's own check is in
//  `SmartFocusTests.testSelectAfterTheLinkMenuClosesFollowsTheLink`.
//
//  A slow press is the other side: on a row without a held menu it is a press
//  (docs/bugs/2027-01-02-slow-select-ignored.md).
//
//  Each menu test waits until the menu is gone and focus is back on the row or card before it presses
//  Select, so a press lost to the menu's closing animation is not what it measures.
//
//  XCUIRemote's long press does open these menus (tvOS 27.2 simulator, 2026-11-16). Their items
//  are `_UIContextMenuCell`s, not buttons, so `app.buttons["Close Tab"]` never finds them, which
//  is likely why older comments here say the press opens no menu; they are found by label.
//
//  Needs the test server, as FocusTransitions does (`mise run ui:only` starts one).
//

import XCTest

nonisolated final class HeldMenuTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// All Tabs: hold Select on the current tab's card, Back out of its menu, Select: the card's tab
    /// opens and All Tabs closes.
    @MainActor
    func testSelectAfterACardMenuOpensTheTab() {
        let app = launch()
        openAllTabs(app)
        let card = app.buttons.matching(identifier: "tabs.card").firstMatch
        XCTAssertTrue(ToolbarPath.waitForFocus(on: card, timeout: 5), "focus did not open on the card")
        openAndCloseHeldMenu(app, backOn: card)
        XCUIRemote.shared.press(.select)
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: card)
        XCTAssertEqual(
            XCTWaiter().wait(for: [closed], timeout: 4), .completed,
            "the first Select after the card's menu closed did not open the tab")
    }

    /// The sidebar: hold Select on the current tab's row, Back out of its menu, Select: the row's tab
    /// is shown and the sidebar closes.
    @MainActor
    func testSelectAfterASidebarRowMenuOpensTheTab() {
        let app = launch()
        ToolbarPath.openSidebar(app)
        let newTab = app.buttons["sidebar.newTab"]
        openAndCloseHeldMenu(app, backOn: nil)
        XCUIRemote.shared.press(.select)
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: newTab)
        XCTAssertEqual(
            XCTWaiter().wait(for: [closed], timeout: 4), .completed,
            "the first Select after the row's menu closed did not open the tab")
    }

    /// The start page: hold Select on a tile, Back out of its menu, hold again: the menu opens again, each
    /// time. With `axe`'s keys the second hold did nothing or acted wrongly
    /// (docs/research/2026-12-23-walkthrough-0.9.0.md).
    @MainActor
    func testATilesMenuOpensAgainAfterItClosed() {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBTestWebApp", server + "/link-actions",
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let tile = app.descendants(matching: .any)["start.first"].firstMatch
        XCTAssertTrue(ToolbarPath.waitForFocus(on: tile, timeout: 10), "focus did not open on the first tile")
        for _ in 0..<4 { openAndCloseHeldMenu(app, backOn: tile, row: "Remove from Start Page") }
    }

    /// The toolbar's All Tabs held: its menu opens on New Private Tab, not on the red Close This
    /// Tab, where the next Select closed the tab (first-time walkthrough, 2026-12-16).
    @MainActor
    func testAllTabsHeldMenuOpensOnASafeRow() {
        let app = launch()
        ToolbarPath.raise(app)
        let button = app.descendants(matching: .any)["toolbar.allTabs"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 3), "the toolbar has no All Tabs")
        for _ in 0..<12 where !button.hasFocus {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(button.hasFocus, "could not move focus to All Tabs")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        let row = { (label: String) in
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        }
        XCTAssertTrue(row("Close This Tab").waitForExistence(timeout: 5), "holding Select opened no menu")
        // XCUITest reports no focus inside a held menu, so the menu's first row is told by what
        // Select does there: New Private Tab opens a private tab; Close This Tab would close the
        // page.
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.select)
        // A new private tab opens on the start page's Private Browsing heading.
        let privateStart = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Private Browsing'"))
        XCTAssertTrue(
            privateStart.firstMatch.waitForExistence(timeout: 5),
            "Select on the menu's first row did not open a private tab")
    }

    /// A slow press, 0.6 s, on rows without a held menu is a press, once: it opens a Settings row's
    /// list of choices, and takes the choice there. Both ignored every press from 0.4 s on
    /// (docs/bugs/2027-01-02-slow-select-ignored.md). In the same kind of list a row with a menu keeps
    /// its hold (`testSelectAfterASidebarRowMenuOpensTheTab`).
    @MainActor
    func testASlowSelectIsAPressOnRowsWithoutAMenu() {
        let app = XCUIApplication()
        app.launchArguments = TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        ToolbarPath.openSettings(app)
        ToolbarPath.moveFocus(app, to: app.buttons["settings.page.privacy"])
        XCUIRemote.shared.press(.select)
        let row = app.descendants(matching: .any)["settings.historyLimit"].firstMatch
        ToolbarPath.moveFocus(app, to: row)
        XCUIRemote.shared.press(.select, forDuration: 0.6)
        let choice = app.buttons["After One Month"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 4), "a slow Select on the row did not open its list")
        ToolbarPath.moveFocus(app, to: choice)
        XCUIRemote.shared.press(.select, forDuration: 0.6)
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: choice)
        XCTAssertEqual(
            XCTWaiter().wait(for: [closed], timeout: 4), .completed, "a slow Select on a choice did not take it")
        // A press taken twice would open the list again from the row that has the focus now.
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(choice.exists, "one slow Select acted twice")
        XCTAssertTrue(row.label.contains("After One Month"), "the choice was not kept: \(row.label)")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBOpenURL", server + "/link-actions",
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["browser.surface"].waitForExistence(timeout: 10), "no page")
        Thread.sleep(forTimeInterval: 2)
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

    /// Holds Select on the focused row or card until its menu shows `row`, then closes the menu
    /// with Back, and waits until the menu is gone and focus is back on `item` (the focused list
    /// cell when nil) for a second.
    @MainActor
    private func openAndCloseHeldMenu(
        _ app: XCUIApplication, backOn item: XCUIElement?, row: String = "Close Tab",
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        let closeTab = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", row)).firstMatch
        XCTAssertTrue(closeTab.waitForExistence(timeout: 5), "holding Select opened no menu", file: file, line: line)
        XCUIRemote.shared.press(.menu, forDuration: 0.15)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: closeTab)
        XCTAssertEqual(
            XCTWaiter().wait(for: [gone], timeout: 5), .completed, "Back did not close the menu", file: file, line: line
        )
        if let item {
            XCTAssertTrue(
                ToolbarPath.waitForFocus(on: item, timeout: 5), "focus did not come back", file: file, line: line)
        } else {
            XCTAssertTrue(
                ToolbarPath.waitForSidebar(app), "focus did not come back to the sidebar", file: file, line: line)
        }
        Thread.sleep(forTimeInterval: 1)
    }
}
