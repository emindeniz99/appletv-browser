//
//  RuleGuardTests.swift
//  BrowserUITests
//
//  The advanced-rule guard as pages meet it (docs/engine.md, The advanced rule guard). The guard
//  judges a rule by measuring the page, and the page controls all it measures: it can lock its own
//  scrolling and size to the screen what a hiding rule hides. So the guard's stop must not outlive
//  the launch. Until 2026-11-21 it was written to UserDefaults, and a page that arranged to look
//  broken once had the rule off on its site for good
//  (docs/bugs/2026-11-16-rule-guard-steered-by-page.md). The breakage the guard was made for
//  (2026-11-08: a remove-node-text rule emptied most of a page's inline scripts) must still be
//  undone on the first visit. What each load saw comes from the test server (`/rule-guard/state`).
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class RuleGuardTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A page the rule does not break, which locks its scrolling once its screen-sized promo is
    /// hidden. The guard cannot tell it from a broken page and reloads it without the rule; the
    /// next launch applies the rule again, so the page has to arrange it again, in view.
    @MainActor
    func testAPageThatArrangesToLookBrokenGetsTheRuleOffOnlyUntilTheAppQuits() {
        let rule = "127.0.0.1#$#.wb-promo { display: none !important; }"
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let app = launch(kind: "steered", rule: rule)
        let first = seen(until: ["promo-hidden", "promo-shown"])
        XCTAssertEqual(
            first, ["promo-hidden", "promo-shown"],
            "the first launch should hide the promo, stop the rule and reload once without it")

        app.terminate()
        _ = reports(reset: true)
        launch(kind: "steered", rule: rule)
        let second = seen(until: ["promo-hidden", "promo-shown"])
        XCTAssertEqual(
            second.first, "promo-hidden",
            "the page's verdict outlived the launch: the rule stayed off on its site (\(second))")
    }

    /// The breakage of 2026-11-08: a remove-node-text rule that empties 10 of the page's 11 inline
    /// scripts is stopped on the first visit, and the reload runs them all.
    @MainActor
    func testARuleThatEmptiesMostOfAPagesScriptsIsStoppedOnTheFirstVisit() {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        launch(kind: "scripts", rule: "127.0.0.1##+js(rmnt, script, /x/)")
        XCTAssertEqual(
            seen(until: ["0-of-10-ran", "10-of-10-ran"]), ["0-of-10-ran", "10-of-10-ran"],
            "the rule should empty the scripts, then be stopped, and the reload run all ten")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches on the test page `kind` with `rule` among the advanced rules. The page goes there
    /// through `?wait=0`, which loads itself again until the rule applies to it (at most 180 s): a
    /// fresh install builds the advanced rules some 25 s after the first page has started, and up to
    /// 90 s on a loaded Mac.
    @MainActor
    @discardableResult
    private func launch(kind: String, rule: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-settings.showHints", "NO", "-settings.restoreTabs", "NO",
            "-WBOpenURL", server + "/rule-guard?kind=\(kind)&wait=0", "-WBTestAdvancedRules", rule,
        ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// The pages' reports (`guard`), once they hold `wanted` in order or after 240 s.
    private func seen(until wanted: [String]) -> [String] {
        let deadline = Date().addingTimeInterval(240)
        var values: [String] = []
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
            values = (reports() ?? []).compactMap { $0["guard"] }
            var rest = wanted[...]
            for value in values where value == rest.first { rest = rest.dropFirst() }
            if rest.isEmpty { break }
        }
        // A reload the guard did not make would show here as a third report.
        Thread.sleep(forTimeInterval: 3)
        return (reports() ?? []).compactMap { $0["guard"] }
    }

    /// `/rule-guard/state`: what the pages reported, oldest first.
    private func reports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/rule-guard/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "rule-guard state")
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
