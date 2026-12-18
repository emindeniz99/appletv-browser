//
//  SiteRulesTests.swift
//  BrowserUITests
//
//  Allowed Websites Only (C36) and Third-Party Requests (C26), docs/privacy.md. With only
//  127.0.0.1 on the list a page there opens, and a link to the server's other name (localhost,
//  another site) gets the browser's own "This Website Isn't Allowed" screen without the page ever
//  reaching the server. With Third-Party Requests on Block for 127.0.0.1, `/third-party`'s
//  picture, script, fetch and playlist from localhost are all stopped; on Block, Allow Video the
//  playlist goes through and the rest stays blocked.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address; `mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class SiteRulesTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Allowed Websites Only (C36)

    /// A listed site opens; a link to one not on the list shows the blocked screen, with Go Back
    /// and Edit Address and no Reload, and the server never sees the request.
    @MainActor
    func testAListedSiteOpensAndAnUnlistedOneShowsTheBlockedScreen() {
        resetState()
        let app = launch(
            "/allowed-sites",
            arguments: ["-settings.allowedSitesOnly", "YES", "-settings.allowedSites", "(\"127.0.0.1\")"])
        XCTAssertEqual(
            waitForReport("allowed-sites") { $0["home"] == "1" }?["home"], "1", "the listed site did not open")
        resetState()
        let reason = app.staticTexts["error.reason"].firstMatch
        for _ in 0..<5 where !reason.exists {
            XCUIRemote.shared.press(.select)
            _ = reason.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(reason.exists, "no blocked screen")
        XCTAssertTrue(app.staticTexts["This Website Isn't Allowed"].exists, "the screen has another title")
        XCTAssertTrue(app.buttons["error.goBack"].exists, "no Go Back")
        XCTAssertTrue(app.buttons["error.editAddress"].exists, "no Edit Address")
        XCTAssertFalse(app.buttons["error.reload"].exists, "Reload would only be refused again")
        XCTAssertFalse(app.buttons["error.allowSite"].exists, "Allow This Website would skip the profile's PIN")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertNil(state()?["allowed-sites"], "the page outside the list loaded")
        app.terminate()
    }

    /// With the switch off the same link opens: the list alone changes nothing.
    @MainActor
    func testTheListAloneChangesNothing() {
        resetState()
        let app = launch(
            "/allowed-sites",
            arguments: ["-settings.allowedSitesOnly", "NO", "-settings.allowedSites", "(\"127.0.0.1\")"])
        XCTAssertNotNil(waitForReport("allowed-sites") { $0["home"] == "1" }, "the page did not open")
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(
            waitForReport("allowed-sites") { $0["landed"] == "1" }?["landed"], "1", "the other site did not open")
        app.terminate()
    }

    // MARK: Third-Party Requests (C26)

    /// Block for 127.0.0.1 stops the picture, the script, the fetch and the playlist from localhost.
    @MainActor
    func testBlockStopsEveryLoadFromAnotherSite() {
        resetState()
        let app = launch("/third-party", arguments: sitePreferences(#"{"entries":[{"s":"127.0.0.1","tp":"block"}]}"#))
        let report = waitForReport("third-party", timeout: 20) { _ in true }
        XCTAssertEqual(report?["img"], "blocked", "picture: \(report ?? [:])")
        XCTAssertEqual(report?["script"], "blocked", "script: \(report ?? [:])")
        XCTAssertEqual(report?["fetch"], "blocked", "fetch: \(report ?? [:])")
        XCTAssertEqual(report?["stream"], "blocked", "playlist: \(report ?? [:])")
        app.terminate()
    }

    /// Block, Allow Video lets the playlist through and still stops the rest; a host on the
    /// site's list (here localhost itself) opens everything again.
    @MainActor
    func testTheVideoPresetLetsStreamsThroughAndAnAllowedHostLetsAllThrough() {
        resetState()
        var app = launch("/third-party", arguments: sitePreferences(#"{"entries":[{"s":"127.0.0.1","tp":"video"}]}"#))
        var report = waitForReport("third-party", timeout: 20) { _ in true }
        XCTAssertEqual(report?["stream"], "ok", "playlist: \(report ?? [:])")
        XCTAssertEqual(report?["img"], "blocked", "picture: \(report ?? [:])")
        XCTAssertEqual(report?["script"], "blocked", "script: \(report ?? [:])")
        app.terminate()
        resetState()
        app = launch(
            "/third-party",
            arguments: sitePreferences(#"{"entries":[{"s":"127.0.0.1","tp":"block","ah":["localhost"]}]}"#))
        report = waitForReport("third-party", timeout: 20) { _ in true }
        XCTAssertEqual(report, ["fetch": "ok", "img": "ok", "script": "ok", "stream": "ok"], "allowed host")
        app.terminate()
    }

    /// Without a choice for the site nothing is blocked (the switch is off by default).
    @MainActor
    func testOffByDefault() {
        resetState()
        let app = launch("/third-party")
        let report = waitForReport("third-party", timeout: 20) { _ in true }
        XCTAssertEqual(report?["img"], "ok", "\(report ?? [:])")
        XCTAssertEqual(report?["script"], "ok", "\(report ?? [:])")
        XCTAssertEqual(report?["fetch"], "ok", "\(report ?? [:])")
        app.terminate()
    }

    // MARK: Helpers

    private func sitePreferences(_ json: String) -> [String] {
        ["-settings.sitePreferences", "<" + json.utf8.map { String(format: "%02x", $0) }.joined() + ">"]
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(_ page: String, arguments: [String] = []) -> XCUIApplication {
        XCTAssertNotNil(state(), "No test server answers at \(server); start scripts/test-server.py (docs/testing.md)")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-AppleLanguages", "(en)",
                "-settings.pointerMode", "pointer", "-WBOpenURL", server + page,
            ]
            + PhoneClient.portArguments + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    private func state(reset: Bool = false) -> [String: Any]? {
        guard let url = URL(string: server + "/test-state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "test state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    nonisolated private final class Box: @unchecked Sendable {
        var value: [String: Any]?
    }

    private func resetState() { _ = state(reset: true) }

    private func waitForReport(
        _ name: String, timeout: TimeInterval = 10, _ accepts: ([String: String]) -> Bool
    ) -> [String: String]? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let report = (state()?[name] as? [String: Any])?.compactMapValues({ $0 as? String }), accepts(report) {
                return report
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }
}

extension ProfileTests {
    /// Allowed Websites Only (C36) is how a parent fences a child's profile, so the owner's PIN
    /// guards it even when the child's profile has a PIN of its own: turning it off refuses the
    /// child's PIN and takes the owner's, and the pad names the owner's profile. With the
    /// profile's own PIN first, a child who knew it could take the fence down.
    @MainActor
    func testAllowedWebsitesAsksForTheOwnersPINOverTheProfilesOwn() {
        // A launch first: the first launch after an install deletes the Keychain items of profiles.
        launch(profile: "default").terminate()
        launch(profile: "default", arguments: ["-WBProfilePIN", "2468"]).terminate()
        addTeardownBlock { @MainActor in
            self.launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
            self.launch(profile: "default", arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        let app = launch(
            profile: Self.beta, page: "/find",
            arguments: [
                "-WBProfilePIN", "1357", "-settings.allowedSitesOnly", "YES", "-settings.allowedSites",
                "(\"127.0.0.1\")",
            ])
        expectFocus(app, on: Self.surface, "the child's page", timeout: 15)
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Privacy")
        let onSwitch = NSPredicate(format: "hasFocus == true AND label == 'Allowed Websites Only'")
        XCTAssertTrue(pressDown(app, until: onSwitch, presses: 40), "Privacy has no Allowed Websites Only")
        // The footer names the owner too ("asks for the PIN of …, the owner profile"), but tvOS
        // leaves this footer's text out of the accessibility tree; the pad's prompt is checked.
        XCUIRemote.shared.press(.select)
        let prompt = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Enter the PIN for'")).firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5), "turning it off asked for no PIN")
        XCTAssertFalse(prompt.label.contains(Self.beta), "the pad asks for the child's own PIN: \(prompt.label)")
        typePIN(app, "1357")
        XCTAssertTrue(
            app.descendants(matching: .any)["pin.message"].waitForExistence(timeout: 5),
            "the child's own PIN took the fence down")
        typePIN(app, "2468")
        let fence = app.switches["settings.allowedSitesOnly"]
        XCTAssertTrue(fence.waitForExistence(timeout: 5), "the pad did not go back to Privacy")
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: fence)],
                timeout: 5) == .completed, "the owner's PIN did not turn Allowed Websites Only off")
        app.terminate()
    }
}
