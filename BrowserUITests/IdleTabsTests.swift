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
        leaveAndComeBack(app)
        XCTAssertEqual(loads(of: probe), 2, "the tab kept its web view past the idle limit")
    }

    /// A tab left with its media playing keeps its web view however long it waits: shown again, the
    /// page has not loaded again.
    @MainActor
    func testATabLeftPlayingKeepsItsWebView() {
        let probe = UUID().uuidString
        let app = launch(page: "/idle-probe?id=\(probe)&audio=1")
        XCTAssertEqual(loads(of: probe), 1, "the page did not load once at launch")
        leaveAndComeBack(app)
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
            [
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

    /// Opens a new tab from the toolbar, waits past the idle limit and the next check, then goes back:
    /// Back on the new tab's empty start page closes it and shows the tab used before it.
    @MainActor
    private func leaveAndComeBack(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        let newTab = app.descendants(matching: .any)["toolbar.newTab"].firstMatch
        XCTAssertTrue(newTab.waitForExistence(timeout: 3), "the toolbar has no New Tab")
        for _ in 0..<12 where !newTab.hasFocus {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(newTab.hasFocus, "could not move focus to New Tab")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.descendants(matching: .any)["start.first"].waitForExistence(timeout: 5), "New Tab showed no start page")
        // The limit, a check (every second at this limit), and time to spare.
        Thread.sleep(forTimeInterval: Self.idleSeconds + 4)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            app.descendants(matching: .any)["browser.surface"].firstMatch.waitForExistence(timeout: 5),
            "Back did not return to the first tab")
        Thread.sleep(forTimeInterval: 3)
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
