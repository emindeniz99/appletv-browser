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
        let install = app.buttons["tvOnly.installSheet.install"]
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

    /// A script that grants `unsafeWindow` with `GM_xmlhttpRequest` used to run among the page's
    /// scripts, where the page could take its bridge (docs/bugs/2026-11-15-page-takes-userscript-bridge.md).
    /// It now runs in its own world: it sees the page's document and copies of the page's values, not
    /// its functions; its request goes out under `@connect self` (the frame's host, as WebKit reports
    /// it), and the page, which replaced the built-ins a bridge passes through, finds no reply hook
    /// and no bridge name.
    @MainActor
    func testUnsafeWindowWithRequestsRunsInItsOwnWorld() {
        let profile = ["-WBProfile", "5a5a0003"]
        let sheet = launch(profile + ["-WBOpenURL", server + "/userscripts/unsafe.user.js"])
        let install = sheet.buttons["tvOnly.installSheet.install"]
        XCTAssertTrue(install.waitForExistence(timeout: 15), "no install sheet")
        // The Runs In row (or the note under the permissions) says where it runs.
        let ownWorld = NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "own space", "own space")
        XCTAssertTrue(
            sheet.descendants(matching: .any).matching(ownWorld).firstMatch.waitForExistence(timeout: 5),
            "the sheet does not say the script runs in its own world")
        // Cancel has focus; Install is the button above it.
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.5)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: install)],
                timeout: 15) == .completed, "the sheet did not close")
        Thread.sleep(forTimeInterval: 2)
        sheet.terminate()

        let page = launch(profile + ["-WBOpenURL", server + "/userscripts/unsafe"])
        XCTAssertTrue(
            page.staticTexts.matching(
                NSPredicate(
                    format: "label CONTAINS %@",
                    "WB unsafeWindow Sample ran: own-world, reads page values, document shared, xhr 200")
            ).firstMatch.waitForExistence(timeout: 20),
            "the script did not run in its own world with its request, reading copies of the page's values")
        XCTAssertTrue(
            page.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Reply hooks the page sees: 0"))
                .firstMatch.waitForExistence(timeout: 10), "the page found the script's reply hook")
        // The page replaced the built-ins a bridge would pass through before anything ran; none of
        // them was handed a handler, hook or secret name, and the script's write stayed in its world.
        XCTAssertTrue(
            page.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Bridge names the page caught: 0"))
                .firstMatch.exists, "a bridge name reached the page's built-ins")
        XCTAssertTrue(
            page.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "The page sees the script write: no"))
                .firstMatch.exists, "the script's write reached the page")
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
