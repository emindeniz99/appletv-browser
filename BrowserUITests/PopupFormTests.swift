//
//  PopupFormTests.swift
//  BrowserUITests
//
//  A form that posts into a new window (docs/engine.md, New windows; `PageWindow` in BrowserCore).
//  A payment provider's cart button is such a form: `method=post` with `target=_blank` or a window
//  name. Until 2026-12-17 the browser opened the window as a tab that loaded the form's address
//  itself, so the POST arrived as a GET with no body and the cart stayed empty. Each test launches
//  on `/popup-form`, whose Pay button sits where the pointer starts, presses Select and reads the
//  server log (`/popup-form/state`): the request the window's page came with, and whether that
//  page has `window.opener`, which WebKit gives or withholds by the form's `rel` and target.
//
//  Needs the test server (`mise run ui:only` starts one; TEST_RUNNER_WB_SERVER overrides the
//  address). Simulator only.
//

import XCTest

nonisolated final class PopupFormTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// `target=_blank`, no `rel`: the window gets the POST with its body, and no opener, as
    /// `target=_blank` implies `noopener` for a form as for a link. The referrer still goes.
    @MainActor
    func testAFormPostsItsBodyIntoItsWindow() {
        press("target=_blank")
        let request = assertPosted()
        XCTAssertFalse(request["referer", default: ""].isEmpty, "the POST went without a referrer: \(reports())")
        XCTAssertTrue(wait(for: ["child"]), "the window's page never ran: \(reports())")
        XCTAssertEqual(value("child", "opener"), "null", "target=_blank gave the window an opener: \(reports())")
    }

    /// `rel=opener` asks for the opener back: the window has one and its message reaches the form's
    /// page, as a payment page that reports to the shop does.
    @MainActor
    func testRelOpenerGivesTheWindowItsOpener() {
        press("target=_blank&rel=opener")
        assertPosted()
        assertAnswersItsOpener()
    }

    /// A named target with no such window yet (`target=shop`, as the provider's cart button has)
    /// opens one that keeps its opener: only `_blank` implies `noopener`.
    @MainActor
    func testANamedWindowKeepsItsOpener() {
        press("target=shop")
        assertPosted()
        assertAnswersItsOpener()
    }

    /// `rel=noreferrer`: no opener and no `Referer` header, though the body still arrives.
    @MainActor
    func testRelNoreferrerSendsNeitherOpenerNorReferrer() {
        press("target=_blank&rel=noreferrer")
        let request = assertPosted()
        XCTAssertEqual(request["referer"], "", "rel=noreferrer sent a referrer: \(reports())")
        XCTAssertTrue(wait(for: ["child"]), "the window's page never ran: \(reports())")
        XCTAssertEqual(value("child", "opener"), "null", "rel=noreferrer gave the window an opener: \(reports())")
    }

    /// The pop-up rules decide first, for forms as for `window.open`: a form the page submits at
    /// load, with no click, opens no window and sends nothing. This passed before the change too.
    @MainActor
    func testAFormSubmittedWithoutAClickOpensNothing() {
        press("target=_blank&auto=1", select: false)
        XCTAssertTrue(wait(for: ["submitted"]), "the page never submitted its form: \(reports())")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(kinds().contains("request"), "a form without a click reached its window: \(reports())")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// The window's request was the form's POST, with the form's fields; returns it.
    @discardableResult
    @MainActor
    private func assertPosted() -> [String: String] {
        XCTAssertTrue(wait(for: ["request"]), "Select opened no window: \(reports())")
        let request = reports().first { $0["kind"] == "request" } ?? [:]
        XCTAssertEqual(request["method"], "POST", "the form's POST reached its window as a GET: \(reports())")
        XCTAssertEqual(request["body"], "item=remote-batteries&qty=2", "the POST lost its body: \(reports())")
        return request
    }

    @MainActor
    private func assertAnswersItsOpener() {
        XCTAssertTrue(wait(for: ["child"]), "the window's page never ran: \(reports())")
        XCTAssertEqual(value("child", "opener"), "object", "the window has no window.opener: \(reports())")
        XCTAssertTrue(wait(for: ["message"]), "the form's page got no message: \(reports())")
        XCTAssertEqual(value("message", "data"), "posted", "the wrong message: \(reports())")
    }

    /// Launches on `/popup-form?<query>` and presses Select until the page reports its form
    /// submitted (the first Select after a launch can go to showing the pointer).
    @MainActor
    private func press(_ query: String, select: Bool = true) {
        XCTAssertNotNil(fetchReports(reset: true), "No test server answers at \(server)")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.pointerMode", "pointer",
                "-WBOpenURL", server + "/popup-form?" + query,
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        XCTAssertTrue(wait(for: ["page"], timeout: 15), "the page never loaded: \(reports())")
        Thread.sleep(forTimeInterval: 2)
        guard select else { return }
        for _ in 0..<3 where !kinds().contains("submitted") {
            XCUIRemote.shared.press(.select)
            _ = wait(for: ["submitted"], timeout: 3)
        }
    }

    /// Waits until every kind in `expected` has reported.
    @MainActor
    private func wait(for expected: [String], timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !Set(expected).isSubset(of: kinds()), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
        }
        return Set(expected).isSubset(of: kinds())
    }

    private func kinds() -> [String] { reports().compactMap { $0["kind"] } }

    /// The first report of `kind`'s `key`.
    private func value(_ kind: String, _ key: String) -> String? {
        reports().first { $0["kind"] == kind }?[key]
    }

    private func reports() -> [[String: String]] { fetchReports() ?? [] }

    /// `/popup-form/state`: the window's request and what the pages reported.
    private func fetchReports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/popup-form/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "popup-form state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: String]] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    /// The answer, written on URLSession's queue and read after the wait.
    nonisolated private final class Box: @unchecked Sendable {
        var value: [[String: String]]?
    }
}
