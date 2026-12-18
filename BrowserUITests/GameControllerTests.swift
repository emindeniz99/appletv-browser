//
//  GameControllerTests.swift
//  BrowserUITests
//
//  A game controller on a page (C2) and a page game that reads it (C46), on the test server's
//  `/gamepad` page (docs/test-pages.md). The simulator passes no controller on, so a made-up one
//  stands in (`-WBTestGamepad`, `GamepadScript`); its buttons make no remote presses, so Select
//  stands in for A. How a real pad feels, and what tvOS makes of its buttons, is a TV check
//  (docs/device-checklist.md).
//

import XCTest

nonisolated final class GameControllerTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The button is away from where the pointer starts, so only a pointer the stick moved can
    /// hover it, and only then does Select click it.
    @MainActor
    func testLeftStickMovesThePointerOntoTheButtonAndSelectClicks() {
        // Pushed right for 0.4 s: about 600 points, from the middle into the button.
        let app = Self.launch(script: "0.5 lx=1; 0.9 lx=0")
        XCTAssertNotNil(
            Self.waitForState { $0["over"] == "1" },
            "the stick did not move the pointer onto the button: \(Self.state())")
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            Self.waitForState { $0["clicks"] == "1" },
            "Select did not click where the stick left the pointer: \(Self.state())")
        _ = app
    }

    /// A game reading `getGamepads()` gets the controller as a standard gamepad, and the same stick
    /// push leaves the pointer still: the pad is the game's while it reads it.
    @MainActor
    func testAPageReadingTheGamepadGetsThePadAndThePointerStays() {
        // A stays down until the stick moves: the page gets the pad's state only once its reads
        // made it the pad's owner (at least 0.2 s of polling), and shows the pad from a state with
        // a button down. A press over by then would leave the list empty, as on a TV (2026-12-18).
        let app = Self.launch(query: "?poll=1", script: "1 a=1; 2.5 a=0 lx=1; 4.5 lx=0")
        let seen = Self.waitForState { $0["pads"] == "1" && $0["axes"]?.hasPrefix("1,") == true }
        XCTAssertNotNil(seen, "the page's game did not see the controller's stick: \(Self.state())")
        XCTAssertEqual(seen?["id"], "Test Extended Gamepad")
        XCTAssertEqual(seen?["mapping"], "standard")
        XCTAssertEqual(seen?["connected"], "1", "no gamepadconnected event")
        // The push lasts 2 s; had it moved the pointer it would be on the button by now.
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertEqual(Self.state()["over"], "0", "the stick moved the pointer while the page's game read the pad")
        _ = app
    }

    @MainActor
    private static func launch(query: String = "", script: String) -> XCUIApplication {
        XCTAssertNotNil(
            KeysPage.state(reset: true),
            "No test server answers at \(KeysPage.server); start scripts/test-server.py (docs/testing.md)")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"]
            + ["-settings.pointerMode", "pointer", "-settings.hideIdlePointer", "NO"]
            + ["-WBOpenURL", KeysPage.server + "/gamepad" + query, "-WBTestGamepad", script]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        FocusLook.wait(app, "the page after launch", timeout: 10) { $0 == KeysPage.surface }
        XCTAssertNotNil(waitForState { $0["clicks"] != nil }, "the gamepad page did not load")
        return app
    }

    /// The page's latest state (`/test-state` "gamepad").
    private static func state() -> [String: String] {
        (KeysPage.state()?["gamepad"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
    }

    private static func waitForState(timeout: TimeInterval = 10, _ accepts: ([String: String]) -> Bool)
        -> [String: String]?
    {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let current = state()
            if accepts(current) { return current }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        return nil
    }
}
