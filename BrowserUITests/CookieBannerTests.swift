//
//  CookieBannerTests.swift
//  BrowserUITests
//
//  Answer Cookie Banners on a notice that offers no choice. Some autoconsent rules "reject" such a
//  notice by pressing its only button (OK, close, a lone accept), which acknowledges it and on some
//  sites stores consent (docs/audits/2026-12-04-autoconsent-18.13.0.md, findings 2 and 3). Under
//  Reject, the default, the app disables those rules and the notice stays; under Reject or Dismiss
//  it is pressed. `/cookie-notice` is such a notice, known to the generic `cookie-disclaimer-close`
//  rule, and reports a press of its close button (`/cookie-notice/state`).
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address). Simulator only.
//

import XCTest

nonisolated final class CookieBannerTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The same page in both modes: Reject or Dismiss presses the close button within the page's
    /// 10 s window, which shows the rule finds the notice in that time; Reject leaves it through
    /// the whole window. The "not pressed" side rests on that fixed window, the page's `done`.
    @MainActor
    func testANoticeWithoutAChoiceIsDismissedOnlyWhenAsked() throws {
        let dismiss = try noticeReports(mode: "rejectOrDismiss")
        XCTAssertNotNil(
            dismiss.first { $0["step"] == "clicked" }, "Reject or Dismiss did not press the notice: \(dismiss)")
        XCTAssertEqual(dismiss.last { $0["step"] == "done" }?["display"], "none", "\(dismiss)")

        let reject = try noticeReports(mode: "reject")
        XCTAssertNil(reject.first { $0["step"] == "clicked" }, "Reject pressed the notice's only button: \(reject)")
        XCTAssertEqual(reject.last { $0["step"] == "done" }?["display"], "block", "\(reject)")
    }

    /// Without the launch argument the profile gets the default, which is Reject.
    @MainActor
    func testRejectIsTheDefault() throws {
        let reports = try noticeReports(mode: nil)
        XCTAssertNil(reports.first { $0["step"] == "clicked" }, "the default pressed the notice: \(reports)")
    }

    // MARK: Helpers

    /// Opens `/cookie-notice` with Answer Cookie Banners at `mode` (the default when nil) and
    /// returns its reports once it is done (10 s after its load). Blocking is off: the block lists'
    /// cookie notices list may hide the notice itself, and autoconsent answers only what it sees.
    @MainActor
    private func noticeReports(mode: String?) throws -> [[String: String]] {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.blockAds", "NO",
                "-WBOpenURL", server + "/cookie-notice", "-WBProfile", "default",
            ] + (mode.map { ["-settings.cookieBanners", $0] } ?? [])
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let deadline = Date().addingTimeInterval(60)
        var all: [[String: String]] = []
        repeat {
            all = reports() ?? []
            if all.contains(where: { $0["step"] == "done" }) { break }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        print("cookie-notice \(mode ?? "default"): \(all)")
        XCTAssertNotNil(all.first { $0["step"] == "done" }, "the page never finished: \(all)")
        app.terminate()
        return all
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// `/cookie-notice/state`: what the page reported, oldest first.
    private func reports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/cookie-notice/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "cookie-notice state")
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
