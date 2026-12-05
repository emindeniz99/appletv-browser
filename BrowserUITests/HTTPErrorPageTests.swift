//
//  HTTPErrorPageTests.swift
//  BrowserUITests
//
//  A main-frame answer with an error status whose page shows nothing gets the error screen with
//  the status (`HTTPErrorPage`, docs/engine.md, The error screen); before, the tab stayed blank and
//  nothing said what happened. A site's own error page, a page a script fills just after load, one
//  that draws only into a canvas, and an empty 200 stay as they are. `/http-error` on the test
//  server serves each kind.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address; `mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class HTTPErrorPageTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// An empty 503 (Content-Length: 0, decided at the load's end), white space only (500) and
    /// markup with nothing in it (502, both after the two looks) each get the screen, with the
    /// status and its name, Reload and Edit Address.
    @MainActor
    func testAnErrorAnswerThatShowsNothingGetsTheScreen() {
        for (kind, status) in [
            ("empty", "Error 503: Service Unavailable"), ("blank", "Error 500: Internal Server Error"),
            ("markup", "Error 502: Bad Gateway"),
        ] {
            let app = launch("/http-error?kind=\(kind)")
            let line = app.staticTexts["error.status"]
            XCTAssertTrue(line.waitForExistence(timeout: 15), "\(kind): no error screen")
            XCTAssertEqual(line.label, status, kind)
            XCTAssertTrue(app.buttons["error.reload"].exists, "\(kind): no Reload")
            XCTAssertTrue(app.buttons["error.editAddress"].exists, "\(kind): no Edit Address")
            XCTAssertTrue(
                app.staticTexts["The Server Answered with an Error"].exists, "\(kind): the screen has another title")
        }
    }

    /// A status the app has no name for shows its number alone.
    @MainActor
    func testAStatusWithoutANameShowsItsNumber() {
        let app = launch("/http-error?kind=empty&status=418")
        let line = app.staticTexts["error.status"]
        XCTAssertTrue(line.waitForExistence(timeout: 15), "no error screen")
        XCTAssertEqual(line.label, "Error 418")
    }

    /// The site's own 404 page, a body a script fills 300 ms after load, a page that draws only
    /// into a canvas, and an empty 200 are the site's pages: none gets the screen, also after both
    /// looks are over.
    @MainActor
    func testAPageThatShowsSomethingStays() {
        for (kind, title) in [("own", "Not found here"), ("late", "Late"), ("canvas", "Canvas"), ("ok-empty", nil)] {
            let app = launch("/http-error?kind=\(kind)")
            if let title {
                XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: title), "\(kind): the page did not open")
            }
            // Past the second look (one second, then another, from the load's end).
            Thread.sleep(forTimeInterval: 5)
            XCTAssertFalse(app.staticTexts["error.status"].exists, "\(kind): the site's page got the error screen")
            XCTAssertFalse(app.buttons["error.reload"].exists, "\(kind): the site's page got the error screen")
        }
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(_ page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-AppleLanguages", "(en)",
                "-WBOpenURL", server + page,
            ]
            + PhoneClient.portArguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }
}
