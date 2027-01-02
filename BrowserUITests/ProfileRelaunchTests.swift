//
//  ProfileRelaunchTests.swift
//  BrowserUITests
//
//  A recent unlock survives a relaunch (docs/design/profiles.md, Coming back): tvOS ends apps in
//  the background often, and a launch that always asked for the PIN made it the most common
//  screen. In an extension of `ProfileTests`, for its helpers. Restarts and sleeps of the Apple TV
//  cannot happen in a simulator; `ProfileRelaunchTests` in BrowserCore covers them, and
//  `-WBTestSleepSeconds` makes a return from the background count as after a sleep.
//

import XCTest

extension ProfileTests {
    /// `-WBProfile` opens a profile without its PIN for that launch only. The app noted it as unlocked,
    /// and the next launch by hand opened it for whoever held the remote: after the check of the Apple
    /// TV, the owner's own (docs/bugs/2027-01-02-test-launch-leaves-a-profile-unlocked.md).
    @MainActor
    func testAProfileOnlyTheTestFlagOpenedAsksAtTheNextLaunch() {
        // A launch first: the first launch after an install deletes the Keychain items of profiles.
        launch(profile: Self.beta).terminate()
        addTeardownBlock { @MainActor in
            self.launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        var app = launch(profile: Self.beta, arguments: ["-WBProfilePIN", "1357"])
        expectFocus(app, on: "start.first", "the profile's start page, opened by the test flag", timeout: 10)
        // Ended in front, and ended from the background: both wrote the note.
        app.terminate()
        app = launch(profile: nil)
        expectFocus(app, on: "profiles.card.\(Self.beta)", "the picker after a launch ended in front", timeout: 10)
        app.terminate()

        app = launch(profile: Self.beta)
        expectFocus(app, on: "start.first", "the profile's start page, opened by the test flag", timeout: 10)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.terminate()
        app = launch(profile: nil)
        expectFocus(app, on: "profiles.card.\(Self.beta)", "the picker after a launch ended behind", timeout: 10)
        app.terminate()
    }

    /// A profile with a PIN, unlocked with it and then ended (as tvOS ends a background app), opens
    /// again without its PIN at the next normal launch, within Lock After. Past Lock After
    /// (`-WBProfileLockSeconds 2`) the same launch shows the picker on its card, and its pages show
    /// only after the PIN. The PIN is removed again however the test ends.
    @MainActor
    func testRecentUnlockSurvivesARelaunch() {
        // A launch first: the first launch after an install deletes the Keychain items of profiles.
        launch(profile: Self.beta).terminate()
        addTeardownBlock { @MainActor in
            self.launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        launch(profile: Self.beta, arguments: ["-WBProfilePIN", "1357"]).terminate()
        var app = launch(profile: nil)
        expectFocus(app, on: "profiles.card.\(Self.beta)", "the picker, on the profile's card", timeout: 10)
        XCUIRemote.shared.press(.select)
        typePIN(app, "1357")
        expectFocus(app, on: "start.first", "the start page after the PIN", timeout: 10)
        // To the background, as before tvOS ends an app, then ended.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.terminate()

        // A normal launch: the profile used last, unlocked a few seconds ago.
        app = launch(profile: nil)
        expectFocus(app, on: "start.first", "the start page without the PIN, within Lock After", timeout: 10)
        XCTAssertFalse(
            app.descendants(matching: .any)["profiles.card.\(Self.beta)"].exists, "the picker came up anyway")
        app.terminate()

        // Past Lock After: the picker, on the profile's own card, and the PIN opens it.
        Thread.sleep(forTimeInterval: 4)
        app = launch(profile: nil, arguments: ["-WBProfileLockSeconds", "2"])
        expectFocus(
            app, on: "profiles.card.\(Self.beta)", "the picker past Lock After, on the profile's card", timeout: 10)
        XCUIRemote.shared.press(.select)
        typePIN(app, "1357")
        expectFocus(app, on: "start.first", "the start page after the PIN", timeout: 10)
        app.terminate()
    }

    /// A return from the background after the Apple TV slept asks for the PIN, within Lock After
    /// and with Ask at Launch off, the defaults (owner, 2026-11-15): before, only Ask at Launch
    /// brought the picker back after a sleep, and a TV turned off and on again showed the last
    /// person's pages to whoever picked up the remote. A simulator never sleeps, so
    /// `-WBTestSleepSeconds 120` makes every return count as after two minutes asleep. The same
    /// return without it opens the page again, as before.
    @MainActor
    func testReturnAfterASleepAsks() {
        // A launch first: the first launch after an install deletes the Keychain items of profiles.
        launch(profile: Self.beta).terminate()
        addTeardownBlock { @MainActor in
            self.launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        var app = launch(profile: Self.beta, arguments: ["-WBProfilePIN", "1357"])
        expectFocus(app, on: "start.first", "the profile's start page, opened by the test flag", timeout: 10)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        expectFocus(app, on: "start.first", "the start page again after a return without a sleep", timeout: 10)
        XCTAssertFalse(
            app.descendants(matching: .any)["profiles.card.\(Self.beta)"].exists, "the picker came up without a sleep")
        app.terminate()

        // The same return after a sleep: the picker on the profile's own card, and the PIN opens it.
        app = launch(profile: Self.beta, arguments: ["-WBTestSleepSeconds", "120"])
        expectFocus(app, on: "start.first", "the profile's start page, opened by the test flag", timeout: 10)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        expectFocus(
            app, on: "profiles.card.\(Self.beta)", "the locked picker after a sleep, on the profile's card", timeout: 10
        )
        XCUIRemote.shared.press(.select)
        typePIN(app, "1357")
        expectFocus(app, on: "start.first", "the start page after the PIN", timeout: 10)
        app.terminate()
    }
}
