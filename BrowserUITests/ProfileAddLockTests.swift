//
//  ProfileAddLockTests.swift
//  BrowserUITests
//
//  A lock set on Add Profile, before the profile exists (candidate C62,
//  docs/roadmap/candidates/c62-pin-in-add-profile.md). In an extension of `ProfileTests`, for its
//  helpers.
//

import XCTest

extension ProfileTests {
    /// Add Profile has Edit Profile's Set PIN row, and the PIN typed there is the one the new
    /// profile gets. Before the add the lock waits on the page: Remove PIN forgets it with no pad,
    /// and the PIN set after it is the only one stored, so Remove PIN in Edit Profile refuses the
    /// first and takes the second. Focus comes back to the lock's rows after the pad, and the
    /// picture chosen before the pad stays: the page appears again after the pad, and it reset a
    /// new profile's picture each time it appeared. The profile is deleted again at the end.
    @MainActor
    func testAddProfileWithPIN() {
        let name = "Lock \(Int.random(in: 1000...9999))"
        let app = launch(profile: "default", page: "/find")
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let addRow = NSPredicate(format: "hasFocus == true AND label == 'Add Profile'")
        XCTAssertTrue(pressDown(app, until: addRow, presses: 60), "Add Profile is not in Settings")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.textFields["profiles.edit.name"].firstMatch.waitForExistence(timeout: 5),
            "Add Profile has no name field")
        XCUIRemote.shared.press(.select)
        app.typeText(name)
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1.5)
        pick(app, symbol: 3, color: 2)

        let setPIN = NSPredicate(format: "hasFocus == true AND label == 'Set PIN'")
        XCTAssertTrue(pressDown(app, until: setPIN, presses: 20), "Add Profile has no Set PIN")
        XCUIRemote.shared.press(.select)
        typePIN(app, "2468")
        typePIN(app, "2468")
        let change = app.buttons["profiles.edit.changePIN"]
        XCTAssertTrue(change.waitForExistence(timeout: 5), "Add Profile did not take the PIN")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true AND label == 'Change PIN'"))
                .firstMatch.waitForExistence(timeout: 5),
            "focus left the lock's rows after the pad")
        let remove = NSPredicate(format: "hasFocus == true AND label == 'Remove PIN'")
        XCTAssertTrue(pressDown(app, until: remove, presses: 5), "Add Profile's PIN has no Remove PIN")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["profiles.edit.setPIN"].waitForExistence(timeout: 5), "Remove PIN kept the PIN")
        XCTAssertFalse(
            app.descendants(matching: .any)["pin.pad"].exists, "Remove PIN asked for a PIN that is not stored yet")
        XCTAssertTrue(press(.up, app, until: setPIN) || pressDown(app, until: setPIN, presses: 5), "no Set PIN")
        XCUIRemote.shared.press(.select)
        typePIN(app, "1357")
        typePIN(app, "1357")
        XCTAssertTrue(change.waitForExistence(timeout: 5), "Add Profile did not take the second PIN")
        expectAvatar(app, symbol: 3, color: 2, "the new profile after the pad")
        XCTAssertTrue(pressDown(app, until: addRow, presses: 10), "Add Profile's button is not reachable")
        XCUIRemote.shared.press(.select)
        let listed = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'settings.profile.' AND label CONTAINS %@", name)
        ).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 5), "the new profile is not listed")

        openEditProfile(app, name)
        XCTAssertTrue(change.waitForExistence(timeout: 5), "the profile was added without its PIN")
        expectAvatar(app, symbol: 3, color: 2, "the added profile")
        XCTAssertTrue(pressDown(app, until: remove, presses: 30), "Edit Profile has no Remove PIN")
        XCUIRemote.shared.press(.select)
        typePIN(app, "2468")
        XCTAssertTrue(
            app.descendants(matching: .any)["pin.message"].waitForExistence(timeout: 5),
            "the PIN removed on Add Profile was stored")
        typePIN(app, "1357")
        XCTAssertTrue(
            app.buttons["profiles.edit.setPIN"].waitForExistence(timeout: 5),
            "the PIN typed on Add Profile was not stored")

        // Tidy up: the profile goes to Recently Deleted, which a fresh install clears.
        XCTAssertTrue(
            pressDown(
                app, until: NSPredicate(format: "hasFocus == true AND label CONTAINS 'Delete Profile'"), presses: 30),
            "Edit Profile has no Delete")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "Delete asked nothing")
        focusInDialog(app, "profiles.delete.confirm.destructive")
        XCUIRemote.shared.press(.select)
        app.terminate()
    }
}
