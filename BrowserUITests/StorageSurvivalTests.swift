//
//  StorageSurvivalTests.swift
//  BrowserUITests
//
//  tvOS may empty `Library/Caches` while the app is not running. History, the tab session and
//  video positions used to live there and went with it; they now live in UserDefaults
//  (docs/storage.md, The store). `-WBTestPurgeCaches YES` stands in for the purge: the app empties
//  its Caches and tmp at launch, before it opens anything there. The tab must come back, and so
//  must history, which the start page's Frequently Visited shows.
//

import XCTest

nonisolated final class StorageSurvivalTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTabsAndHistorySurviveEmptiedCaches() {
        let first = launch(["-settings.restoreTabs", "YES", "-WBOpenURL", server + "/hop?p=survive"])
        XCTAssertTrue(waitForAddress(first, containing: "p=survive"), "the page did not open")
        // The store writes 1.5 s after the last change, the session 2 s after the last load.
        Thread.sleep(forTimeInterval: 5)
        first.terminate()

        let restored = launch(["-settings.restoreTabs", "YES", "-WBTestPurgeCaches", "YES"])
        XCTAssertTrue(waitForAddress(restored, containing: "p=survive"), "the tab did not come back after the purge")
        Thread.sleep(forTimeInterval: 3)
        restored.terminate()

        // On Launch: Home Page, so the start page shows; its Frequently Visited reads history.
        let home = launch(["-settings.restoreTabs", "NO", "-WBTestPurgeCaches", "YES"])
        let tile = home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Hop survive"))
            .firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "history did not survive: no Frequently Visited tile")
        home.terminate()
    }

    /// The add-on code lives in Caches too; a copy in UserDefaults (`FileVault`) puts it back.
    /// In a test profile of its own, so the pool simulator's default profile keeps no add-on.
    @MainActor
    func testAddOnsSurviveEmptiedCaches() {
        let profile = ["-WBProfile", "5a5a0001"]
        let script = launch(profile + ["-WBOpenURL", server + "/userscripts/page.user.js"])
        pressInstall(script, "the userscript")
        script.terminate()
        let addOn = launch(profile + ["-WBOpenURL", server + "/extension/sample.crx"])
        pressInstall(addOn, "the extension")
        // The copy follows a change a second later.
        Thread.sleep(forTimeInterval: 4)
        addOn.terminate()

        let page = launch(profile + ["-WBTestPurgeCaches", "YES", "-WBOpenURL", server + "/userscripts"])
        XCTAssertTrue(
            page.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Page-world script ran")).firstMatch
                .waitForExistence(timeout: 15), "the userscript did not run after the purge")
        page.terminate()
        let site = launch(profile + ["-WBTestPurgeCaches", "YES", "-WBOpenURL", server + "/extension"])
        XCTAssertTrue(
            site.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "WB Sample Extension ran")).firstMatch
                .waitForExistence(timeout: 20), "the extension did not run after the purge")
        site.terminate()
    }

    /// Presses the install sheet's Install.
    @MainActor
    private func pressInstall(_ app: XCUIApplication, _ what: String) {
        let install = app.buttons["installSheet.install"]
        XCTAssertTrue(install.waitForExistence(timeout: 15), "no install sheet for \(what)")
        // Install is the sheet's first button and has focus once the sheet has loaded (seen in the
        // simulator; the button does not report `hasFocus` to the test).
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: install)],
                timeout: 15) == .completed, "the sheet for \(what) did not close")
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

    /// Opens the menu to read the page's address until it contains `text`, closing it each time.
    @MainActor
    private func waitForAddress(_ app: XCUIApplication, containing text: String, timeout: TimeInterval = 20) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            Thread.sleep(forTimeInterval: 1.5)
            XCUIRemote.shared.press(.playPause)
            guard app.descendants(matching: .any)["menu.address"].waitForExistence(timeout: 3) else { continue }
            let address = app.buttons["menu.address"].label
            XCUIRemote.shared.press(.menu)
            if address.contains(text) { return true }
        } while Date() < deadline
        return false
    }
}
