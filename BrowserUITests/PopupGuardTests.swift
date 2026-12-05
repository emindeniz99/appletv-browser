//
//  PopupGuardTests.swift
//  BrowserUITests
//
//  The pop-up guard (docs/engine.md, Pop-ups and tab-unders; `PopupGuard` in BrowserCore). Ad
//  sites rode on the one-window-per-click rule: a press on a video thumbnail let the page open an
//  ad window, or open the real page in a new tab and send the user's own tab to an ad. Each test
//  launches on a `/popup-guard?kind=` page, whose big link (or button) sits where the pointer
//  starts, presses Select and reads what loaded from the test server (`/popup-guard/state`):
//  every page reports `kind=landed&as=<what>` when it loads.
//
//  Needs the test server (`mise run ui:only` starts one; TEST_RUNNER_WB_SERVER overrides the
//  address). Simulator only.
//

import BrowserRemote
import XCTest

nonisolated final class PopupGuardTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The pop-under: the page opens an ad window on a press on the thumbnail link. The window
    /// is refused with the toast, and the link opens in the tab as it would.
    @MainActor
    func testAnAdWindowOnALinkIsRefusedAndTheLinkOpens() {
        press("ad")
        XCTAssertTrue(sawBlockedToast, "no toast for the ad window")
        let landed = waitForLanded(["link"])
        XCTAssertEqual(landed, ["link"], "the link did not open, or the ad did: \(reports())")
    }

    /// The same handler also cancels the link: the browser opens the link itself (the owner was
    /// told "the link opens"), and still no ad.
    @MainActor
    func testACancelledLinkStillOpens() {
        press("ad-cancel")
        let landed = waitForLanded(["link"])
        XCTAssertEqual(landed, ["link"], "the cancelled link did not open, or the ad did: \(reports())")
    }

    /// A window to the link's own address opens: a `target=_blank` link, and a handler that opens
    /// the link's address itself.
    @MainActor
    func testWindowsToTheLinkOpen() {
        press("blank")
        XCTAssertEqual(waitForLanded(["blank"]), ["blank"], "the target=_blank link opened nothing: \(reports())")
        XCUIApplication().terminate()
        press("own")
        XCTAssertEqual(waitForLanded(["own"]), ["own"], "the handler's window to the link did not open: \(reports())")
    }

    /// A click on something that is not a link keeps the old rule: its window opens wherever it
    /// goes (sign-in and share buttons).
    @MainActor
    func testAButtonStillOpensItsWindow() {
        press("button")
        XCTAssertEqual(waitForLanded(["button"]), ["button"], "the button's window did not open: \(reports())")
        let host = landedReports().first { $0["as"] == "button" }?["host"]
        XCTAssertNotEqual(host, URL(string: server)?.host(), "the button's window should go to the other site")
    }

    /// The tab-under: the page opens the link in a new tab and sends its own tab to another site
    /// 300 ms later. The new tab opens; the opener stays where it was.
    @MainActor
    func testATabUnderIsRefused() {
        press("tabunder")
        XCTAssertEqual(waitForLanded(["link"]), ["link"], "the link's window did not open: \(reports())")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(landedReports().contains { $0["as"] == "tabunder" }, "the opener was sent away: \(reports())")
    }

    /// The opener may still move within its own site after the window: only another site is a
    /// tab-under.
    @MainActor
    func testTheOpenerMayMoveWithinItsSite() {
        press("tabunder-same")
        XCTAssertEqual(
            waitForLanded(["link", "moved"]), ["link", "moved"],
            "the link or the same-site move is missing: \(reports())")
    }

    /// This Site > Pop-ups is unchanged. Allow: the ad window opens too, and the tab-under guard
    /// is off. Block: no window, not even the link's own; a link that navigates still does.
    @MainActor
    func testThisSitesAllowAndBlock() {
        press("ad", popups: "allow")
        XCTAssertEqual(
            waitForLanded(["ad", "link"]), ["ad", "link"], "Allow did not let the ad through: \(reports())")
        XCUIApplication().terminate()

        press("tabunder", popups: "allow")
        XCTAssertEqual(
            waitForLanded(["link", "tabunder"]), ["link", "tabunder"],
            "Allow should leave the opener free to move: \(reports())")
        XCUIApplication().terminate()

        press("ad", popups: "block")
        XCTAssertEqual(waitForLanded(["link"]), ["link"], "Block: the link must still open, the ad never: \(reports())")
        XCUIApplication().terminate()

        press("blank", popups: "block")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(landedReports().count, 0, "Block let a window open: \(reports())")
    }

    /// The phone remote's click is a click like Select's: the ad window on the thumbnail is
    /// refused and the link opens.
    @MainActor
    func testThePhonesClickIsGuardedToo() async throws {
        let pairing = RemotePairing.generate()
        press(
            "ad", select: false,
            extra: PhoneClient.portArguments + ["-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)])
        var phone: PhoneClient?
        for _ in 0..<20 where phone == nil {
            phone = await PhoneClient.connect(pairing)
            if phone == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        let client = try XCTUnwrap(phone, "the phone could not connect")
        for _ in 0..<3 where !(reports() ?? []).contains(where: { $0["kind"] == "clicked" }) {
            await client.send(["t": "c"])
            try await Task.sleep(for: .seconds(2))
        }
        XCTAssertEqual(waitForLanded(["link"]), ["link"], "the phone's click let the ad through: \(reports() ?? [])")
        client.close()
    }

    // MARK: Helpers

    /// Whether "Blocked a pop-up" showed while `press` pressed Select.
    private var sawBlockedToast = false

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches on `/popup-guard?kind=<kind>`, with This Site > Pop-ups for the server's host set
    /// to `popups` when given, and presses Select until the page reports the click (the first
    /// Select after a launch can go to showing the pointer).
    @MainActor
    @discardableResult
    private func press(
        _ kind: String, popups: String? = nil, select: Bool = true, extra: [String] = []
    ) -> XCUIApplication {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let app = XCUIApplication()
        var arguments =
            [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.pointerMode", "pointer",
                "-WBOpenURL", server + "/popup-guard?kind=" + kind,
            ] + extra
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
        let deadline = Date().addingTimeInterval(15)
        while !(reports() ?? []).contains(where: { $0["kind"] == "page" }), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
        }
        Thread.sleep(forTimeInterval: 2)
        sawBlockedToast = false
        guard select else { return app }
        for _ in 0..<3 where !(reports() ?? []).contains(where: { $0["kind"] == "clicked" }) {
            XCUIRemote.shared.press(.select)
            // The toast shows for a moment: look for it while waiting for the click's report.
            if app.staticTexts["Blocked a pop-up"].waitForExistence(timeout: 2) { sawBlockedToast = true }
        }
        XCTAssertTrue(
            (reports() ?? []).contains { $0["kind"] == "clicked" }, "Select never clicked the page: \(reports() ?? [])")
        return app
    }

    /// Waits up to 10 s for the pages `expected` to report, then 2 s more for any that should
    /// not, and returns every page that landed, sorted.
    @MainActor
    private func waitForLanded(_ expected: [String]) -> [String] {
        let deadline = Date().addingTimeInterval(10)
        while Set(landedReports().compactMap { $0["as"] }) != Set(expected), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
        }
        Thread.sleep(forTimeInterval: 2)
        return landedReports().compactMap { $0["as"] }.sorted()
    }

    @MainActor
    private func landedReports() -> [[String: String]] {
        (reports() ?? []).filter { $0["kind"] == "landed" }
    }

    /// `/popup-guard/state`: what the pages reported.
    private func reports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/popup-guard/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "popup-guard state")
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
