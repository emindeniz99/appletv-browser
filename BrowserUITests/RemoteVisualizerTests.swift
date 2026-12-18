//
//  RemoteVisualizerTests.swift
//  BrowserUITests
//
//  Show Remote Presses (C52): Settings > Advanced turns on a Siri Remote drawn in the corner,
//  which lights up each press for screen recordings. The drawing's accessibility value is the last
//  press it showed ("down", "select held"), which is what the test reads: the lights themselves
//  are the TV's to check (docs/device-checklist.md). The drawing must never take a press from the
//  app: after each one, the app must have moved as it does without it. Simulator only.
//

import XCTest

nonisolated final class RemoteVisualizerTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Off by default; Settings > Advanced turns it on, and from then on each press shows: a press
    /// in Settings itself, Back, and a held Select. Focus moves as it does with the drawing off.
    @MainActor
    func testShowRemotePressesLightsEachPress() {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBProfile", "default",
            ]
            + PhoneClient.portArguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let drawing = app.descendants(matching: .any)["remoteVisualizer"]
        XCTAssertFalse(drawing.waitForExistence(timeout: 2), "the remote is drawn with the setting off")

        ToolbarPath.openSettings(app)
        openAdvanced(app)
        let toggle = NSPredicate(
            format:
                "hasFocus == true AND (identifier == 'settings.showRemotePresses' OR label BEGINSWITH 'Show Remote Presses')"
        )
        XCTAssertTrue(pressDown(app, until: toggle, presses: 30), "Advanced has no Show Remote Presses row")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(drawing.waitForExistence(timeout: 3), "Show Remote Presses drew no remote")
        XCTAssertEqual(drawing.label, "Remote Presses")

        // A press in Settings shows, and still moves focus there.
        let before = focusedLabel(app)
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(waitForValue(drawing, "up"), "Up did not light: \(drawing.value ?? "")")
        XCTAssertNotEqual(focusedLabel(app), before, "Up did not move focus with the remote drawn")

        // Back leaves Settings, as it does with the drawing off.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitForValue(drawing, "menu"), "Back did not light: \(drawing.value ?? "")")
        XCTAssertTrue(
            app.buttons["settings.page.general"].waitForExistence(timeout: 5),
            "Back did not go back to Settings' first page")

        // A held Select says so.
        XCUIRemote.shared.press(.select, forDuration: 1.0)
        XCTAssertTrue(waitForValue(drawing, "select held"), "a held Select did not show: \(drawing.value ?? "")")
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(waitForValue(drawing, "playPause"), "Play/Pause did not light: \(drawing.value ?? "")")
    }

    // MARK: Helpers

    @MainActor
    private func openAdvanced(_ app: XCUIApplication) {
        let row = NSPredicate(format: "hasFocus == true AND (label == 'Advanced' OR label BEGINSWITH 'Advanced,')")
        let match = app.descendants(matching: .any).matching(row).firstMatch
        for button in [XCUIRemote.Button.up, .down] {
            for _ in 0..<14 where !match.exists {
                XCUIRemote.shared.press(button)
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
        XCTAssertTrue(match.exists, "Settings has no Advanced page")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor
    private func pressDown(_ app: XCUIApplication, until predicate: NSPredicate, presses: Int) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<presses {
            if match.exists { return true }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.3)
        }
        if !match.exists { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        return match.exists
    }

    @MainActor
    private func focusedLabel(_ app: XCUIApplication) -> String {
        let now = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        return now.exists ? now.label : ""
    }

    @MainActor
    private func waitForValue(_ element: XCUIElement, _ value: String) -> Bool {
        let match = NSPredicate(format: "value == %@", value)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: match, object: element)], timeout: 4)
            == .completed
    }
}
