//
//  FirstPageZoomTests.swift
//  BrowserUITests
//
//  A new web view's first page is parsed at the page zoom (docs/engine.md, Page zoom). At the
//  175% default the 1,920-point screen is 1,097 CSS pixels wide, and a page's scripts must read
//  that width while the page is still loading: many sites choose their layout once, from
//  `innerWidth` or a media query, as they start. Before 2026-12-18 the zoom went on at the first
//  commit, too late for the first document of a new web view (at launch, in a new tab, in a
//  restored tab), whose scripts read 1,920 and whose first frames could show a 980-pixel layout
//  before it reflowed (docs/bugs/2026-12-18-first-page-parsed-at-100.md). `/small-targets` (row 53
//  of docs/test-pages.md) reports `innerWidth` from a script in its body, as it is parsed.
//

import XCTest

nonisolated final class FirstPageZoomTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// At launch the page opens in a new web view, and after a relaunch the restored tab loads it
    /// in another one: both times its script reads the 175% width, never the screen's 1,920.
    @MainActor
    func testANewWebViewsFirstPageIsParsedAtTheDefaultZoom() {
        let first = launch(["-WBOpenURL", KeysPage.server + "/small-targets"])
        XCTAssertEqual(parsedWidth(), "1097", "the page opened at launch was parsed at another width")
        // To the background, so the session is saved, then ended.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        first.terminate()

        let restored = launch([])
        XCTAssertEqual(parsedWidth(), "1097", "the restored tab's page was parsed at another width")
        restored.terminate()
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        XCTAssertNotNil(
            KeysPage.state(reset: true),
            "No test server answers at \(KeysPage.server); start scripts/test-server.py (docs/testing.md)")
        let app = XCUIApplication()
        // Default Page Zoom stays at its default, 175%: no launch argument sets it.
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "YES"] + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// The width the page's script read as it was parsed, nil when the page never reported.
    private func parsedWidth() -> String? {
        let deadline = Date().addingTimeInterval(15)
        repeat {
            let state = KeysPage.state()?["small-targets"] as? [String: Any] ?? [:]
            if let width = state["w"] as? String { return width }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        return nil
    }
}
