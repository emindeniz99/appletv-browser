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
//  The same probe checks the four live engines (docs/engine.md, Web view): a tab left playing keeps
//  its web view past them too, and the tab shown after a relaunch is the most recently used one, so
//  Back on a new tab returns to it.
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

    /// A tab whose page opened a window (`window.open`) keeps its web view while the window is open,
    /// however long that takes: a sign-in or payment window hands back to the page waiting in it.
    /// Back on the window's first page closes it and shows the opener, which has not loaded again.
    /// The idle test above opens its tab from a `target=_blank` link, which is no such window.
    @MainActor
    func testTheOpenerOfAnOpenWindowKeepsItsWebView() {
        let probe = UUID().uuidString
        let app = launch(page: "/idle-probe?id=\(probe)&window=1")
        XCTAssertEqual(loads(of: probe), 1, "the page did not load once at launch")
        leaveAndComeBack(app, probe: probe)
        XCTAssertEqual(loads(of: probe), 1, "the opener of an open window gave up its web view")
    }

    /// A tab left with its media playing keeps its web view past the four live engines, as past the
    /// idle limit: four tabs opened after it push it fifth in the order of use, and shown again its
    /// page has not loaded again, so the media plays on from where it was
    /// (docs/bugs/2026-12-07-engine-cap-drops-kept-tabs.md).
    @MainActor
    func testATabLeftPlayingKeepsItsWebViewPastTheFourEngines() {
        // Short, so four "-opened" fit the probe's 60 characters.
        let probe = String(UUID().uuidString.prefix(8))
        let app = launch(page: "/idle-probe?id=\(probe)&audio=1", idleSeconds: nil)
        XCTAssertEqual(loads(of: probe), 1, "the page did not load once at launch")
        var id = probe
        for _ in 0..<4 { id = openLinkedTab(from: id) }
        // Back on each opened tab's first page closes it and shows the tab that opened it.
        for _ in 0..<4 {
            XCUIRemote.shared.press(.menu)
            Thread.sleep(forTimeInterval: 2)
        }
        XCTAssertTrue(
            app.descendants(matching: .any)["browser.surface"].firstMatch.waitForExistence(timeout: 5),
            "Back did not return to the first tab")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(loads(of: probe), 1, "the four-engine cap took the web view of a tab left playing")
    }

    /// After a relaunch, the tab on screen is the most recently used one: a New Tab opened from the
    /// sidebar, closed with Back on its start page, shows it again, not the tab beside the new one
    /// in the list (docs/bugs/2026-12-07-launch-tab-not-recently-used.md).
    @MainActor
    func testBackOnANewTabAfterARelaunchShowsTheTabThatWasShown() {
        let probe = String(UUID().uuidString.prefix(8))
        let first = launch(page: "/idle-probe?id=\(probe)", idleSeconds: nil)
        // Three tabs, the second one shown: a, b (shown), c.
        let b = openLinkedTab(from: probe)
        let c = openLinkedTab(from: b)
        ToolbarPath.openSidebar(first)
        ToolbarPath.chooseInSidebar(first, first.buttons.matching(identifier: "sidebar.tab").element(boundBy: 1))
        // Showing a tab saves the session; give the write a moment before the app goes.
        Thread.sleep(forTimeInterval: 3)
        first.terminate()

        let restored = launch(page: nil, idleSeconds: nil, restoreTabs: true)
        let shown = Date().addingTimeInterval(10)
        while loads(of: b) != 2, Date() < shown { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertEqual(loads(of: b), 2, "the relaunch did not show the tab that was shown")
        ToolbarPath.openSidebar(restored)
        ToolbarPath.chooseInSidebar(restored, restored.buttons["sidebar.newTab"])
        XCTAssertTrue(
            restored.descendants(matching: .any)["start.first"].firstMatch.waitForExistence(timeout: 5),
            "New Tab showed no start page")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            restored.descendants(matching: .any)["browser.surface"].firstMatch.waitForExistence(timeout: 5),
            "Back on the new tab showed no page")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(loads(of: c), 1, "Back on the new tab showed the tab beside it, not the one shown at launch")
        XCTAssertEqual(loads(of: b), 2, "the tab shown at launch loaded again")
    }

    // MARK: Helpers

    private static let idleSeconds = 3.0

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Opens `page` (none: only what the launch restores). `idleSeconds` nil keeps the five minutes, so
    /// only the four live engines free a tab.
    @MainActor
    private func launch(
        page: String?, idleSeconds: Double? = idleSeconds, restoreTabs: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", restoreTabs ? "YES" : "NO"]
            + (idleSeconds.map { ["-WBIdleTabSeconds", String(Int($0))] } ?? []) + PhoneClient.portArguments
            + (page.map { ["-WBOpenURL", server + $0] } ?? [])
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
        let opened = openLinkedTab(from: probe)
        // The limit, a check (every second at this limit), and time to spare.
        Thread.sleep(forTimeInterval: Self.idleSeconds + 4)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            app.descendants(matching: .any)["browser.surface"].firstMatch.waitForExistence(timeout: 5),
            "Back did not return to the first tab")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(loads(of: opened), 1, "Back loaded the opened page again instead of closing its tab")
    }

    /// Select on the probe page `id` shown, whose link over the whole page opens `<id>-opened` in a
    /// new tab, shown, with the probe tab as its opener. Returns the new page's id once it loaded.
    @MainActor
    private func openLinkedTab(from id: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        // The first Select after launch can go to showing the pointer rather than clicking (seen in the
        // simulator, 2026-11-15): press again while no new tab has loaded.
        let opened = id + "-opened"
        for _ in 0..<3 where loads(of: opened) == nil {
            XCUIRemote.shared.press(.select)
            let deadline = Date().addingTimeInterval(3)
            while loads(of: opened) == nil, Date() < deadline { Thread.sleep(forTimeInterval: 0.5) }
        }
        XCTAssertEqual(loads(of: opened), 1, "Select on the link opened no new tab", file: file, line: line)
        return opened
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
