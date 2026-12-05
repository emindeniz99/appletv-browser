//
//  IdleTabsTests.swift
//  BrowserUITests
//
//  Idle tabs (docs/engine.md, Idle tabs): a tab nobody has looked at for a while gives up its web view
//  and loads its page again when it is shown, but a tab left with its media playing keeps it, so the
//  media plays on from where it was. The limit is five minutes; `-WBIdleTabSeconds 3` makes it three
//  seconds here. What the page did comes from the test server (`/idle-probe` counts its loads in
//  `/test-state`), because nothing of the page shows in the accessibility tree.
//
//  Needs the test server, as FocusTransitions does (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class IdleTabsTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A tab left for longer than the limit loads its page again when it is shown: its web view went.
    @MainActor
    func testAnIdleTabLoadsAgainWhenShown() {
        let probe = UUID().uuidString
        let app = launch(page: "/idle-probe?id=\(probe)")
        XCTAssertEqual(loads(of: probe), 1, "the page did not load once at launch")
        leaveAndComeBack(app, probe: probe)
        XCTAssertEqual(loads(of: probe), 2, "the tab kept its web view past the idle limit")
    }

    /// A tab left with its media playing keeps its web view however long it waits: shown again, the
    /// page has not loaded again.
    @MainActor
    func testATabLeftPlayingKeepsItsWebView() {
        let probe = UUID().uuidString
        let app = launch(page: "/idle-probe?id=\(probe)&audio=1")
        XCTAssertEqual(loads(of: probe), 1, "the page did not load once at launch")
        leaveAndComeBack(app, probe: probe)
        XCTAssertEqual(loads(of: probe), 1, "a tab left with its media playing gave up its web view")
    }

    // MARK: Helpers

    private static let idleSeconds = 3.0

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBIdleTabSeconds",
                String(Int(Self.idleSeconds)),
            ] + PhoneClient.portArguments + ["-WBOpenURL", server + page]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let surface = app.descendants(matching: .any)["browser.surface"].firstMatch
        XCTAssertTrue(surface.waitForExistence(timeout: 10), "no page after launch")
        // The page reports its load, and an autoplaying tone starts.
        Thread.sleep(forTimeInterval: 3)
        return app
    }

    /// Selects the link over the whole page, which opens another probe page in a new tab, waits past the idle
    /// limit and the next check, then goes back: Back on a tab's first page closes it and shows the
    /// tab that opened it. Play/Pause would pause the page's tone before it raised the toolbar, so the
    /// toolbar's New Tab cannot be the way out.
    @MainActor
    private func leaveAndComeBack(_ app: XCUIApplication, probe: String) {
        // The first Select after launch can go to showing the pointer rather than clicking (seen in the
        // simulator, 2026-11-15): press again while no new tab has loaded.
        let opened = probe + "-opened"
        for _ in 0..<3 where loads(of: opened) == nil {
            XCUIRemote.shared.press(.select)
            let deadline = Date().addingTimeInterval(3)
            while loads(of: opened) == nil, Date() < deadline { Thread.sleep(forTimeInterval: 0.5) }
        }
        XCTAssertEqual(loads(of: opened), 1, "Select on the first link opened no new tab")
        // The limit, a check (every second at this limit), and time to spare.
        Thread.sleep(forTimeInterval: Self.idleSeconds + 4)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            app.descendants(matching: .any)["browser.surface"].firstMatch.waitForExistence(timeout: 5),
            "Back did not return to the first tab")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(loads(of: opened), 1, "Back loaded the opened page again instead of closing its tab")
    }

    /// How many times the probe page with `id` has loaded, as the test server counted.
    private func loads(of id: String) -> Int? {
        guard let url = URL(string: server + "/test-state") else { return nil }
        let done = XCTestExpectation(description: "test state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return (box.value?["idle-probe"] as? [String: Any])?[id] as? Int
    }

    /// The answer, written on URLSession's queue and read after the wait.
    nonisolated private final class Box: @unchecked Sendable {
        var value: [String: Any]?
    }
}
