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
    /// Select opens it (its three rows appear); Up, then Raw and Select, show the raw answer.
    @MainActor
    func testJSONOpensFoldedAndTheRemoteOpensARow() {
        let app = launch("/text-view/data.json")
        let first = waitForReport("/text-view/data.json") { $0["mode"] == "tree" }
        XCTAssertEqual(first?["rows"], "4", "the top level is not four rows: \(first ?? [:])")
        XCTAssertEqual(first?["open"], "0", "a row opened by itself: \(first ?? [:])")
        XCTAssertEqual(first?["dim"], "true", "Collapse All is offered with nothing open: \(first ?? [:])")
        XCTAssertEqual(first?["id"], "12345678901234567890", "the ID lost its digits")

        // The highlight goes onto the Tree button once the viewer has drawn the page.
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.select)
        let opened = waitForReport("/text-view/data.json") { $0["open"] == "1" }
        XCTAssertEqual(opened?["rows"], "7", "Select did not open the first row: \(opened ?? [:])")
        XCTAssertNotNil(waitForReport("/text-view/data.json") { $0["dim"] == "false" }, "Collapse All stayed dimmed")

        // Up lands on the button nearest the row, so to the last button, Collapse All, and one back.
        XCUIRemote.shared.press(.up)
        for _ in 0..<3 { XCUIRemote.shared.press(.right) }
        XCUIRemote.shared.press(.left)
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForReport("/text-view/data.json") { $0["mode"] == "raw" }, "the Raw button did not show the answer")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 1))
    }

    /// A small answer opens with every row on screen, and Collapse All, the last button, folds it.
    @MainActor
    func testASmallAnswerOpensFullyAndCollapseAllFoldsIt() {
        let app = launch("/text-view/small.json")
        let opened = waitForReport("/text-view/small.json") { $0["mode"] == "tree" }
        XCTAssertEqual(opened?["rows"], "8", "not every row was drawn: \(opened ?? [:])")
        XCTAssertEqual(opened?["open"], "3", "not every row is open: \(opened ?? [:])")

        Thread.sleep(forTimeInterval: 1)
        for _ in 0..<3 { XCUIRemote.shared.press(.right) }
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            waitForReport("/text-view/small.json") { $0["open"] == "0" }, "Collapse All did not fold the rows")
        // Nothing is left to fold, so it dims, and the highlight stays on it: another Select does
        // nothing, where one on the next button would change the view.
        XCTAssertNotNil(waitForReport("/text-view/small.json") { $0["dim"] == "true" }, "it is not dimmed")
        Thread.sleep(forTimeInterval: 3)
        let ring = app.descendants(matching: .any)["browser.linkRing"].firstMatch
        XCTAssertTrue(ring.exists, "the highlight went with the last fold")
        let shot = XCTAttachment(image: XCUIScreen.main.screenshot().image)
        shot.name = "collapse all, folded"
        shot.lifetime = .keepAlways
        add(shot)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        let after = waitForReport("/text-view/small.json") { _ in true }
        XCTAssertEqual(after?["mode"], "tree", "the second Select changed the view")
        XCTAssertEqual(after?["open"], "0", "the second Select opened a row")
    }

    /// Find on Page in Tree finds a value in a folded list, past the 100 rows a list draws at first,
    /// and opens the way to it, with the ring on it. Before, it said No matches. A second search
    /// does the same and keeps the overlay (docs/bugs/2026-12-23-find-again-loses-the-overlay.md).
    @MainActor
    func testFindOpensTheFoldedRowItLandsOn() {
        let app = launch("/text-view/data.json")
        XCTAssertEqual(waitForReport("/text-view/data.json") { $0["mode"] == "tree" }?["open"], "0")
        ToolbarPath.raise(app)
        choose(app, "toolbar.pageMenu")
        choose(app, "page.find")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Find on Page has no field")
        XCTAssertTrue(ToolbarPath.waitForFocus(on: field, timeout: 5), "the find bar did not focus its field")
        for _ in 0..<3 where !app.keyboards.firstMatch.exists {
            XCUIRemote.shared.press(.select)
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        }
        app.typeText("Item 183\n")
        XCTAssertTrue(app.staticTexts["1 of 1"].waitForExistence(timeout: 10), "the folded match was not found")
        // `items` and its row 183.
        XCTAssertNotNil(
            waitForReport("/text-view/data.json") { $0["open"] == "2" }, "the way to the match did not open")
        assertMatchIsShown(app, clearOf: field, "Item 183")

        // Again, for a row further up: the way opens above what is on screen.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard did not open again")
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "Item 120\n")
        XCTAssertNotNil(waitForReport("/text-view/data.json") { $0["open"] == "3" }, "row 120 did not open")
        assertMatchIsShown(app, clearOf: field, "Item 120")

        // Closing the bar goes to the match: the highlight is on its row, not at the top of the screen,
        // and the focus is on the page, not on the toolbar button Find was opened from.
        let match = app.descendants(matching: .any)["find.match"].firstMatch.frame
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "Menu did not close the find bar")
        FocusLook.wait(app, "the page after Find", timeout: 5) { $0 == KeysPage.surface }
        let ring = app.descendants(matching: .any)["browser.linkRing"].firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "no highlight on the page after Find")
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(image: XCUIScreen.main.screenshot().image)
        shot.name = "after find"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(ring.label.contains("item 120"), "the highlight is on another row: \(ring.label)")
        XCTAssertTrue(ring.frame.intersects(match), "the highlight is at \(ring.frame), the match at \(match)")
    }

    /// The ring is on the match, in the part of the screen the toolbar and the find bar leave free,
    /// and WebKit's overlay dims the rest of the page.
    @MainActor
    private func assertMatchIsShown(_ app: XCUIApplication, clearOf field: XCUIElement, _ words: String) {
        if app.keyboards.firstMatch.exists {
            XCUIRemote.shared.press(.menu)
            _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)
        }
        let ring = app.descendants(matching: .any)["find.match"].firstMatch
        // The page is as tall as its rows only once WebKit has drawn them; a scroll before that
        // stopped at its old end, with the match and its ring off the screen.
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "\(words): no ring on the match")
        Thread.sleep(forTimeInterval: 1.5)
        let image = XCUIScreen.main.screenshot().image
        let shot = XCTAttachment(image: image)
        shot.name = "find \(words)"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertGreaterThan(ring.frame.minY, 150, "\(words): the match is under the toolbar: \(ring.frame)")
        XCTAssertLessThan(ring.frame.maxY, field.frame.minY, "\(words): the find bar covers it: \(ring.frame)")
        // The rows' triangles are white (255) without the overlay.
        let brightest = ScreenLook.brightest(in: CGRect(x: 100, y: 400, width: 80, height: 200), of: image)
        XCTAssertGreaterThan(brightest, 100, "\(words): no rows where the test looks")
        XCTAssertLessThan(brightest, 235, "\(words): the overlay does not dim the page")
    }

    /// Settings > Reading > Format JSON and Text, off: the answer stays the text WebKit draws.
    @MainActor
    func testTheSettingOffLeavesTheAnswerAsSent() {
        for page in ["/text-view/small.json", "/text-view/notes.txt"] {
            _ = launch(page, extra: ["-settings.textViewer", "NO"])
            XCTAssertNotNil(waitForReport(page) { _ in true })
            Thread.sleep(forTimeInterval: 2)
            XCTAssertEqual(waitForReport(page) { _ in true }?["on"], "false", "\(page): the viewer still ran")
        }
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
        dim:!!document.querySelector(".jv-collapse:disabled"),\
        note:!!document.querySelector(".jv-note"),id:n?n.textContent:"",\
        mono:c?/mono|menlo|courier/i.test(c.fontFamily):"",wrap:c?c.whiteSpace:"",\
        pressed:t?getComputedStyle(t).backgroundColor:""};\
        fetch("/text-view/report?"+new URLSearchParams(q));}setInterval(s,300);s();return "reporting";})()
        """

    @MainActor
    private func launch(_ page: String, extra: [String] = []) -> XCUIApplication {
        // The last test's page would otherwise report once more after the reset.
        let app = XCUIApplication()
        app.terminate()
        XCTAssertNotNil(
            KeysPage.state(reset: true),
            "No test server answers at \(KeysPage.server); start scripts/test-server.py (docs/testing.md)")
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-AppleLanguages", "(en)",
                "-WBOpenURL", KeysPage.server + page, "-WBPageProbe", Self.probe,
            ]
            + PhoneClient.portArguments + extra
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Moves focus to the element named `identifier` and presses Select on it.
    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen")
        for _ in 0..<24 where !target.hasFocus {
            guard let from = FocusLook.focused(app)?.frame else { break }
            let to = target.frame
            let button: XCUIRemote.Button =
                to.minY >= from.maxY - 4 ? .down : to.maxY <= from.minY + 4 ? .up : to.midX > from.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(identifier)")
        XCUIRemote.shared.press(.select)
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
