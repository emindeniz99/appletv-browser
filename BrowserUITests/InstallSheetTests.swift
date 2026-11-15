//
//  InstallSheetTests.swift
//  BrowserUITests
//
//  A page opens a userscript's install sheet just by loading a `.user.js` address. Focus used to
//  land on Install, so one press of Select, meant for the page, installed what the page sent
//  (docs/bugs/2026-11-15-install-sheet-focus.md). Focus now lands on Cancel.
//

import XCTest

nonisolated final class InstallSheetTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// In a test profile of its own, so the pool simulator's default profile keeps no add-on.
    @MainActor
    func testSelectOnANewSheetInstallsNothing() {
        let profile = ["-WBProfile", "5a5a0002"]
        let app = launch(profile + ["-WBOpenURL", server + "/userscripts/page.user.js"])
        let install = app.buttons["installSheet.install"]
        XCTAssertTrue(install.waitForExistence(timeout: 15), "no install sheet")
        // The sheet has loaded and taken focus (the buttons do not report `hasFocus` to the test).
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: install)],
                timeout: 15) == .completed, "Select did not close the sheet")
        app.terminate()

        // The script would mark the page if it had been installed.
        let page = launch(profile + ["-WBOpenURL", server + "/userscripts"])
        XCTAssertTrue(
            page.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "No userscript ran here")).firstMatch
                .waitForExistence(timeout: 15), "the test page did not open")
        Thread.sleep(forTimeInterval: 5)
        XCTAssertFalse(
            page.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Page-world script ran")).firstMatch
                .exists, "Select on the sheet installed the script")
        page.terminate()
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-settings.showHints", "NO"] + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }
}
