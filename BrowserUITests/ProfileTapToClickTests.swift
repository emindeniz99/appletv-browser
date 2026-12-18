//
//  ProfileTapToClickTests.swift
//  BrowserUITests
//
//  Tap to Click on the PIN pad and the pattern pad (owner, 2026-11-15): with the setting on, a tap
//  on the PIN pad types the focused digit as a press does; off, it types nothing. On the pattern
//  pad a tap enters no step, setting on or off: a step is a direction, and a tap has none. In an
//  extension of `ProfileTests`, for its helpers. Each tap comes from agent access's `key tap`
//  (TapToClickUITests says why). Set PIN and Set Pattern are cancelled with Back, so the profile
//  never gets a lock.
//

import BrowserRemote
import XCTest

extension ProfileTests {
    /// The pad opens on 5. On, a tap types it (one dot); off, the same tap types nothing.
    @MainActor
    func testTapTypesAPINDigitOnlyWithTapToClickOn() async throws {
        // A launch first: the first launch after an install deletes the Keychain items of profiles.
        launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        for on in [true, false] {
            let (app, phone) = try await launchWithTaps(on)
            openSetPIN(app)
            let dots = app.descendants(matching: .any)["pin.dots"]
            XCTAssertTrue(dots.waitForExistence(timeout: 5), "no PIN pad")
            XCTAssertTrue(app.buttons["pin.key.5"].waitForExistence(timeout: 3), "the pad has no 5")
            XCTAssertEqual(dots.value as? String, "0 of 4 digits entered")
            let error = await tap(phone)
            try await Task.sleep(for: .seconds(0.5))
            if on {
                XCTAssertNil(error, "the tap did nothing on the PIN pad")
                XCTAssertEqual(dots.value as? String, "1 of 4 digits entered", "a tap did not type the digit")
            } else {
                XCTAssertEqual(error, "Tap to Click is off")
                XCTAssertEqual(
                    dots.value as? String, "0 of 4 digits entered", "a tap typed a digit with the setting off")
            }
            // Back takes the digit off, then cancels Set PIN.
            XCUIRemote.shared.press(.menu)
            phone.close()
            app.terminate()
        }
    }

    /// A pattern is entered with clicks and swipes; a tap is neither, so it enters no step.
    @MainActor
    func testTapEntersNoPatternStep() async throws {
        launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        let (app, phone) = try await launchWithTaps(true)
        defer { phone.close() }
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let row = NSPredicate(format: "hasFocus == true AND label CONTAINS 'Test \(Self.beta)'")
        XCTAssertTrue(pressDown(app, until: row, presses: 60), "the beta profile is not in Settings")
        XCUIRemote.shared.press(.select)
        let setPattern = NSPredicate(format: "hasFocus == true AND label == 'Set Pattern'")
        XCTAssertTrue(pressDown(app, until: setPattern, presses: 30), "Edit Profile has no Set Pattern")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.buttons["profiles.pattern.length.4"].waitForExistence(timeout: 5), "Set Pattern asked no length")
        focusInDialog(app, "profiles.pattern.length.4")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["pattern.area"].waitForExistence(timeout: 5), "no pattern pad")
        let dots = app.descendants(matching: .any)["pin.dots"]
        let error = await tap(phone)
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertEqual(error?.contains("patternPad"), true, "unexpected answer: \(error ?? "none")")
        XCTAssertEqual(dots.value as? String, "0 of 4 steps entered", "a tap entered a pattern step")
        XCUIRemote.shared.press(.menu)
        app.terminate()
    }

    // MARK: Helpers

    /// The beta profile on `/find`, Tap to Click on or off, agent access on, and the test phone.
    @MainActor
    private func launchWithTaps(_ on: Bool) async throws -> (XCUIApplication, PhoneClient) {
        let secret = RemotePairing.generate()
        let app = launch(
            profile: Self.beta, page: "/find",
            arguments: [
                "-WBProfilePIN", "none", "-settings.tapToClick", on ? "YES" : "NO", "-WBPhoneRemoteSecret",
                Base64URL.encode(secret.secret), "-WBAgentAccess", "YES",
            ] + PhoneClient.portArguments)
        expectFocus(app, on: Self.surface, "the page", timeout: 10)
        var client: PhoneClient?
        for _ in 0..<10 where client == nil {
            client = await PhoneClient.connect(secret)
            if client == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        return (app, try XCTUnwrap(client, "the test phone could not connect"))
    }

    /// Settings > Profiles > the beta profile > Set PIN.
    @MainActor
    private func openSetPIN(_ app: XCUIApplication) {
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let row = NSPredicate(format: "hasFocus == true AND label CONTAINS 'Test \(Self.beta)'")
        XCTAssertTrue(pressDown(app, until: row, presses: 60), "the beta profile is not in Settings")
        XCUIRemote.shared.press(.select)
        let setPIN = NSPredicate(format: "hasFocus == true AND label == 'Set PIN'")
        XCTAssertTrue(pressDown(app, until: setPIN, presses: 30), "Edit Profile has no Set PIN")
        XCUIRemote.shared.press(.select)
    }

    /// One tap through agent access, after the quiet time that follows a press; nil when it did
    /// something, else the app's reason.
    @MainActor
    private func tap(_ phone: PhoneClient) async -> String? {
        try? await Task.sleep(for: .milliseconds(700))
        await phone.send(["t": "key", "key": "tap", "settle": 0.5])
        let answer = await phone.next("ui", timeout: 10)
        XCTAssertNotNil(answer, "no answer to the tap")
        return answer?["error"] as? String
    }
}
