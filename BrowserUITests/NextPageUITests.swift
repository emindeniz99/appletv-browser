//
//  NextPageUITests.swift
//  BrowserUITests
//
//  What belongs to one page must not be shown for the next. A page without a title went by the name
//  of the page before it, in the sidebar and in History
//  (docs/bugs/2026-12-23-untitled-page-keeps-the-last-pages-title.md), and "N blocked" went on from
//  the last site's number after a typed address
//  (docs/bugs/2026-12-23-blocked-count-carries-to-a-typed-address.md). The rules are in BrowserCore
//  (`TabTitleTests`); these look at what a viewer sees.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class NextPageUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A page with a title goes on to a JSON answer of the same site: the sidebar and History name
    /// the answer by its host, and the page keeps its own row.
    @MainActor
    func testAPageWithoutATitleIsNamedByItsHost() {
        let app = launch("/next?to=/text-view/small.json")
        // The page goes on after a second, to eight rows of JSON.
        Thread.sleep(forTimeInterval: 5)
        XCTAssertEqual(ToolbarPath.pageTitle(app), "127.0.0.1", "the sidebar names the JSON by the page before it")

        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.history"])
        XCTAssertTrue(app.buttons["history.clear.destructive"].waitForExistence(timeout: 5), "History did not open")
        shoot("history")
        XCTAssertEqual(rows(app, "Navigates by itself").count, 1, "History has the page's name twice")
        XCTAssertTrue(rows(app, "127.0.0.1, 127.0.0.1").firstMatch.exists, "History has no row for the JSON")
    }

    /// The toolbar names a typed address at once, while the page before it is still on screen and
    /// WebKit still gives that page's title. A bookmark made then would keep it.
    @MainActor
    func testAnAddressOnItsWayIsNotNamedByThePageBeforeIt() {
        let app = launch("/find")
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Find on Page"), "the page did not open")
        type(app, KeysPage.server + "/hang?s=25")
        Thread.sleep(forTimeInterval: 2)
        // The row also says that it is loading.
        XCTAssertEqual(
            ToolbarPath.pageTitle(app), "127.0.0.1, Loading", "the address on its way has the old page's name")
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Slow page", timeout: 40), "the page got no name")
    }

    /// `/trackers` asks for two blocked scripts. Loaded again it still counts 2, and a typed address
    /// on another site, which loads nothing from anywhere, starts from 0.
    @MainActor
    func testBlockedLoadsAreCountedForThePageOnScreen() {
        let app = launch("/trackers")
        // The lists compile in the first seconds after an install; until then nothing is blocked.
        var seen = ""
        for _ in 0..<8 where seen != "2 blocked" {
            Thread.sleep(forTimeInterval: 4)
            seen = blocked(app)
            if seen != "2 blocked" { reload(app) }
        }
        XCTAssertEqual(seen, "2 blocked", "the page's two trackers were not counted")
        reload(app)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(blocked(app), "2 blocked", "the page loaded again counts the loads before it")

        type(app, KeysPage.server.replacingOccurrences(of: "127.0.0.1", with: "localhost") + "/small-targets")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(blocked(app), "0 blocked", "the typed address goes on from the last site's count")
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-AppleLanguages", "(en)",
                "-WBOpenURL", KeysPage.server + page,
            ] + PhoneClient.portArguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        FocusLook.wait(app, "the page after launch", timeout: 15) { $0 == "browser.surface" }
        return app
    }

    /// Opens `address` from the search screen, as a viewer types one.
    @MainActor
    private func type(_ app: XCUIApplication, _ address: String) {
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.select)
        let typing = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        XCTAssertTrue(typing.waitForExistence(timeout: 5), "the search screen did not open")
        typing.typeText(address + "\n")
        FocusLook.wait(app, "the page after a typed address", timeout: 10) { $0 == "browser.surface" }
    }

    /// The page menu's "N blocked", then back to the page.
    @MainActor
    private func blocked(_ app: XCUIApplication) -> String {
        ToolbarPath.raise(app)
        choose(app, "toolbar.pageMenu")
        let row = app.buttons["page.toggleSiteBlocking"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the page menu did not open")
        let value = row.value as? String ?? ""
        XCUIRemote.shared.press(.menu)
        _ = row.waitForNonExistence(timeout: 5)
        XCUIRemote.shared.press(.menu)
        FocusLook.wait(app, "the page after the page menu", timeout: 5) { $0 == "browser.surface" }
        return value
    }

    @MainActor
    private func reload(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        choose(app, "toolbar.reload")
        XCUIRemote.shared.press(.menu)
        FocusLook.wait(app, "the page after Reload", timeout: 5) { $0 == "browser.surface" }
    }

    @MainActor
    private func rows(_ app: XCUIApplication, _ start: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start))
    }

    @MainActor
    private func shoot(_ name: String) {
        let shot = XCTAttachment(image: XCUIScreen.main.screenshot().image)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Moves focus to the element named `identifier` and presses Select on it.
    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen")
        for _ in 0..<12 where !target.hasFocus {
            guard let from = FocusLook.focused(app)?.frame else { break }
            XCUIRemote.shared.press(target.frame.midX > from.midX ? .right : .left)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(identifier)")
        XCUIRemote.shared.press(.select)
    }
}
