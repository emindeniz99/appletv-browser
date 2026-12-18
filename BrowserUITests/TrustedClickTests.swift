//
//  TrustedClickTests.swift
//  BrowserUITests
//
//  Settings > Siri Remote > Trusted Clicks (docs/engine.md, Trusted clicks): with it on, the
//  default since 2026-12-17, Select makes WebKit click at the pointer as the user, so the page
//  sees `isTrusted` true; with it off, the script's click stays untrusted. The click rests on private WebKit API, so a tvOS update
//  can make WebKit ignore it without anything failing in the app: this test is what notices.
//  The page reports to the test server (`/trusted-click/state`); its button sits where the
//  pointer starts (`?center=1`).
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address). Simulator only.
//

import XCTest

nonisolated final class TrustedClickTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTrustedClicksReachThePageAsTheUsers() {
        let report = click(trustedClicks: true)
        XCTAssertEqual(report["trusted"], "true", "the click was not trusted: \(report)")
        XCTAssertEqual(report["events"], "pointerdown:T,mousedown:T,mouseup:T,click:T", "\(report)")
        XCTAssertEqual(report["active"], "true", "no user activation: \(report)")
    }

    /// A profile that never touched the setting gets trusted clicks: the owner turned them on by
    /// default on 2026-12-17, after AdGuard Popup Blocker's notice ignored every untrusted click
    /// (docs/bugs/2026-12-17-popup-blocker-notice-ignores-remote.md).
    @MainActor
    func testClicksAreTrustedByDefault() {
        let report = click(trustedClicks: nil)
        XCTAssertEqual(report["trusted"], "true", "the default click was not trusted: \(report)")
    }

    /// Turned off, the script's click: untrusted but with user activation (WebKit runs the script
    /// with a user gesture). A profile that turned it off keeps it off.
    @MainActor
    func testScriptClicksStayUntrustedWithTheSettingOff() {
        let report = click(trustedClicks: false)
        XCTAssertEqual(report["trusted"], "false", "\(report)")
        XCTAssertEqual(report["active"], "true", "\(report)")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches on the page with the setting as given (nil: never set, the default), presses
    /// Select once and returns the page's report of that click.
    @MainActor
    private func click(trustedClicks: Bool?) -> [String: String] {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server); start scripts/test-server.py")
        let app = XCUIApplication()
        // The page's button sits where the pointer starts; smart focus has its own tests.
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.pointerMode", "pointer",
                "-WBOpenURL", server + "/trusted-click?center=1&open=0",
            ] + (trustedClicks.map { ["-settings.trustedClicks", $0 ? "YES" : "NO"] } ?? [])
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let surface = app.descendants(matching: .any)["browser.surface"].firstMatch
        XCTAssertTrue(surface.waitForExistence(timeout: 10), "the page did not show")
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.select)
        let deadline = Date().addingTimeInterval(10)
        repeat {
            if let report = reports()?.first(where: { $0["kind"] == "report" }) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        XCTFail("the page reported no click")
        return [:]
    }

    /// `/trusted-click/state`: what the page reported.
    private func reports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/trusted-click/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "trusted-click state")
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
