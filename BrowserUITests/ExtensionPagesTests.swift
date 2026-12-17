//
//  ExtensionPagesTests.swift
//  BrowserUITests
//
//  An extension's Options and Popup, each its own row in Settings > General > Extensions. They
//  used to share one Form row, which tvOS focuses as one cell; Select on it ran both buttons
//  (docs/bugs/2026-11-15-extension-pages-one-row.md). Needs the test server's extras extension
//  (`/extension/extras.crx`), which has both pages.
//

import XCTest

nonisolated final class ExtensionPagesTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Select on Options opens the options page and nothing else; the same for Popup. In a test
    /// profile of its own, so the pool simulator's default profile keeps no extension.
    @MainActor
    func testOptionsAndPopupOpenOnePageEach() {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBProfile", "5a5a0004",
                "-WBOpenURL", server + "/extension/extras.crx",
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let install = app.buttons["tvOnly.installSheet.install"]
        XCTAssertTrue(install.waitForExistence(timeout: 15), "no install sheet")
        // Cancel has focus; Install is the row above it.
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.5)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: install)],
                timeout: 15), .completed, "the install sheet did not close")
        Thread.sleep(forTimeInterval: 1)

        ToolbarPath.openSettings(app)
        select(app, row: "General", presses: 3)
        XCTAssertTrue(app.buttons["settings.extensions"].waitForExistence(timeout: 5), "General has no Extensions")
        select(app, row: "Extensions", presses: 40)

        for (page, other) in [("Options", "Popup"), ("Popup", "Options")] {
            select(app, row: page, presses: 6)
            let title = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", ": \(page)")).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 10), "Select on \(page) did not open its page")
            Thread.sleep(forTimeInterval: 1)
            XCTAssertFalse(
                app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", ": \(other)")).firstMatch.exists,
                "Select on \(page) opened \(other) too")
            XCUIRemote.shared.press(.menu)
            XCTAssertEqual(
                XCTWaiter().wait(
                    for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: title)],
                    timeout: 5), .completed, "Menu did not close the \(page) page")
            Thread.sleep(forTimeInterval: 1)
        }
        app.terminate()
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Moves focus down until a Form row whose label starts with `row` has focus, and presses
    /// Select. In a Form the test sees the focused cell, not its button.
    @MainActor
    private func select(_ app: XCUIApplication, row: String, presses: Int) {
        let focused = app.cells.matching(NSPredicate(format: "hasFocus == true AND label BEGINSWITH %@", row))
            .firstMatch
        for _ in 0..<presses where !focused.exists {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        if !focused.exists { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(focused.exists, "no \(row) row to select")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
    }
}
