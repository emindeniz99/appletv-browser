//
//  RuleGuardTests.swift
//  BrowserUITests
//
//  The advanced-rule guard as pages meet it (docs/engine.md, The advanced rule guard). The guard
//  judges a rule by measuring the page, and the page controls all it measures: it can lock its own
//  scrolling and size to the screen what a hiding rule hides. So the guard turns nothing off by
//  itself: the TV asks, Keep Blocking first (owner, 2026-11-21:
//  docs/bugs/2026-11-16-rule-guard-steered-by-page.md). Until 2026-11-21 the guard stopped the
//  rule on its own, and a page that arranged to look broken got its rules off. The breakage the
//  guard was made for (2026-11-08: a remove-node-text rule emptied most of a page's inline
//  scripts) must still be undone, once the user says so. What each load saw comes from the test
//  server (`/rule-guard/state`).
//
//  Each test's rule is its own, so an answer one test keeps for the test server's site does not
//  reach another's.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class RuleGuardTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A page the rule does not break, which locks its scrolling once its screen-sized promo is
    /// hidden, then loads itself again to be asked again. Keep Blocking holds focus at the start;
    /// it keeps the rule, and the site is not asked again in the run.
    @MainActor
    func testKeepBlockingKeepsTheRuleOfAPageThatArrangesToLookBroken() {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let app = launch(
            kind: "steered", rules: ["127.0.0.1#$#div.wb-promo { display: none !important; }"], again: true)
        answer(app, turnOff: false)
        let seen = seen(until: ["promo-hidden", "promo-hidden"])
        XCTAssertEqual(
            seen, ["promo-hidden", "promo-hidden"], "the rule should stay on, also after the page reloaded itself")
        XCTAssertFalse(app.alerts.firstMatch.exists, "the site asked again after Keep Blocking")
    }

    /// Turn Off on This Site is the user's choice, kept as the site's other choices are: the page
    /// reloads without the rule, and the next launch still has it off, with no question.
    @MainActor
    func testTurnOffOnThisSiteIsKeptForTheSite() {
        // `.wb-ready` tells the waiting page the rules are ready once the promo's rule is off.
        let rules = [
            "127.0.0.1#$#.wb-promo { display: none !important; }",
            "127.0.0.1#$#.wb-ready { display: none !important; }",
        ]
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let app = launch(kind: "steered", rules: rules)
        answer(app, turnOff: true)
        XCTAssertEqual(
            seen(until: ["promo-hidden", "promo-shown"]), ["promo-hidden", "promo-shown"],
            "the answer should turn the rule off and reload the page once without it")

        app.terminate()
        _ = reports(reset: true)
        let again = launch(kind: "steered", rules: rules)
        XCTAssertEqual(seen(until: ["promo-shown"]), ["promo-shown"], "the user's answer did not outlive the launch")
        XCTAssertFalse(again.alerts.firstMatch.exists, "the TV asked again about a rule the user turned off")
    }

    /// The breakage of 2026-11-08: a remove-node-text rule that empties 10 of the page's 11 inline
    /// scripts. The TV asks on the first visit, and Turn Off on This Site runs them all.
    @MainActor
    func testTurnOffRecoversAPageARuleBroke() {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let app = launch(kind: "scripts", rules: ["127.0.0.1##+js(rmnt, script, /x/)"])
        answer(app, turnOff: true)
        XCTAssertEqual(
            seen(until: ["0-of-10-ran", "10-of-10-ran"]), ["0-of-10-ran", "10-of-10-ran"],
            "the answer should turn the rule off, and the reload run all ten")
    }

    /// Keep Blocking on the same breakage keeps the rule: nothing reloads, the scripts stay empty.
    @MainActor
    func testKeepBlockingKeepsARuleThatEmptiesScripts() {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let app = launch(kind: "scripts", rules: ["127.0.0.1##+js(rmnt, script, /box/)"])
        answer(app, turnOff: false)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(reports()?.compactMap { $0["guard"] }, ["0-of-10-ran"], "the page reloaded without the rule")
    }

    /// The steered page starts a load of the server's other name (`localhost`) before the guard
    /// measures it, and that load answers only 8 s later. While it waits, WebKit's url names the
    /// other site with this page still on screen. Until 2026-12-04 the TV asked "A block list rule
    /// may be breaking localhost" over this page, and an answer was kept for localhost
    /// (docs/bugs/2026-12-03-rule-guard-names-pending-site.md). The report now names its own
    /// document, which is not the page the tab is going to, so nothing is asked. The other site's
    /// own report, sent once it has loaded, is the barrier: a question would have come before it.
    @MainActor
    func testAPageLeavingForAnotherSiteGetsNoQuestion() {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let app = launch(
            kind: "steered", rules: ["127.0.0.1#$#body > div.wb-promo { display: none !important; }"], leave: true)
        let seen = seen(until: ["promo-hidden", "slow-arrived"])
        XCTAssertEqual(seen, ["promo-hidden", "slow-arrived"], "the page did not leave as arranged")
        let alert = app.alerts.firstMatch
        XCTAssertFalse(
            alert.exists, "the TV asked while the page waited for another site: \(alert.exists ? alert.label : "")")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches on the test page `kind` with `rules` among the advanced rules. The page goes there
    /// through `?wait=0`, which loads itself again until a rule applies to it (at most 180 s): a
    /// fresh install builds the advanced rules some 25 s after the first page has started, and up to
    /// 90 s on a loaded Mac. `again`: the steered page loads itself once more after its report.
    /// `leave`: it starts a slow load of the server's other name before the guard measures it.
    @MainActor
    @discardableResult
    private func launch(kind: String, rules: [String], again: Bool = false, leave: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        let options = (again ? "&again=1" : "") + (leave ? "&leave=1" : "")
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO",
                "-WBOpenURL", server + "/rule-guard?kind=\(kind)\(options)&wait=0",
            ] + rules.flatMap { ["-WBTestAdvancedRules", $0] }
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Waits for the guard's question about the test server's site, checks that Keep Blocking holds
    /// focus at the start, and answers it.
    @MainActor
    private func answer(_ app: XCUIApplication, turnOff: Bool) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 240), "the TV did not ask about the rule")
        let site = alert.staticTexts.matching(NSPredicate(format: "label CONTAINS '127.0.0.1'")).firstMatch
        XCTAssertTrue(site.exists, "the question does not name the site")
        let keep = alert.buttons["Keep Blocking"].firstMatch
        let off = alert.buttons["Turn Off on This Site"].firstMatch
        for _ in 0..<10 where !keep.hasFocus { Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertTrue(keep.hasFocus, "Keep Blocking does not hold focus at the start")
        if turnOff {
            for _ in 0..<6 where !off.hasFocus {
                XCUIRemote.shared.press(off.frame.midY < keep.frame.midY ? .up : .down)
                Thread.sleep(forTimeInterval: 0.4)
            }
            XCTAssertTrue(off.hasFocus, "could not move focus to Turn Off on This Site")
        }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "the question stayed after its answer")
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
