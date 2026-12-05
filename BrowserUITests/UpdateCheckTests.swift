//
//  UpdateCheckTests.swift
//  BrowserUITests
//
//  The update check against the test server's mock of GitHub's `releases/latest`
//  (docs/testing.md, The GitHub mock): a newer release shows the notice once and Settings > About
//  offers it, Skip This Version hides it, an equal version shows nothing, and with Check for
//  Updates off no request leaves the app. The rules themselves are BrowserCore's
//  (`UpdateCheckTests` there); these check that the app sends the request, shows the toast and
//  draws the rows. A release version far above the app's (99.0.0) stays newer whatever the app's
//  own version becomes.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address; scripts/ui/only.sh starts one). Simulator only.
//

import XCTest

nonisolated final class UpdateCheckTests: XCTestCase {
    static let notice = "Version 99.0.0 is out. Settings > About shows how to update."

    override func setUp() {
        continueAfterFailure = false
        XCTAssertNotNil(
            mock("/github/release?reset=1"), "No test server answers at \(server); start scripts/test-server.py")
        XCTAssertNotNil(mock("/github/state?clear=1"))
    }

    override func tearDown() {
        // The next class, or a person's Debug build, must not see the test's release.
        _ = mock("/github/release?reset=1")
    }

    /// A newer release shows the toast at the first launch that sees it, and not at a second
    /// launch the same day, which also sends no request within the 5 minute floor.
    @MainActor
    func testANewerVersionShowsTheNoticeOnce() {
        _ = mock("/github/release?tag=v99.0.0")
        let app = launch(fresh: true)
        XCTAssertTrue(
            app.staticTexts[Self.notice].waitForExistence(timeout: 15), "no update notice for a newer release")
        XCTAssertEqual(requests().count, 1)
        app.terminate()
        let again = launch(fresh: false)
        Thread.sleep(forTimeInterval: 8)
        XCTAssertFalse(again.staticTexts[Self.notice].exists, "the notice showed twice in one day")
        XCTAssertEqual(requests().count, 1, "a second launch within 5 minutes asked GitHub again")
    }

    /// About names the newer version and offers it; Skip This Version takes the offer away, and the
    /// first page's About row goes back to the version.
    @MainActor
    func testAboutShowsTheUpdateAndSkipHidesIt() {
        _ = mock("/github/release?tag=v99.0.0")
        let app = launch(fresh: true)
        XCTAssertTrue(app.staticTexts[Self.notice].waitForExistence(timeout: 15), "no update notice")
        ToolbarPath.openSettings(app)
        openRow(app, "About, Update Available")
        expectRow(app, "Latest Version, 99.0.0")
        openRow(app, "Update Available")
        let skip = app.descendants(matching: .any)["update.skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "the update page did not open")
        moveFocus(app, until: "Skip This Version")
        XCUIRemote.shared.press(.select)
        // Back on About: the version is still named, but no longer offered.
        expectRow(app, "Latest Version, 99.0.0")
        XCTAssertFalse(
            app.descendants(matching: .any)["settings.updateAvailable"].waitForExistence(timeout: 2),
            "Update Available stayed after Skip This Version")
        XCUIRemote.shared.press(.menu)
        let about = NSPredicate(format: "label BEGINSWITH 'About, ' AND NOT (label CONTAINS 'Update Available')")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(about).firstMatch.waitForExistence(timeout: 5),
            "the first page's About row still says Update Available")
    }

    /// The release the app already runs: a request, no notice, About says Up to Date. Check Now
    /// asks again at once, with the stored ETag and the same Accept and API version, as GitHub's
    /// 304 needs.
    @MainActor
    func testAnEqualVersionShowsNothing() {
        let app = launch(fresh: true)
        XCTAssertTrue(waitForRequests(1), "the launch sent no request to the feed")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(
            app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'Settings > About shows how to update.'"))
                .firstMatch.exists, "an equal version showed a notice")
        ToolbarPath.openSettings(app)
        openRow(app, "About, ")
        expectRow(app, "Latest Version, Up to Date")
        moveFocus(app, until: "Check Now")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitForRequests(2), "Check Now sent no request")
        let first = requests()[0]
        let second = requests()[1]
        XCTAssertNil(first["if-none-match"] as? String, "the first request had an ETag to send")
        XCTAssertNotNil(second["if-none-match"] as? String, "Check Now did not send the stored ETag")
        XCTAssertEqual(second["accept"] as? String, "application/vnd.github+json")
        XCTAssertEqual(second["accept"] as? String, first["accept"] as? String)
        XCTAssertEqual(second["api-version"] as? String, "2026-03-10")
        // The app's own agent, not Safari's or CFNetwork's: its name, version and the system
        // (docs/engine.md, User agent).
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let system = "tvOS \(os.majorVersion).\(os.minorVersion)" + (os.patchVersion > 0 ? ".\(os.patchVersion)" : "")
        for request in [first, second] {
            let agent = request["user-agent"] as? String ?? ""
            XCTAssertTrue(
                agent.range(of: #"^[A-Za-z0-9]+/\d+\.\d+\.\d+ \("# + system + #"\)$"#, options: .regularExpression)
                    != nil, "the update check's agent: \(agent)")
        }
    }

    /// Check for Updates off: no request at launch or on a return to the front.
    @MainActor
    func testOffMeansNoRequest() {
        _ = mock("/github/release?tag=v99.0.0")
        let app = launch(fresh: true, arguments: ["-updates.check", "NO"])
        Thread.sleep(forTimeInterval: 6)
        XCUIRemote.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        Thread.sleep(forTimeInterval: 6)
        XCTAssertEqual(requests().count, 0, "a request left with Check for Updates off")
        XCTAssertFalse(app.staticTexts[Self.notice].exists)
        ToolbarPath.openSettings(app)
        openRow(app, "About, ")
        expectRow(app, "Latest Version, Off")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(fresh: Bool, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO",
                "-WBUpdateFeedURL", server + "/repos/example/web-browser/releases/latest",
            ] + (fresh ? ["-WBTestFreshUpdates", "YES"] : []) + PhoneClient.portArguments + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Moves focus down (or up) the Settings list until the row whose label starts with `label` has
    /// it, then selects it. A row's label carries its value after a comma.
    @MainActor
    private func openRow(_ app: XCUIApplication, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        moveFocus(app, until: label, file: file, line: line)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor
    private func moveFocus(
        _ app: XCUIApplication, until label: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true AND label BEGINSWITH %@", label)).firstMatch
        for button in [XCUIRemote.Button.up, .down] {
            for _ in 0..<14 {
                if row.exists { return }
                XCUIRemote.shared.press(button)
                Thread.sleep(forTimeInterval: 0.4)
            }
        }
        if !row.exists { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(row.exists, "no row starting \(label) took focus", file: file, line: line)
    }

    @MainActor
    private func expectRow(_ app: XCUIApplication, _ label: String, file: StaticString = #filePath, line: UInt = #line)
    {
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        if !row.waitForExistence(timeout: 5) { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(row.exists, "no row \(label)", file: file, line: line)
    }

    /// What the mock was asked, oldest first.
    private func requests() -> [[String: Any]] {
        (mock("/github/state")?["requests"] as? [[String: Any]]) ?? []
    }

    private func waitForRequests(_ count: Int, timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if requests().count >= count { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return false
    }

    /// One GET to the test server; its JSON answer.
    private func mock(_ path: String) -> [String: Any]? {
        guard let url = URL(string: server + path) else { return nil }
        let done = XCTestExpectation(description: path)
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        return box.value
    }

    private final class Box: @unchecked Sendable {
        var value: [String: Any]?
    }
}
