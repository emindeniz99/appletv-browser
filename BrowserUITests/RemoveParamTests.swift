//
//  RemoveParamTests.swift
//  BrowserUITests
//
//  A block list's `$removeparam` rule on a clicked link, end to end: the rule comes through the
//  converter into the advanced rules and out of them again, and the server gets the address
//  without the parameter (docs/engine.md, Tracking parameters). WebKit reports a script's click as
//  the user's, so a page that clicks itself back to its parameter would load for ever if every
//  such click were cleaned; `CleanedClicks` lets the second one through.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class RemoveParamTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The page clicks its own link (`?wbtrack=1&keep=2`) whenever its address has no `wbtrack`.
    /// Once the rules are ready: cleaned, clicked again, kept, and then nothing more.
    @MainActor
    func testAListsRuleCleansAClickedLinkAndCannotLoop() {
        launch(again: 0)
        waitForTheRules()
        // Time for the click after the cleaned load, and for the loop there must not be.
        Thread.sleep(forTimeInterval: 6)
        let seen = loads() ?? []
        XCTAssertEqual(
            seen.suffix(3), ["start", "cleaned", "kept"],
            "the link should load without the parameter once, then as the page wrote it")
        XCTAssertEqual(seen.filter { $0 == "cleaned" }.count, 1, "the page and the cleaning went round")
    }

    /// Pause Blocking stops the lists' rules on the site, and turning blocking back on starts them
    /// again: the page clicks its link every 25 s, and the server says what each click asked for.
    @MainActor
    func testPauseBlockingKeepsTheParameter() {
        let app = launch(again: 25)
        waitForTheRules()
        toggleBlocking(app, on: false)
        _ = loads(reset: true)
        let paused = waitForLoads { $0.count >= 2 }
        XCTAssertGreaterThanOrEqual(paused.count, 2, "the page clicked nothing while blocking was off")
        XCTAssertFalse(paused.contains("cleaned"), "a list's rule applied while blocking was off: \(paused)")

        toggleBlocking(app, on: true)
        _ = loads(reset: true)
        let back = waitForLoads { $0.contains("cleaned") }
        XCTAssertTrue(back.contains("cleaned"), "the rule did not come back with blocking: \(back)")
    }

    // MARK: Helpers

    /// Opens the page with the rule for its parameter among the lists' advanced rules.
    @MainActor
    @discardableResult
    private func launch(again: Int) -> XCUIApplication {
        XCTAssertNotNil(loads(reset: true), "No test server answers at \(server)")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO",
                "-WBTestAdvancedRules", "||127.0.0.1^$doc,removeparam=wbtrack",
                "-WBOpenURL", server + "/removeparam?auto=1&again=\(again)",
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// A fresh install builds the advanced rules some 25 s after launch, later on a loaded Mac.
    private func waitForTheRules() {
        XCTAssertTrue(waitForLoads { $0.contains("cleaned") }.contains("cleaned"), "the rule never applied")
    }

    /// The loads so far, once `done` says they are enough or after 240 s.
    private func waitForLoads(until done: ([String]) -> Bool) -> [String] {
        let deadline = Date().addingTimeInterval(240)
        while Date() < deadline {
            if let seen = loads(), done(seen) { return seen }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return loads() ?? []
    }

    /// Block Ads on This Site in the page menu; the page reloads when the menu closes.
    @MainActor
    private func toggleBlocking(_ app: XCUIApplication, on: Bool) {
        ToolbarPath.raise(app)
        select(app, "toolbar.pageMenu", moving: .left)
        select(app, "page.toggleSiteBlocking", moving: .down)
        let row = app.buttons["page.toggleSiteBlocking"].firstMatch
        let state = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == %@", NSNumber(value: on)), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [state], timeout: 5), .completed, "the site's blocking did not change")
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 2)
    }

    /// Moves focus to the control `id` and presses it.
    @MainActor
    private func select(_ app: XCUIApplication, _ id: String, moving direction: XCUIRemote.Button) {
        let control = app.buttons[id].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 5), "\(id) is not on screen")
        Thread.sleep(forTimeInterval: 1)
        for _ in 0..<16 where !control.hasFocus {
            XCUIRemote.shared.press(direction)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(control.hasFocus, "could not move focus to \(id)")
        XCUIRemote.shared.press(.select)
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// `/removeparam/state`: what each load of the page asked for, oldest first.
    private func loads(reset: Bool = false) -> [String]? {
        guard let url = URL(string: server + "/removeparam/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "removeparam state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONDecoder().decode([String].self, from: $0) }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    /// The answer, written on URLSession's queue and read after the wait.
    nonisolated private final class Box: @unchecked Sendable {
        var value: [String]?
    }
}
