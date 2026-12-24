//
//  PageMenuUITests.swift
//  BrowserUITests
//
//  The page menu on a page that advertises a feed (`/feed-site`), whose row, Latest from This Site,
//  comes first. A button whose press leaves it nothing to do must keep the focus: taken away, it went
//  to that first row, and a second Select opened the feed in place of the page
//  (docs/bugs/2026-12-23-zoom-reset-moves-focus-to-the-feed-row.md). And with that row the menu ran
//  to the bottom of the screen, past the safe area.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class PageMenuUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Select on the level resets the zoom and keeps the focus there, now with nothing to do: a second
    /// Select changes nothing. Once the focus has left it, the level is a label again.
    @MainActor
    func testResettingTheZoomKeepsTheFocusOnTheLevel() {
        for language in ["en", "tr"] {
            let app = launch(["-AppleLanguages", "(\(language))"])
            openPageMenu(app)
            press(app, .select)
            let level = app.descendants(matching: .any)["page.zoomReset"].firstMatch
            press(app, .left)
            expectFocus(app, on: "page.zoomReset", "the level beside Larger")
            // Its second line is dark on the platter, not white on white.
            shoot("zoom of this site \(language)")
            let own = level.value as? String ?? ""
            press(app, .select)
            shoot("zoom reset \(language)")
            let reset = level.value as? String ?? ""
            XCTAssertNotEqual(own, reset, "\(language): Select did not reset the zoom")
            expectFocus(app, on: "page.zoomReset", "the level after the reset")
            press(app, .select)
            expectFocus(app, on: "page.zoomReset", "the level after a second Select")
            XCTAssertEqual(level.value as? String, reset, "\(language): the second Select did something")
            press(app, .right)
            expectFocus(app, on: "page.zoomIn", "Larger beside the level")
            press(app, .left)
            expectFocus(app, on: "page.zoomOut", "Smaller, past a level with nothing to reset")
            app.terminate()
        }
    }

    /// Larger, pressed up to the largest zoom, and Smaller to the smallest, keep the focus. The menu
    /// then opens again on a button that does something.
    @MainActor
    func testTheLastZoomStepKeepsTheFocus() {
        for (button, other) in [("page.zoomIn", "page.zoomOut"), ("page.zoomOut", "page.zoomIn")] {
            let app = launch([])
            openPageMenu(app)
            if button == "page.zoomOut" {
                press(app, .left)
                expectFocus(app, on: button, "Smaller, past a level that is Default")
            }
            // Every step there is, and one more for the step that is not.
            let level = app.descendants(matching: .any)["page.zoomReset"].firstMatch
            var last = ""
            for _ in 0..<16 where last != level.value as? String {
                last = level.value as? String ?? ""
                press(app, .select)
            }
            XCTAssertEqual(level.value as? String, last, "the zoom still moves after 16 steps")
            shoot("the last step \(button.dropFirst(5))")
            expectFocus(app, on: button, "\(button) with no step left")
            XCUIRemote.shared.press(.menu)
            openPageMenu(app, focus: other)
            // The zoom is kept for the test server's host: reset it, so the other tests load at Default.
            press(app, button == "page.zoomIn" ? .right : .left)
            expectFocus(app, on: "page.zoomReset", "the level")
            press(app, .select)
            app.terminate()
        }
    }

    /// Latest from This Site opens the feed in Reader over a page with no article. Hide Reader then
    /// leaves the Reader row dimmed, and the focus stays on it.
    @MainActor
    func testHideReaderOverAPageWithoutAnArticleKeepsTheFocus() {
        let app = launch([])
        openPageMenu(app)
        let feed = app.buttons["page.offer.showFeed"].firstMatch
        XCTAssertTrue(feed.waitForExistence(timeout: 5), "no Latest from This Site")
        press(app, .up)
        expectFocus(app, on: "page.offer.showFeed", "the feed's row above Zoom")
        press(app, .select)
        Thread.sleep(forTimeInterval: 2)
        openPageMenu(app)
        press(app, .down)
        expectFocus(app, on: "page.reader", "the Reader row")
        press(app, .select)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(app.buttons["page.reader"].label, "Show Reader", "Hide Reader did not leave the feed")
        shoot("reader row with nothing to do")
        expectFocus(app, on: "page.reader", "the Reader row after Hide Reader")
    }

    /// With the feed's row the menu ends at the safe area, and its last row is a scroll away.
    @MainActor
    func testTheMenuEndsInsideTheSafeArea() {
        for language in ["en", "tr"] {
            let app = launch(["-AppleLanguages", "(\(language))"])
            openPageMenu(app)
            XCTAssertTrue(app.buttons["page.offer.showFeed"].waitForExistence(timeout: 5), "no Latest from This Site")
            Thread.sleep(forTimeInterval: 1)
            shoot("menu with a feed \(language)")
            // The platter's own margin, 12 points, lies under the last row, inside the safe area.
            expectFocusedRowsInside(app)
            let last = app.buttons["page.siteSettings"].firstMatch
            for _ in 0..<14 where !last.hasFocus { press(app, .down) }
            expectFocus(app, on: "page.siteSettings", "Website Settings, the last row")
            shoot("menu scrolled to its end \(language)")
            XCTAssertLessThanOrEqual(last.frame.maxY, 1010, "\(language): the last row is past the safe area")
            for _ in 0..<16 where !app.buttons["page.offer.showFeed"].hasFocus { press(app, .up) }
            expectFocus(app, on: "page.offer.showFeed", "the feed's row, back at the top")
            shoot("menu back at its top \(language)")
            app.terminate()
        }
    }

    // MARK: Helpers

    /// The glass is seen by no query, so this reads the screen: under the safe area, in the middle of
    /// the menu, there is the page's white and not the menu.
    @MainActor
    private func expectFocusedRowsInside(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let middle = app.buttons["page.reader"].firstMatch.frame.midX
        let under = ScreenLook.brightest(
            in: CGRect(x: middle - 40, y: 1040, width: 80, height: 20), of: XCUIScreen.main.screenshot().image)
        XCTAssertGreaterThan(under, 235, "the menu runs past the safe area", file: file, line: line)
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-AppleLanguages", "(en)"] + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.darkPages", "off",
                "-WBOpenURL", KeysPage.server + "/feed-site",
            ] + PhoneClient.portArguments + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        FocusLook.wait(app, "the page after launch", timeout: 15) { $0 == "browser.surface" }
        Thread.sleep(forTimeInterval: 2)
        return app
    }

    /// The page menu, with focus on Zoom's larger, or on `focus`.
    @MainActor
    private func openPageMenu(_ app: XCUIApplication, focus: String = "page.zoomIn") {
        ToolbarPath.raise(app)
        let button = app.descendants(matching: .any)["toolbar.pageMenu"].firstMatch
        for _ in 0..<6 where !button.hasFocus {
            press(app, button.frame.midX < (FocusLook.focused(app)?.frame.midX ?? 0) ? .left : .right)
        }
        press(app, .select)
        expectFocus(app, on: focus, "the page menu as it opens")
    }

    @MainActor
    private func press(_ app: XCUIApplication, _ button: XCUIRemote.Button) {
        XCUIRemote.shared.press(button)
        Thread.sleep(forTimeInterval: 0.5)
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        FocusLook.wait(app, what, timeout: 4, file: file, line: line) { $0 == identifier }
    }

    @MainActor
    private func shoot(_ name: String) {
        let shot = XCTAttachment(image: XCUIScreen.main.screenshot().image)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
