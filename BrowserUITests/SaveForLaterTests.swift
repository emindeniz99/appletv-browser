//
//  SaveForLaterTests.swift
//  BrowserUITests
//
//  Save for Later (DESIGN.md, The toolbar: Share; The start page): a page saved from Share shows on
//  a new tab's start page, and choosing it there opens it and marks it read, so it leaves the
//  shelf, as Safari's Reading List does. Share then offers Remove from Save for Later on that page.
//  In a test profile of its own, so the pool simulator's default profile keeps nothing.
//

import XCTest

nonisolated final class SaveForLaterTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    func testSaveFromShareShowsOnTheShelfAndOpens() {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBProfile", "5a5a5f01",
                "-WBOpenURL", server + "/hop?p=later",
            ]
        app.launch()
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop later", timeout: 20), "the page did not open")

        ToolbarPath.raise(app)
        choose(app, "toolbar.share")
        choose(app, "share.saveForLater")
        Thread.sleep(forTimeInterval: 1)

        // A new tab: the start page, with the saved page on its Save for Later shelf.
        ToolbarPath.raise(app)
        choose(app, "toolbar.newTab")
        let cell = app.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "(identifier == 'start.saved' OR identifier == 'start.first') AND label CONTAINS %@",
                    "Hop later")
            )
            .firstMatch
        // The shelf sits under Favorites and Frequently Visited, and its grid makes its cells only
        // once it scrolls into view: Down until it does.
        XCTAssertTrue(
            app.staticTexts["Save for Later"].waitForExistence(timeout: 5), "the start page has no Save for Later shelf"
        )
        for _ in 0..<6 where !cell.exists {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(cell.waitForExistence(timeout: 3), "the saved page is not on the start page's shelf")
        moveFocus(app, to: cell)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            ToolbarPath.waitForTitle(app, containing: "Hop later", timeout: 15), "the saved page did not open")

        // Opened from Save for Later, it is read: Share now offers to remove it, and a new tab's
        // shelf no longer lists it.
        ToolbarPath.raise(app)
        choose(app, "toolbar.share")
        XCTAssertTrue(
            app.buttons["share.removeFromSaveForLater"].waitForExistence(timeout: 3),
            "Share does not show the page as saved")
        XCUIRemote.shared.press(.menu)
        ToolbarPath.raise(app)
        choose(app, "toolbar.newTab")
        XCTAssertTrue(app.descendants(matching: .any)["start.first"].waitForExistence(timeout: 5), "no start page")
        XCTAssertFalse(app.staticTexts["Save for Later"].exists, "a page read from the shelf stays on it")

        // It is still in the list, read, until it is deleted.
        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.savedForLater"])
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'saved.row' AND label CONTAINS %@", "Hop later")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the page is not in the Save for Later list")
        XCTAssertFalse(row.label.contains("Unread"), "the opened page is still unread: \(row.label)")
        app.terminate()
    }

    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen")
        moveFocus(app, to: target)
        XCUIRemote.shared.press(.select)
    }

    @MainActor
    private func moveFocus(_ app: XCUIApplication, to target: XCUIElement) {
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
        XCTAssertTrue(target.hasFocus, "could not move focus to \(target.identifier) \(target.label)")
    }
}
