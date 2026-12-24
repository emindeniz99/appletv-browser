//
//  WebAppTests.swift
//  BrowserUITests
//
//  Favourites as web apps (C32, DESIGN.md, Favourites as apps): a favourite marked Open as App
//  opens full screen in a tab of its own, with no toolbar and no reading pill, and Back on its
//  first page brings the toolbar back, as on any page. On Launch can open it in front of the
//  session's tabs.
//
//  `-WBTestWebApp <address>` marks the favourite as its held menu's Always Open as App would, and
//  `-WBTestLaunchWebApp YES` sets On Launch to it.
//  Each test has its own profile: an app favourite and On Launch's app would otherwise open in
//  every later test's launch.
//
//  The app's page is `/hang?s=4`, which answers after four seconds: a normal tab shows the reading
//  pill all that time (`StalledLoadTests`), so a pill that never comes is the app's doing.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class WebAppTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The app's tile on the start page opens the page with no pill while it loads and focus on
    /// the page; Back on the app's first page raises the toolbar, focus on the address.
    @MainActor
    func testAnAppFavouriteOpensWithoutTheToolbarAndBackBringsItBack() {
        let app = launch(profile: "5a5a0e32", arguments: ["-settings.restoreTabs", "NO"])
        let tile = app.descendants(matching: .any)["start.first"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "no start page")
        XCTAssertTrue(tile.label.contains("Test App"), "the first tile is not the app favourite: \(tile.label)")
        expectFocus(app, on: "start.first", "the app's tile, first on the start page", timeout: 10)
        // The launch adds the favourite and marks it, which draws its tile again: let it settle.
        Thread.sleep(forTimeInterval: 1.5)
        XCUIRemote.shared.press(.select)

        // The whole slow load: a normal tab shows the pill from the first second.
        let pill = app.descendants(matching: .any)["pill"]
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            XCTAssertFalse(pill.exists, "the reading pill showed over the app")
            Thread.sleep(forTimeInterval: 0.25)
        }
        expectFocus(app, on: "browser.surface", "the app's page, with nothing of the browser over it")

        // Back on the app's first page brings the toolbar, as it does on any page.
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.address", "the toolbar, raised by Back on the app's first page")
        app.terminate()
    }

    /// On Launch set to the app opens it at the next launch, in front, with no pill.
    @MainActor
    func testOnLaunchOpensTheApp() {
        // The first launch adds the favourite and sets On Launch; the second is the one that opens it.
        launch(profile: "5a5a0e33", arguments: ["-WBTestLaunchWebApp", "YES"]).terminate()
        let app = launch(profile: "5a5a0e33", arguments: ["-WBTestLaunchWebApp", "YES"])
        let pill = app.descendants(matching: .any)["pill"]
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            XCTAssertFalse(pill.exists, "the reading pill showed over the app at launch")
            Thread.sleep(forTimeInterval: 0.25)
        }
        expectFocus(app, on: "browser.surface", "the app's page at launch, not the start page", timeout: 10)
        XCTAssertTrue(ToolbarPath.pageTitle(app).contains("Slow page"), "the app's page did not open at launch")
        app.terminate()
    }

    /// Always Open as App in the tile's held menu is a switch, and the tile looks the same after it: a
    /// toast says what it changed (docs/bugs/2026-12-24-open-as-app-says-nothing.md).
    @MainActor
    func testTheHeldMenusSwitchSaysWhatItChanged() {
        let app = launch(profile: "5a5a0e34", arguments: ["-settings.restoreTabs", "NO"])
        expectFocus(app, on: "start.first", "the app's tile, first on the start page", timeout: 10)
        Thread.sleep(forTimeInterval: 1.5)
        // The launch marked it, so the first press turns it off and the second on again.
        for said in ["Test App now opens as a page again.", "Test App now opens full screen, as an app."] {
            XCUIRemote.shared.press(.select, forDuration: 1.2)
            let row = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Always Open as App'"))
                .firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "the held menu has no Always Open as App")
            Thread.sleep(forTimeInterval: 1)
            // Under Move, the menu's first row.
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.staticTexts[said].waitForExistence(timeout: 5), "nothing said: \(said)")
            expectFocus(app, on: "start.first", "the tile after its menu")
            Thread.sleep(forTimeInterval: 1.5)
        }
        app.terminate()
    }

    // MARK: Helpers

    @MainActor
    private func launch(profile: String, arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-AppleLanguages", "(en)", "-WBProfile", profile,
                "-WBTestWebApp", server + "/hang?s=4",
            ]
            + PhoneClient.portArguments + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        FocusLook.wait(app, what, timeout: timeout, file: file, line: line) { $0 == identifier }
    }
}
