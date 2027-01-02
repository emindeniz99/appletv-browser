//
//  ProfileTests.swift
//  BrowserUITests
//
//  Profiles keep one person's browsing apart (docs/design/profiles.md). These tests open
//  profiles with `-WBProfile <id>` and through the picker, and read what a page found from the
//  test server (`/profile-data`, which reports the cookie, localStorage and IndexedDB it sees to
//  `/profile-data/last`).
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200` from the
//  repository (TEST_RUNNER_WB_SERVER overrides the address). Simulator only; see
//  docs/testing.md.
//

import XCTest

nonisolated final class ProfileTests: XCTestCase {
    /// Test profiles with fixed ids, so runs do not fill the list (four at most).
    static let alpha = "aaaaaaa1"
    static let beta = "aaaaaaa2"
    /// The profile a test deletes; `-WBProfile` makes it again for the next run.
    static let gamma = "aaaaaaa3"

    override func setUp() {
        continueAfterFailure = false
    }

    /// A profile's cookies, localStorage and IndexedDB stay its own across a kill and relaunch,
    /// and the default profile sees none of either. Without its own cookie file a profile store
    /// shared the default cookies (research note), which the first check would catch.
    @MainActor
    func testProfilesKeepSiteDataApart() {
        var app = launch(profile: Self.alpha, page: "/profile-data?set=alpha")
        expectReport(where: "the alpha profile wrote its data") { $0["ls"] == "alpha" && $0["idb"] == "alpha" }
        // WebKit writes localStorage to disk a moment later; a kill within about a second of the
        // write loses it in any store (docs/storage.md measured 2 s), profiles or not.
        Thread.sleep(forTimeInterval: 3)
        app.terminate()

        app = launch(profile: Self.beta, page: "/profile-data")
        let first = expectReport(where: "the beta profile read") { _ in true }
        XCTAssertFalse(first.values.contains("alpha"), "the beta profile sees the alpha profile's data: \(first)")
        app.terminate()
        app = launch(profile: Self.beta, page: "/profile-data?set=beta")
        expectReport(where: "the beta profile wrote its data") { $0["ls"] == "beta" && $0["idb"] == "beta" }
        // WebKit writes localStorage to disk a moment later; a kill within about a second of the
        // write loses it in any store (docs/storage.md measured 2 s), profiles or not.
        Thread.sleep(forTimeInterval: 3)
        app.terminate()

        app = launch(profile: Self.alpha, page: "/profile-data")
        let back = expectReport(where: "the alpha profile read after a relaunch") { _ in true }
        XCTAssertEqual(back["cookie"], "alpha", "the cookie the server got: \(back)")
        XCTAssertEqual(back["js"], "alpha", "document.cookie: \(back)")
        XCTAssertEqual(back["ls"], "alpha", "localStorage: \(back)")
        XCTAssertEqual(back["idb"], "alpha", "IndexedDB: \(back)")
        app.terminate()

        app = launch(profile: "default", page: "/profile-data")
        let main = expectReport(where: "the default profile read") { _ in true }
        XCTAssertFalse(
            main.values.contains("alpha") || main.values.contains("beta"),
            "the default profile sees a test profile's data: \(main)")
        app.terminate()
    }

    /// The sidebar's profile row (from the second profile on) opens the picker over the page; a card
    /// opens that profile, which the row then names; Back on the picker changes nothing.
    @MainActor
    func testPickerSwitchesProfiles() {
        // Makes sure the alpha profile exists.
        launch(profile: Self.alpha).terminate()
        let app = launch(profile: "default", page: "/find")
        ToolbarPath.openSidebar(app)
        let row = app.buttons["sidebar.profile"]
        let before = row.label
        XCTAssertTrue(before.contains("Me"), before)
        ToolbarPath.chooseInSidebar(app, row)
        expectFocus(app, on: "profiles.card.default", "the picker, on the open profile")
        XCUIRemote.shared.press(.menu)
        if ToolbarPath.waitForSidebar(app, timeout: 2) { XCUIRemote.shared.press(.playPause) }
        expectFocus(app, on: Self.surface, "the page after Back on the picker")

        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.profile"])
        expectFocus(app, on: "profiles.card.default", "the picker again")
        choose(app, "profiles.card.\(Self.alpha)")
        expectFocus(app, onAnyOf: ["start.first", Self.surface], "the alpha profile's first screen", timeout: 15)
        ToolbarPath.openSidebar(app)
        let after = app.buttons["sidebar.profile"].label
        XCTAssertTrue(after != before && after.contains("Test aaaa"), "the sidebar shows another profile: \(after)")
        app.terminate()
    }

    // In a Form, XCUITest reports the cell as focused, not the button in it (FocusTransitions),
    // so Settings' rows are found by their labels.

    /// Settings > Profiles adds a profile by name, and its Edit Profile deletes it after a
    /// confirmation; the row is gone and the default profile has no Delete.
    @MainActor
    func testAddAndDeleteProfileInSettings() {
        // A new name each run: a profile a failed run left would make the add fail as a duplicate.
        let name = "Del \(Int.random(in: 1000...9999))"
        let app = launch(profile: "default", page: "/find")
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let add = app.buttons["settings.addProfile"].firstMatch
        XCTAssertTrue(
            pressDown(
                app, until: NSPredicate(format: "hasFocus == true AND label == 'Add Profile'"), presses: 60
            ), "Add Profile is not in Settings")
        XCUIRemote.shared.press(.select)
        let field = app.textFields["profiles.edit.name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Add Profile has no name field")
        // Focus starts on the name field: Select opens the keyboard.
        XCUIRemote.shared.press(.select)
        app.typeText(name)
        // Menu closes the keyboard and keeps the text (as in FocusTransitions' rename test).
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1.5)
        let save = NSPredicate(format: "hasFocus == true AND label == 'Add Profile'")
        XCTAssertTrue(pressDown(app, until: save, presses: 20), "Add Profile's button is not reachable")
        XCUIRemote.shared.press(.select)
        let rows = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'settings.profile.' AND label CONTAINS %@", name))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "the new profile is not listed")
        let identifier = rows.firstMatch.identifier
        let row = NSPredicate(format: "hasFocus == true AND label CONTAINS %@", name)
        XCTAssertTrue(press(.up, app, until: row) || pressDown(app, until: row, presses: 80), "no row to select")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            pressDown(
                app,
                until: NSPredicate(format: "hasFocus == true AND label CONTAINS 'Delete Profile'"),
                presses: 30), "Edit Profile has no Delete")
        XCUIRemote.shared.press(.select)
        // The confirmation is an alert; a SwiftUI alert's button carries no identifier into UIKit,
        // so its Delete is found by its label.
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "Delete asked nothing")
        focusInDialog(app, "profiles.delete.confirm.destructive")
        XCUIRemote.shared.press(.select)
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: gone, object: app.buttons[identifier])], timeout: 10),
            .completed, "the deleted profile is still listed")
        XCTAssertTrue(add.exists)

        // It waits under Recently Deleted with its data, and Restore brings it back with its id
        // (owner, 2026-11-14).
        let id = String(identifier.dropFirst("settings.profile.".count))
        let deleted = app.buttons["settings.deletedProfile.\(id)"].firstMatch
        XCTAssertTrue(deleted.waitForExistence(timeout: 5), "the deleted profile is not under Recently Deleted")
        let deletedRow = NSPredicate(format: "hasFocus == true AND label BEGINSWITH %@", name)
        XCTAssertTrue(
            pressDown(app, until: deletedRow, presses: 20) || press(.up, app, until: deletedRow),
            "no Recently Deleted row to select")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.buttons["settings.deletedProfile.restore"].firstMatch.waitForExistence(timeout: 5), "no Restore")
        XCTAssertEqual(
            app.buttons["settings.deletedProfile.restore"].firstMatch.label, "Restore",
            "the section's capitals reached the dialog")
        focusInDialog(app, "settings.deletedProfile.restore")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons[identifier].waitForExistence(timeout: 10), "Restore did not bring it back")
        XCTAssertFalse(deleted.exists, "it is still under Recently Deleted")
        // Left there, it holds one of the five places from the tests after this one.
        openEditProfile(app, name)
        deleteOpenedProfile(app, name)
        app.terminate()
    }

    /// Settings opened from the sidebar closes back to it, and that sidebar shows a profile added
    /// there: its profile row appears with the second profile, and goes again when that profile is
    /// deleted. The sidebar read the profiles once, when it opened, so the row stayed away until it
    /// was closed and opened again (docs/bugs/2026-12-17-open-sidebar-misses-new-profile.md). The
    /// add shows it only from one profile, as on a fresh install (a simulator claimed from the
    /// pool has one); with a second profile already, the row is there from the start.
    @MainActor
    func testOpenSidebarFollowsProfileChanges() {
        let name = "Side \(Int.random(in: 1000...9999))"
        let app = launch(profile: "default", page: "/find")
        ToolbarPath.openSidebar(app)
        let profileRow = app.buttons["sidebar.profile"]
        let hadRow = profileRow.exists
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.settings"])
        XCTAssertTrue(app.buttons["settings.page.general"].waitForExistence(timeout: 5), "Settings did not open")
        openSettingsPage(app, "Profiles")
        let addRow = NSPredicate(format: "hasFocus == true AND label == 'Add Profile'")
        XCTAssertTrue(pressDown(app, until: addRow, presses: 60), "Add Profile is not in Settings")
        XCUIRemote.shared.press(.select)
        let field = app.textFields["profiles.edit.name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Add Profile has no name field")
        XCUIRemote.shared.press(.select)
        app.typeText(name)
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(pressDown(app, until: addRow, presses: 20), "Add Profile's button is not reachable")
        XCUIRemote.shared.press(.select)
        let listed = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'settings.profile.' AND label CONTAINS %@", name)
        ).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 5), "the new profile is not listed")
        closeSettingsToSidebar(app)
        XCTAssertTrue(
            profileRow.waitForExistence(timeout: 5),
            "the sidebar Settings closed back to has no profile row after a second profile was added")

        // Delete it from Settings opened from the same sidebar; from one profile, the row goes too.
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.settings"])
        XCTAssertTrue(app.buttons["settings.page.general"].waitForExistence(timeout: 5), "Settings did not open")
        openSettingsPage(app, "Profiles")
        openEditProfile(app, name)
        XCTAssertTrue(
            pressDown(
                app, until: NSPredicate(format: "hasFocus == true AND label CONTAINS 'Delete Profile'"), presses: 30),
            "Edit Profile has no Delete")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "Delete asked nothing")
        focusInDialog(app, "profiles.delete.confirm.destructive")
        XCUIRemote.shared.press(.select)
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: listed)], timeout: 10),
            .completed, "the deleted profile is still listed")
        closeSettingsToSidebar(app)
        if !hadRow {
            XCTAssertEqual(
                XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: profileRow)], timeout: 5),
                .completed, "the sidebar keeps a profile row with one profile left")
        }
        app.terminate()
    }

    /// From Settings > Profiles, Back to Settings' first page and Back again, which closes Settings
    /// back to the sidebar it was opened from. Each press waits for the page before it, or the next
    /// press is dropped.
    @MainActor
    func closeSettingsToSidebar(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCUIRemote.shared.press(.menu)
        let firstPage = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Profiles'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(firstPage).firstMatch.waitForExistence(timeout: 5),
            "Settings' first page after Back in Profiles", file: file, line: line)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            ToolbarPath.waitForSidebar(app), "Settings did not close back to the sidebar", file: file, line: line)
    }

    /// The picture and colour picked in Add Profile are the ones the new profile keeps, and a
    /// change in Edit Profile sticks too. Each choice is its own button: when a whole Form row took
    /// focus, Select ran every button in it and the last one won, so every profile got the book
    /// on grey (docs/bugs/2026-11-15-add-profile-picture-not-taken.md). The choices here are
    /// neither a new profile's own (`ProfileAvatar.next`) nor the last of a row.
    @MainActor
    func testPictureAndColourAreSaved() {
        let name = "Pic \(Int.random(in: 1000...9999))"
        let app = launch(profile: "default", page: "/find")
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        XCTAssertTrue(
            pressDown(app, until: NSPredicate(format: "hasFocus == true AND label == 'Add Profile'"), presses: 60),
            "Add Profile is not in Settings")
        XCUIRemote.shared.press(.select)
        let field = app.textFields["profiles.edit.name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Add Profile has no name field")
        XCUIRemote.shared.press(.select)
        app.typeText(name)
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1.5)

        pick(app, symbol: 3, color: 2)
        XCTAssertTrue(
            pressDown(app, until: NSPredicate(format: "hasFocus == true AND label == 'Add Profile'"), presses: 20),
            "Add Profile's button is not reachable")
        XCUIRemote.shared.press(.select)
        let rows = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'settings.profile.' AND label CONTAINS %@", name))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "the new profile is not listed")

        // Edit Profile reads the saved profile, so it shows what Add Profile stored.
        openEditProfile(app, name)
        expectAvatar(app, symbol: 3, color: 2, "the new profile")
        pick(app, symbol: 6, color: 5)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "Back did not return to Profiles")
        openEditProfile(app, name)
        expectAvatar(app, symbol: 6, color: 5, "the profile after Edit Profile")

        // Tidy up: the profile goes to Recently Deleted, which a fresh install clears.
        deleteOpenedProfile(app, name)
        app.terminate()
    }

    /// Moves focus to the picture and the colour and presses Select on each, as the remote would,
    /// and checks that each took. Focus is followed among the editor's own controls: the page
    /// behind Settings reports focus too, so `moveFocus`'s first focused element can be the page.
    @MainActor
    func pick(_ app: XCUIApplication, symbol: Int, color: Int) {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'profiles.edit.'")).firstMatch
        for identifier in ["profiles.edit.symbol.\(symbol)", "profiles.edit.color.\(color)"] {
            let button = app.buttons[identifier].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), "\(identifier) is not on screen")
            for _ in 0..<16 where !button.hasFocus {
                guard focused.exists else { break }
                let a = focused.frame
                let b = button.frame
                let direction: XCUIRemote.Button =
                    b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
                XCUIRemote.shared.press(direction)
                Thread.sleep(forTimeInterval: 0.4)
            }
            // On main, Down from the name field focused the row of pictures as a whole: a cell with
            // no identifier of the editor's.
            let holder = focused.exists ? focused.identifier : "something that is not one of the editor's controls"
            XCTAssertTrue(button.hasFocus, "focus never reached \(identifier): \(holder) holds it")
            XCUIRemote.shared.press(.select)
            let selected = NSPredicate(format: "isSelected == true")
            XCTAssertEqual(
                XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: selected, object: button)], timeout: 3),
                .completed, "Select on \(identifier) did not choose it")
        }
    }

    /// On Settings > Profiles, opens Edit Profile for the profile named `name`.
    @MainActor
    func openEditProfile(_ app: XCUIApplication, _ name: String) {
        let row = NSPredicate(format: "hasFocus == true AND label CONTAINS %@", name)
        XCTAssertTrue(press(.up, app, until: row) || pressDown(app, until: row, presses: 20), "no row for \(name)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.buttons["profiles.edit.symbol.0"].firstMatch.waitForExistence(timeout: 5), "Edit Profile did not open")
    }

    /// Deletes the profile whose Edit Profile is open, and waits until its row is gone. An app ended
    /// right after the press never ran the delete: on 2026-12-23 the profile stayed, the five places
    /// were taken, and a later test's own profile could not be made.
    @MainActor
    func deleteOpenedProfile(
        _ app: XCUIApplication, _ name: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(
            pressDown(
                app, until: NSPredicate(format: "hasFocus == true AND label CONTAINS 'Delete Profile'"), presses: 30),
            "Edit Profile has no Delete", file: file, line: line)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.alerts.firstMatch.waitForExistence(timeout: 5), "Delete asked nothing", file: file, line: line)
        focusInDialog(app, "profiles.delete.confirm.destructive")
        XCUIRemote.shared.press(.select)
        // Settings' list is back, with the other profiles and without this one.
        XCTAssertTrue(
            app.buttons["settings.addProfile"].firstMatch.waitForExistence(timeout: 10),
            "Edit Profile did not close after the delete", file: file, line: line)
        let row = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'settings.profile.' AND label CONTAINS %@", name)
        ).firstMatch
        XCTAssertTrue(
            row.waitForNonExistence(timeout: 10), "the deleted profile \(name) is still listed", file: file, line: line)
    }

    /// Exactly one picture and one colour are marked chosen, and they are these.
    @MainActor
    func expectAvatar(
        _ app: XCUIApplication, symbol: Int, color: Int, _ what: String, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let symbols = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'profiles.edit.symbol.' AND isSelected == true"))
        let colors = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'profiles.edit.color.' AND isSelected == true"))
        XCTAssertEqual(
            symbols.allElementsBoundByIndex.map(\.identifier), ["profiles.edit.symbol.\(symbol)"],
            "\(what): the chosen picture", file: file, line: line)
        XCTAssertEqual(
            colors.allElementsBoundByIndex.map(\.identifier), ["profiles.edit.color.\(color)"],
            "\(what): the chosen colour", file: file, line: line)
    }

    /// A PIN set in Edit Profile locks the profile: after the app was away (`-WBProfileLockSeconds`)
    /// the picker covers its pages; a wrong PIN says so and keeps them hidden, the right one
    /// brings the page back. The PIN is removed again at the end, and by the teardown however the
    /// test ends: a run that stopped halfway left the profile locked, and every later class that
    /// opened it failed at the picker (docs/bugs/2026-11-15-ui-failed-pin-test-locks-later-classes.md).
    @MainActor
    func testPINLocksAndUnlocks() {
        addTeardownBlock { @MainActor in
            self.launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        let lock = ["-WBProfileLockSeconds", "2"]
        // `none`: a PIN an earlier run left would make Set PIN read Change PIN.
        let app = launch(profile: Self.beta, page: "/find", arguments: lock + ["-WBProfilePIN", "none"])
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let row = NSPredicate(format: "hasFocus == true AND label CONTAINS 'Test \(Self.beta)'")
        XCTAssertTrue(pressDown(app, until: row, presses: 60), "the beta profile is not in Settings")
        XCUIRemote.shared.press(.select)
        // VoiceOver reads each picture colour by name; the swatches had no label (first-time
        // walkthrough, 2026-12-16).
        let blue = app.descendants(matching: .any)["profiles.edit.color.0"].firstMatch
        XCTAssertTrue(blue.waitForExistence(timeout: 5), "Edit Profile has no colours")
        XCTAssertEqual(blue.label, "Blue", "the first colour's spoken name")
        let setPIN = NSPredicate(format: "hasFocus == true AND label == 'Set PIN'")
        XCTAssertTrue(pressDown(app, until: setPIN, presses: 30), "Edit Profile has no Set PIN")
        XCUIRemote.shared.press(.select)
        typePIN(app, "1234")
        typePIN(app, "1234")
        XCTAssertTrue(app.buttons["profiles.edit.changePIN"].waitForExistence(timeout: 5), "the PIN was not set")
        // Focus stays by the lock, on the row Set PIN became; it fell to the name at the top
        // (first-time walkthrough, 2026-12-16).
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true AND label == 'Change PIN'"))
                .firstMatch.waitForExistence(timeout: 5),
            "focus left the lock's rows after Set PIN")
        // Back pops Edit Profile, then the Profiles page; on Settings' first page it closes
        // Settings. Each press waits for the page before it, or the next press is dropped.
        XCUIRemote.shared.press(.menu)
        XCUIRemote.shared.press(.menu)
        let firstPage = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Profiles'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(firstPage).firstMatch.waitForExistence(timeout: 5),
            "Settings' first page after Back in Profiles")
        // Settings closes back to the sidebar it was opened from (DESIGN.md, The sidebar; stage 6b),
        // and Play/Pause, the cycle's last step, returns to the page.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(ToolbarPath.waitForSidebar(app), "Settings did not close back to the sidebar")
        XCUIRemote.shared.press(.playPause)
        expectFocus(app, on: Self.surface, "the page after the sidebar")

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        expectFocus(app, on: "profiles.card.\(Self.beta)", "the locked picker, on the profile's own card", timeout: 10)
        // A slow press: the card's menu, empty while locked, took it (docs/bugs/2027-01-02-slow-select-ignored.md).
        XCUIRemote.shared.press(.select, forDuration: 0.6)
        typePIN(app, "0000")
        XCTAssertTrue(app.descendants(matching: .any)["pin.message"].waitForExistence(timeout: 5), "no Wrong PIN")
        XCTAssertFalse(app.descendants(matching: .any)[Self.surface].isHittable, "the page shows after a wrong PIN")
        typePIN(app, "1234")
        expectFocus(app, on: Self.surface, "the page after the right PIN", timeout: 10)

        // Remove the PIN again, so other tests open the profile without it.
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        XCTAssertTrue(pressDown(app, until: row, presses: 60))
        XCUIRemote.shared.press(.select)
        let remove = NSPredicate(format: "hasFocus == true AND label == 'Remove PIN'")
        XCTAssertTrue(pressDown(app, until: remove, presses: 30), "Edit Profile has no Remove PIN")
        XCUIRemote.shared.press(.select)
        typePIN(app, "1234")
        XCTAssertTrue(app.buttons["profiles.edit.setPIN"].waitForExistence(timeout: 5), "the PIN was not removed")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true AND label == 'Set PIN'"))
                .firstMatch.waitForExistence(timeout: 5),
            "focus left the lock's rows after Remove PIN")
        app.terminate()
    }

    /// Siri never gets past the locked picker (docs/bugs/2026-11-15-siri-past-profile-lock.md): an
    /// intent closed whatever was in front, the locked picker too, and showed the locked profile's
    /// pages. Go to Start Page, run a second after the return as an intent would
    /// (`-WBTestSiriOnReturn`), waits behind the picker and runs once the PIN opened the profile.
    /// The PIN is removed again however it ends.
    @MainActor
    func testSiriWaitsForThePIN() {
        // A launch first: the first launch after an install deletes the Keychain items of profiles,
        // the PIN this test sets included.
        launch(profile: Self.beta).terminate()
        addTeardownBlock { @MainActor in
            self.launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        let app = launch(
            profile: Self.beta, page: "/find",
            arguments: ["-WBProfileLockSeconds", "2", "-WBProfilePIN", "1234", "-WBTestSiriOnReturn", "start"])
        expectFocus(app, on: Self.surface, "the profile's page", timeout: 15)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        expectFocus(app, on: "profiles.card.\(Self.beta)", "the locked picker, on the profile's own card", timeout: 10)
        // Siri's command came a second after the return.
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(
            app.descendants(matching: .any)["profiles.card.\(Self.beta)"].exists,
            "Siri's command closed the locked picker")
        XCTAssertFalse(app.descendants(matching: .any)[Self.surface].isHittable, "the locked profile's page shows")
        XCTAssertFalse(app.descendants(matching: .any)["start.first"].exists, "the start page shows behind no PIN")
        XCUIRemote.shared.press(.select)
        typePIN(app, "1234")
        // The command waited, and runs now: the start page in place of the page.
        XCTAssertTrue(
            app.descendants(matching: .any)["start.first"].waitForExistence(timeout: 10),
            "Siri's command did not run after the PIN")
        app.terminate()
    }

    /// Deleting the open profile opens the default one; with a PIN on the default profile, that
    /// is behind the locked picker on the default profile's card, and its pages show only after
    /// its PIN (docs/bugs/2026-11-10-delete-active-opens-default-without-pin.md: they showed at
    /// once). The default profile's PIN is removed again however the test ends.
    @MainActor
    func testDeletingTheOpenProfileAsksForTheDefaultPIN() {
        // A launch first: the first launch after an install deletes the Keychain items of profiles
        // (`CookieVault`), which would take a PIN set in that launch with them.
        launch(profile: "default").terminate()
        launch(profile: "default", arguments: ["-WBProfilePIN", "2468"]).terminate()
        addTeardownBlock { @MainActor in
            self.launch(profile: "default", arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        let app = launch(profile: Self.gamma, page: "/find")
        expectFocus(app, on: Self.surface, "the test profile's page", timeout: 10)
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let row = NSPredicate(
            format: "hasFocus == true AND label CONTAINS 'Test \(Self.gamma)'")
        XCTAssertTrue(pressDown(app, until: row, presses: 60), "the open profile is not in Settings")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            pressDown(
                app, until: NSPredicate(format: "hasFocus == true AND label CONTAINS 'Delete Profile'"), presses: 30),
            "Edit Profile has no Delete")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "Delete asked nothing")
        focusInDialog(app, "profiles.delete.confirm.destructive")
        XCUIRemote.shared.press(.select)

        expectFocus(app, on: "profiles.card.default", "the locked picker, on the default profile's card", timeout: 15)
        // The default profile opens on its start page (no tabs come back: `-settings.restoreTabs NO`).
        let startPage = app.descendants(matching: .any)["start.first"]
        XCTAssertFalse(startPage.isHittable, "the default profile's start page shows without its PIN")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["pin.pad"].waitForExistence(timeout: 5), "no PIN pad")
        XCTAssertFalse(startPage.isHittable, "the start page shows under the pad")
        typePIN(app, "2468")
        expectFocus(app, on: "start.first", "the default profile's start page after its PIN", timeout: 10)
        app.terminate()
    }

    /// Settings deletes the open profile and a link from outside comes one turn of the main queue
    /// later (`-WBTestDeleteLink`): it opens in the default profile. It opened in the profile being
    /// deleted, which kept its address under Recently Deleted
    /// (docs/bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md).
    @MainActor
    func testLinkBehindADeleteInSettingsOpensInTheNextProfile() {
        let app = launch(
            profile: Self.gamma, page: "/find", arguments: ["-WBTestDeleteLink", server + "/find?from=link"])
        expectFocus(app, on: Self.surface, "the test profile's page", timeout: 10)
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let row = NSPredicate(format: "hasFocus == true AND label CONTAINS 'Test \(Self.gamma)'")
        XCTAssertTrue(pressDown(app, until: row, presses: 60), "the open profile is not in Settings")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            pressDown(
                app, until: NSPredicate(format: "hasFocus == true AND label CONTAINS 'Delete Profile'"), presses: 30),
            "Edit Profile has no Delete")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "Delete asked nothing")
        focusInDialog(app, "profiles.delete.confirm.destructive")
        XCUIRemote.shared.press(.select)
        // Nobody chose the profile that opens, so the screen says it
        // (docs/bugs/2026-12-24-deleting-the-open-profile-says-nothing.md).
        let said = NSPredicate(
            format: "label BEGINSWITH 'Test \(Self.gamma) was deleted. ' AND label ENDSWITH ' is open now.'")
        XCTAssertTrue(
            app.staticTexts.matching(said).firstMatch.waitForExistence(timeout: 15),
            "nothing says that another profile is open")
        // The default profile brings no tab back (`-settings.restoreTabs NO`): without the link it
        // shows its start page.
        expectFocus(app, on: Self.surface, "the link's page in the default profile", timeout: 15)
        app.terminate()
    }

    /// Guest opens from the picker with private tabs only and no favourites; nothing it did is
    /// there when Guest opens again, and the default profile sees none of it.
    @MainActor
    func testGuestLeavesNothing() {
        var app = launch(profile: "guest", page: "/profile-data?set=guest")
        expectReport(where: "Guest wrote its data") { $0["ls"] == "guest" }
        ToolbarPath.raise(app)
        XCTAssertTrue(app.buttons["toolbar.address"].label.hasPrefix("Private"), "a Guest tab is not private")
        choose(app, "toolbar.share")
        let favorite = app.buttons["share.addToFavorites"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 3), "Share has no Add to Favorites")
        XCTAssertFalse(favorite.isEnabled, "Guest can save favorites")
        app.terminate()

        app = launch(profile: "guest", page: "/profile-data")
        let again = expectReport(where: "Guest read again") { _ in true }
        XCTAssertFalse(again.values.contains("guest"), "Guest kept its data: \(again)")
        app.terminate()

        app = launch(profile: "default", page: "/profile-data")
        let main = expectReport(where: "the default profile read") { _ in true }
        XCTAssertFalse(main.values.contains("guest"), "the default profile sees Guest's data: \(main)")
        app.terminate()
    }

    // MARK: Helpers

    static let surface = "browser.surface"

    var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches the app afresh in `profile` (nil: as a normal launch decides), with `page` from
    /// the test server.
    @MainActor
    @discardableResult
    func launch(profile: String?, page: String? = nil, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"] + arguments
        if let profile { app.launchArguments += ["-WBProfile", profile] }
        if let page {
            clearReport()
            app.launchArguments += ["-WBOpenURL", server + page]
        }
        app.launch()
        return app
    }

    /// Forgets the last report, so the next one is the next page's.
    @MainActor
    func clearReport() {
        _ = fetch("/profile-data/report?ls=&idb=&js=cleared")
    }

    /// Waits up to 15 s for a report from `/profile-data` that `accepts`, and returns it.
    @MainActor
    @discardableResult
    func expectReport(
        where what: String, file: StaticString = #filePath, line: UInt = #line,
        accepts: ([String: String]) -> Bool
    ) -> [String: String] {
        let deadline = Date().addingTimeInterval(15)
        var last: [String: String] = [:]
        repeat {
            if let data = fetch("/profile-data/last"),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            {
                last = object.compactMapValues { $0 as? String }
                if last["js"] != "cleared", object["at"] != nil, accepts(last) {
                    return last
                }
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        XCTFail("No report: \(what) (last: \(last)). Is the test server running at \(server)?", file: file, line: line)
        return last
    }

    @MainActor
    func fetch(_ path: String) -> Data? {
        guard let url = URL(string: server + path) else { return nil }
        let done = XCTestExpectation(description: path)
        nonisolated(unsafe) var result: Data?
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            result = data
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        return result
    }

    /// Types `pin` on the pad on screen, key by key, as the remote would.
    @MainActor
    func typePIN(_ app: XCUIApplication, _ pin: String) {
        XCTAssertTrue(app.descendants(matching: .any)["pin.pad"].waitForExistence(timeout: 5), "no PIN pad")
        for digit in pin {
            let key = app.buttons["pin.key.\(digit)"].firstMatch
            moveFocus(app, to: key)
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 0.3)
        }
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor
    func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen")
        moveFocus(app, to: target)
        XCUIRemote.shared.press(.select)
    }

    @MainActor
    func moveFocus(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<24 {
            if target.hasFocus { return }
            guard let from = FocusLook.focused(app) else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(target.identifier) \(target.label)")
    }

    /// On Settings' first page, opens the page whose row starts with `title`.
    @MainActor
    func openSettingsPage(_ app: XCUIApplication, _ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = NSPredicate(format: "hasFocus == true AND (label == %@ OR label BEGINSWITH %@)", title, title + ",")
        XCTAssertTrue(pressDown(app, until: row, presses: 14), "Settings has no \(title) page", file: file, line: line)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor
    func pressDown(_ app: XCUIApplication, until predicate: NSPredicate, presses: Int) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<presses {
            if match.exists { return true }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.3)
        }
        if !match.exists { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        return match.exists
    }

    /// Presses `button`, at most 12 times, until an element matching `predicate` has focus.
    @MainActor
    func press(_ button: XCUIRemote.Button, _ app: XCUIApplication, until predicate: NSPredicate) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<12 {
            if match.exists { return true }
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return match.exists
    }

    /// Right, Left, Down, then Up, until `identifier` has focus in an alert or a dialog.
    @MainActor
    func focusInDialog(_ app: XCUIApplication, _ identifier: String) {
        // An alert's button may not carry its identifier: its label counts too.
        let label = app.buttons[identifier].firstMatch.exists ? app.buttons[identifier].firstMatch.label : "Delete"
        let focused = NSPredicate(format: "hasFocus == true AND (identifier == %@ OR label == %@)", identifier, label)
        let match = app.descendants(matching: .any).matching(focused).firstMatch
        // An alert lays its two buttons side by side, a dialog one under another.
        for button in [XCUIRemote.Button.right, .left, .down, .up] {
            for _ in 0..<6 {
                if match.exists { return }
                XCUIRemote.shared.press(button)
                Thread.sleep(forTimeInterval: 0.4)
            }
        }
        if !match.exists { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(match.exists, "could not move focus to \(identifier)")
    }

    @MainActor
    func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        expectFocus(app, onAnyOf: [identifier], what, timeout: timeout, file: file, line: line)
    }

    @MainActor
    func expectFocus(
        _ app: XCUIApplication, onAnyOf identifiers: Set<String>, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        FocusLook.wait(app, what, timeout: timeout, file: file, line: line) { identifiers.contains($0) }
    }
}
