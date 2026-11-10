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
