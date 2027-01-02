//
//  ProfilePatternTests.swift
//  BrowserUITests
//
//  A direction pattern as a profile's lock (docs/design/profiles.md, The pattern): set in Edit
//  Profile with the remote's arrows, entered twice, and asked for after Lock After. In an
//  extension of `ProfileTests`, for its helpers. XCUIRemote has no touch surface, so swipes are
//  covered only by `ProfilePatternTests` in BrowserCore until the TV run.
//

import XCTest

extension ProfileTests {
    /// Set Pattern in Edit Profile asks for the length (4 steps first), takes the pattern twice
    /// from the arrows, and the profile then asks for it after Lock After: the dots fill with each
    /// arrow, Back takes a step off, a wrong pattern says so and keeps the page hidden, and the
    /// right one brings it back. The pattern is removed again however the test ends.
    @MainActor
    func testPatternLocksAndUnlocks() {
        // A launch first: the first launch after an install deletes the Keychain items of profiles.
        // It also takes off any lock an earlier run left, so Edit Profile offers Set Pattern.
        launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        addTeardownBlock { @MainActor in
            self.launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        let app = launch(profile: Self.beta, page: "/find", arguments: ["-WBProfileLockSeconds", "2"])
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let row = NSPredicate(format: "hasFocus == true AND label CONTAINS 'Test \(Self.beta)'")
        XCTAssertTrue(pressDown(app, until: row, presses: 60), "the beta profile is not in Settings")
        XCUIRemote.shared.press(.select)
        let setPattern = NSPredicate(format: "hasFocus == true AND label == 'Set Pattern'")
        XCTAssertTrue(pressDown(app, until: setPattern, presses: 30), "Edit Profile has no Set Pattern")
        XCUIRemote.shared.press(.select)
        // The length first; 4 Steps is the first choice.
        let four = app.buttons["profiles.pattern.length.4"].firstMatch
        XCTAssertTrue(four.waitForExistence(timeout: 5), "Set Pattern asked no length")
        XCTAssertTrue(app.staticTexts["A shorter pattern is easier to guess."].exists, "no note on the length")
        focusInDialog(app, "profiles.pattern.length.4")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["pattern.area"].waitForExistence(timeout: 5), "no pattern pad")
        enterPattern([.up, .left, .down, .right])
        enterPattern([.up, .left, .down, .right])
        let change = app.buttons["profiles.edit.changePIN"]
        XCTAssertTrue(change.waitForExistence(timeout: 5), "the pattern was not set")
        XCTAssertEqual(change.label, "Change Pattern")
        XCTAssertTrue(app.buttons["profiles.edit.usePIN"].exists, "Edit Profile offers no way back to a PIN")

        // Away past Lock After: the locked picker, and its card opens the pattern pad.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        expectFocus(app, on: "profiles.card.\(Self.beta)", "the locked picker, on the profile's own card", timeout: 10)
        XCUIRemote.shared.press(.select)
        let dots = app.descendants(matching: .any)["pin.dots"]
        XCTAssertTrue(app.descendants(matching: .any)["pattern.area"].waitForExistence(timeout: 5), "no pattern pad")
        enterPattern([.down, .down, .down, .down])
        XCTAssertTrue(app.descendants(matching: .any)["pin.message"].waitForExistence(timeout: 5), "no Wrong pattern")
        XCTAssertFalse(app.descendants(matching: .any)[Self.surface].isHittable, "the page shows after a wrong pattern")
        // Back takes the last step off and keeps the pad.
        enterPattern([.up, .up])
        XCTAssertEqual(dots.value as? String, "2 of 4 steps entered")
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(dots.value as? String, "1 of 4 steps entered", "Back did not take one step off")
        XCTAssertTrue(dots.exists, "Back closed the pad")
        enterPattern([.left, .down, .right])
        // The pad and the locked picker go; behind them is what was open when the app left, here
        // Settings over the page.
        let gone = NSPredicate(format: "exists == false")
        let card = app.descendants(matching: .any)["profiles.card.\(Self.beta)"]
        XCTAssertEqual(
            XCTWaiter.wait(for: [PredicateExpectation(predicate: gone, object: card)], timeout: 10), .completed,
            "the locked picker stays after the right pattern")
        XCTAssertFalse(app.descendants(matching: .any)["pattern.area"].exists, "the pad stays after the right pattern")
        app.terminate()
    }

    /// Presses the arrows of `steps`, one at a time, as clicks on the remote's ring.
    @MainActor
    func enterPattern(_ steps: [XCUIRemote.Button]) {
        for step in steps {
            XCUIRemote.shared.press(step)
            Thread.sleep(forTimeInterval: 0.3)
        }
        Thread.sleep(forTimeInterval: 1)
    }
}
