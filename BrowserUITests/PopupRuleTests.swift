//
//  PopupRuleTests.swift
//  BrowserUITests
//
//  A block list's `$popup` rule is about windows. The converter wrote it as a rule for documents,
//  and WebKit counts a frame's page as one, so it also stopped frames
//  (docs/bugs/2027-01-02-popup-rules-block-frames.md). The rules are in My Filters, which goes
//  through the lists' own converter and is compiled by WebKit like them.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class PopupRuleTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The frame under a `$popup` rule loads, and the ones under `$subdocument` and under a rule
    /// with no type do not.
    @MainActor
    func testAPopupRuleLeavesFramesAlone() {
        _ = launch("/popup-rules")
        XCTAssertEqual(framesUnderTheRules(), ["plain", "popup"])
    }

    /// What the rule is for: the same address in a window of its own stays blocked.
    @MainActor
    func testAPopupRuleStillBlocksAWindow() {
        let app = launch("/popup-rules")
        _ = framesUnderTheRules()
        XCUIRemote.shared.press(.select)
        let named = app.staticTexts["error.blockedBy"].firstMatch
        XCTAssertTrue(named.waitForExistence(timeout: 15), "the window was not blocked")
        // The rule's name comes a moment after the screen.
        XCTAssertTrue(wait(10) { named.label.contains("$popup") }, named.label)
        XCTAssertNil(state()?["popup-rules-window"], "the window's page loaded")
    }

    /// A `$subdocument` rule keeps to frames: its address opens in a window.
    @MainActor
    func testASubdocumentRuleLeavesAWindowAlone() {
        _ = launch("/popup-rules?link=sub")
        _ = framesUnderTheRules()
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(wait(20) { self.state()?["popup-rules-window"] != nil }, "the window's page did not load")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// In Guest, which keeps nothing, with the three rules as the profile's My Filters.
    @MainActor
    private func launch(_ page: String) -> XCUIApplication {
        XCTAssertNotNil(state(reset: true), "No test server answers at \(server)")
        let rules = #"/popup-rules/popup$popup\n/popup-rules/sub$subdocument\n/popup-rules/any"#
        let record = Data(#"{"t":"\#(rules)","on":true}"#.utf8)
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.pointerMode", "pointer",
                "-WBProfile", "guest", "-blocking.myFilters",
                "<" + record.map { String(format: "%02x", $0) }.joined() + ">", "-WBOpenURL", server + page,
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// The frames that load once the rules are compiled, which the plain rule's frame shows by
    /// staying away. On a fresh install My Filters compiles after every list. The page tries again
    /// every 3 s, and a busy Mac may need longer for a frame: so the frames of three tries in a
    /// row without that one.
    private func framesUnderTheRules() -> [String] {
        var last: String?
        var tries: [Set<String>] = []
        let applied = wait(240) {
            guard let report = self.state()?["popup-rules"] as? [String: Any], let round = report["round"] as? String,
                round != last
            else { return false }
            last = round
            let frames = Set((report["frames"] as? String ?? "").split(separator: ",").map(String.init))
            if frames.contains("plain"), !frames.contains("any") { tries.append(frames) } else { tries = [] }
            return tries.count == 3
        }
        XCTAssertTrue(applied, "the rules never applied")
        return tries.reduce(into: Set()) { $0.formUnion($1) }.sorted()
    }

    private func wait(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if done() { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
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
}
