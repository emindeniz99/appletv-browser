//
//  PopupWindowTests.swift
//  BrowserUITests
//
//  A page's window has `window.opener` (docs/engine.md, New windows; `PageWindow` in
//  BrowserCore). "Sign in with ..." and payment pages open a window, and the page in it hands the
//  result back with `window.opener.postMessage` and closes itself. Until 2026-12-17 the browser
//  opened every window as a tab that loaded the address itself: `window.open` returned null, the
//  window had no opener, and the sign-in stalled. Each test launches on `/popup-window`, whose
//  Sign in button sits where the pointer starts, presses Select and reads what the pages reported
//  (`/popup-window/state`).
//
//  Needs the test server (`mise run ui:only` starts one; TEST_RUNNER_WB_SERVER overrides the
//  address). Simulator only.
//

import XCTest

nonisolated final class PopupWindowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The sign-in: the window, on another origin as a sign-in provider is, finds its opener and
    /// posts to it; the opener gets the message from the window `window.open` returned. Then the
    /// window's `window.close()` closes its tab (the opener sees `closed`) and the opener's tab is
    /// on screen again.
    @MainActor
    func testASignInWindowAnswersItsOpenerAndCloses() {
        press("other=1")
        assertSignInFinished()
    }

    /// A blank window (`window.open('')`) that the opener sends to the sign-in page afterwards, as
    /// some sign-in libraries do once they know where to go.
    @MainActor
    func testABlankWindowSentOnStillAnswers() {
        press("kind=blank&other=1")
        assertSignInFinished()
    }

    /// The pop-up rules are unchanged for real windows: a window a page opens at load, with no
    /// click, is refused, and with This Site > Pop-ups > Block a click opens none either. These
    /// passed before the change too; they guard the rules the change keeps.
    @MainActor
    func testTheRulesStillRefuseWindows() {
        press("auto=1&other=1", select: false)
        XCTAssertTrue(wait(for: ["opened"]), "the page never asked for its window: \(reports())")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(value("opened", "returned"), "null", "a window without a click opened: \(reports())")
        XCTAssertFalse(kinds().contains("child"), "a window without a click loaded: \(reports())")
        XCUIApplication().terminate()

        press("other=1", popups: "block")
        XCTAssertTrue(wait(for: ["opened"]), "the click never asked for its window: \(reports())")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(value("opened", "returned"), "null", "Block let a window open: \(reports())")
        XCTAssertFalse(kinds().contains("child"), "Block let a window load: \(reports())")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// What a finished sign-in reports, in the order it happens.
    @MainActor
    private func assertSignInFinished() {
        XCTAssertTrue(wait(for: ["opened"]), "Select never opened the window: \(reports())")
        XCTAssertEqual(value("opened", "returned"), "object", "window.open returned null: \(reports())")
        XCTAssertTrue(wait(for: ["child"]), "the window's page never loaded: \(reports())")
        XCTAssertEqual(value("child", "opener"), "object", "the window has no window.opener: \(reports())")
        XCTAssertTrue(wait(for: ["message"]), "the opener got no message: \(reports())")
        XCTAssertEqual(value("message", "data"), "signed-in", "the wrong message: \(reports())")
        XCTAssertEqual(value("message", "fromWindow"), "true", "the message came from elsewhere: \(reports())")
        XCTAssertTrue(wait(for: ["closed"]), "window.close() did not close the window: \(reports())")
        // The opener was hidden behind the window and shows again once it closed.
        XCTAssertTrue(wait(for: ["hidden", "visible"]), "the opener's tab did not come back: \(reports())")
        let order = kinds()
        XCTAssertLessThan(
            order.firstIndex(of: "hidden") ?? .max, order.lastIndex(of: "visible") ?? -1,
            "the opener showed before it was left: \(order)")
    }

    /// Launches on `/popup-window?<query>`, with This Site > Pop-ups for the server's host set to
    /// `popups` when given, and presses Select until the page reports what `window.open` gave (the
    /// first Select after a launch can go to showing the pointer).
    @MainActor
    private func press(_ query: String, popups: String? = nil, select: Bool = true) {
        XCTAssertNotNil(fetchReports(reset: true), "No test server answers at \(server)")
        let app = XCUIApplication()
        var arguments = [
            "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.pointerMode", "pointer",
            "-WBOpenURL", server + "/popup-window?" + query,
        ]
        if let popups {
            let site = URL(string: server)?.host() ?? "127.0.0.1"
            let json = #"{"entries":[{"s":"\#(site)","w":"\#(popups)"}]}"#
            arguments += [
                "-settings.sitePreferences", "<" + json.utf8.map { String(format: "%02x", $0) }.joined() + ">",
            ]
        }
        app.launchArguments = TestLaunch.arguments + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        XCTAssertTrue(wait(for: ["page"], timeout: 15), "the page never loaded: \(reports())")
        Thread.sleep(forTimeInterval: 2)
        guard select else { return }
        for _ in 0..<3 where !kinds().contains("opened") {
            XCUIRemote.shared.press(.select)
            _ = wait(for: ["opened"], timeout: 3)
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

    /// `/popup-window/state`: what the pages reported.
    private func fetchReports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/popup-window/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "popup-window state")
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
