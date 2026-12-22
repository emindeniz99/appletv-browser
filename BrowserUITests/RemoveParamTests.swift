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
    /// The page clicks its own link (`?wbtrack=1&keep=2`) whenever its address has no `wbtrack`.
    /// Once the rules are ready: cleaned, clicked again, kept, and then nothing more.
    @MainActor
    func testAListsRuleCleansAClickedLinkAndCannotLoop() {
        continueAfterFailure = false
        XCTAssertNotNil(loads(reset: true), "No test server answers at \(server)")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO",
                "-WBTestAdvancedRules", "||127.0.0.1^$doc,removeparam=wbtrack",
                "-WBOpenURL", server + "/removeparam?auto=1",
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()

        // A fresh install builds the advanced rules some 25 s after launch, later on a loaded Mac.
        let deadline = Date().addingTimeInterval(240)
        while Date() < deadline, loads()?.contains("cleaned") != true { Thread.sleep(forTimeInterval: 0.5) }
        // Time for the click after the cleaned load, and for the loop there must not be.
        Thread.sleep(forTimeInterval: 6)
        let seen = loads() ?? []
        XCTAssertEqual(
            seen.suffix(3), ["start", "cleaned", "kept"],
            "the link should load without the parameter once, then as the page wrote it")
        XCTAssertEqual(seen.filter { $0 == "cleaned" }.count, 1, "the page and the cleaning went round")
    }

    // MARK: Helpers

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
