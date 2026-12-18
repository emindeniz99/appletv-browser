//
//  TextViewerTests.swift
//  BrowserUITests
//
//  JSON and plain text answers (`TextViewer`, docs/engine.md, JSON and text). Before the viewer a
//  JSON answer was one block of raw text on the TV; now it opens as a folded tree whose rows the
//  remote walks and opens, with Tree, Pretty and Raw, and plain text wraps at a readable size. An
//  HTML page whose text is JSON stays as it is. The test server's `/text-view/` answers run no
//  script of their own, so `-WBPageProbe` reports what each page shows to `/test-state`
//  ("text-view"): nothing of a page reaches the accessibility tree.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address; `mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class TextViewerTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The JSON opens folded: its four top-level rows, none open, the Tree button pressed, and the
    /// ID past 2^53 with its own digits. Down from the buttons reaches the first folded row and
    /// Select opens it (its three rows appear); Up, Right twice and Select show the raw answer.
    @MainActor
    func testJSONOpensFoldedAndTheRemoteOpensARow() {
        let app = launch("/text-view/data.json")
        let first = waitForReport("/text-view/data.json") { $0["mode"] == "tree" }
        XCTAssertEqual(first?["rows"], "4", "the top level is not four rows: \(first ?? [:])")
        XCTAssertEqual(first?["open"], "0", "a row opened by itself: \(first ?? [:])")
        XCTAssertEqual(first?["id"], "12345678901234567890", "the ID lost its digits")

        // The highlight goes onto the Tree button once the viewer has drawn the page.
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.select)
        let opened = waitForReport("/text-view/data.json") { $0["open"] == "1" }
        XCTAssertEqual(opened?["rows"], "7", "Select did not open the first row: \(opened ?? [:])")

        XCUIRemote.shared.press(.up)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForReport("/text-view/data.json") { $0["mode"] == "raw" }, "the Raw button did not show the answer")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 1))
    }

    /// An API's `Content-Security-Policy: default-src 'none'` refuses page styles; the viewer's
    /// look is a user style sheet, so the pressed button still has its colour.
    @MainActor
    func testTheLookSurvivesAStrictContentSecurityPolicy() {
        _ = launch("/text-view/csp.json")
        let report = waitForReport("/text-view/csp.json") { $0["mode"] == "tree" }
        XCTAssertEqual(report?["pressed"], "rgb(10, 100, 214)", "the viewer's style sheet did not apply")
    }

    /// `+json` types and a `.json` file sent as text/plain open as trees too.
    @MainActor
    func testOtherJSONAnswersOpenAsTrees() {
        for page in ["/text-view/problem.json", "/text-view/plain.json"] {
            _ = launch(page)
            XCTAssertNotNil(waitForReport(page) { $0["mode"] == "tree" }, "\(page) did not open as a tree")
        }
    }

    /// Broken JSON and an answer past the 10 MB cap stay text, wrapped, with a note saying why;
    /// the 20 MB answer must not stop the app.
    @MainActor
    func testBrokenAndHugeJSONShowAsTextWithANote() {
        for page in ["/text-view/broken.json", "/text-view/large.json"] {
            let app = launch(page)
            let report = waitForReport(page, timeout: 60) { $0["on"] == "true" }
            XCTAssertEqual(report?["note"], "true", "\(page): no note")
            // The server drops an empty value from the report.
            XCTAssertNil(report?["mode"], "\(page): a tree was drawn")
            XCTAssertEqual(report?["wrap"], "pre-wrap", "\(page): the text does not wrap")
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 1), "\(page): the app stopped")
        }
    }

    /// Prose loses monospace and a log keeps it; both wrap. An HTML page whose text is JSON is
    /// the site's page and is not touched.
    @MainActor
    func testPlainTextWrapsAndHTMLStays() {
        _ = launch("/text-view/notes.txt")
        let prose = waitForReport("/text-view/notes.txt") { $0["on"] == "true" }
        XCTAssertEqual(prose?["mono"], "false", "prose kept monospace")
        XCTAssertEqual(prose?["wrap"], "pre-wrap")

        _ = launch("/text-view/server.log")
        let log = waitForReport("/text-view/server.log") { $0["on"] == "true" }
        XCTAssertEqual(log?["mono"], "true", "the log lost monospace")

        _ = launch("/text-view/page.html")
        let page = waitForReport("/text-view/page.html") { _ in true }
        Thread.sleep(forTimeInterval: 2)
        let later = waitForReport("/text-view/page.html") { _ in true }
        XCTAssertEqual(page?["on"], "false", "the viewer rewrote an HTML page")
        XCTAssertEqual(later?["on"], "false", "the viewer rewrote an HTML page")
    }

    // MARK: Helpers

    /// What the page shows, every 300 ms: the mode, the top tree's rows and open rows, a note,
    /// the first number leaf, the raw text's font and wrapping, and the pressed button's colour.
    /// Double quotes only: XCUIApplication drops single quotes from launch arguments.
    private static let probe = """
        (function(){var r=document.documentElement;function s(){var b=document.body;\
        var p=b&&b.querySelector("pre:not(.jv-pretty)");var c=p?getComputedStyle(p):null;\
        var t=b&&b.querySelector(".jv-mode[aria-pressed=true]");var n=document.querySelector(".jv-number");\
        var q={page:location.pathname,mode:r.getAttribute("data-jv-mode")||"",on:r.classList.contains("jv-on"),\
        open:document.querySelectorAll("details[open]").length,\
        rows:document.querySelectorAll(".jv-tree summary,.jv-tree .jv-leaf").length,\
        note:!!document.querySelector(".jv-note"),id:n?n.textContent:"",\
        mono:c?/mono|menlo|courier/i.test(c.fontFamily):"",wrap:c?c.whiteSpace:"",\
        pressed:t?getComputedStyle(t).backgroundColor:""};\
        fetch("/text-view/report?"+new URLSearchParams(q));}setInterval(s,300);s();return "reporting";})()
        """

    @MainActor
    private func launch(_ page: String) -> XCUIApplication {
        XCTAssertNotNil(
            KeysPage.state(reset: true),
            "No test server answers at \(KeysPage.server); start scripts/test-server.py (docs/testing.md)")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-AppleLanguages", "(en)",
                "-WBOpenURL", KeysPage.server + page, "-WBPageProbe", Self.probe,
            ]
            + PhoneClient.portArguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// The page's latest report once `page` sent one that `matches`, nil after `timeout` seconds.
    private func waitForReport(
        _ page: String, timeout: TimeInterval = 20, _ matches: ([String: String]) -> Bool
    ) -> [String: String]? {
        let deadline = Date().addingTimeInterval(timeout)
        var last: [String: String]?
        while Date() < deadline {
            let report = (KeysPage.state()?["text-view"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
            if report["page"] == page {
                last = report
                if matches(report) { return report }
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTFail("\(page): no matching report in \(Int(timeout)) s; last: \(last ?? [:])")
        return nil
    }
}
