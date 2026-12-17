//
//  StalledLoadTests.swift
//  BrowserUITests
//
//  A page that stops making progress looks like one still working, so after 15 s without progress
//  the reading pill says "Still loading" and where Stop is (`StalledLoad`, docs/engine.md, Still
//  loading). `/hang?s=<n>` on the test server answers only after n seconds, so the load sits at
//  its first step meanwhile; the note goes when the page arrives.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class StalledLoadTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAStuckLoadSaysSoAfterFifteenSecondsAndStopsWhenItArrives() {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-AppleLanguages", "(en)",
                "-WBOpenURL", server + "/hang?s=30",
            ]
            + PhoneClient.portArguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let pill = app.descendants(matching: .any)["pill"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "no pill while the page loads")
        // Before 15 s the pill says only that the page is loading.
        Thread.sleep(forTimeInterval: 8)
        XCTAssertFalse(pill.label.contains("Still loading"), "the note came before 15 s: \(pill.label)")
        XCTAssertTrue(waitFor(pill, toSay: true, until: 14), "no note after 15 s without progress: \(pill.label)")
        // The page answers at 30 s: the note goes with the load.
        XCTAssertTrue(
            ToolbarPath.waitForTitle(app, containing: "Slow page", timeout: 20), "the slow page did not arrive")
        XCTAssertFalse(pill.exists && pill.label.contains("Still loading"), "the note stayed after the load")
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Waits up to `seconds` for the pill's label to carry the note, or not.
    @MainActor
    private func waitFor(_ pill: XCUIElement, toSay note: Bool, until seconds: Double) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if pill.exists, pill.label.contains("Still loading") == note { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }
}
