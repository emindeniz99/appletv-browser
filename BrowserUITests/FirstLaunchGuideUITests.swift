//
//  FirstLaunchGuideUITests.swift
//  BrowserUITests
//
//  The first launch's guide to the remote (C58): a fresh install opens on it over the start page,
//  one press closes it, it does not come back, and Settings > Siri Remote opens the full guide
//  with the same rows. Every other test launch keeps it away with `-WBTestNoRemoteGuide YES`
//  (`TestLaunch.arguments`); these pass `NO` after them, and the last value wins.
//
//  Needs no test server: the guide opens over the start page.
//

import XCTest

nonisolated final class FirstLaunchGuideUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Both new-user walkthroughs (docs/research/2026-12-17-new-user-walkthrough.md, finding 1) had
    /// to find what Play/Pause, a held Select, a held Play/Pause and Back do in Settings. A fresh
    /// install says it on its first screen, with OK focused so one Select goes on to the start page;
    /// the next launch opens on the start page; Settings > Siri Remote has the full guide first.
    @MainActor
    func testTheGuideShowsOnceAndSettingsOpensItAgain() {
        let app = launch(fresh: true)
        let ok = app.buttons["remoteGuide.ok"]
        XCTAssertTrue(ok.waitForExistence(timeout: 10), "a fresh install did not open on the guide to the remote")
        for name in ["Play / Pause", "Hold Select", "Hold Play / Pause", "Back"] {
            XCTAssertTrue(
                app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
                    .exists,
                "the guide does not name \(name)")
        }
        XCTAssertTrue(
            ToolbarPath.waitForFocus(on: ok, timeout: 5), "OK is not focused, so one Select does not close it")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(ok.waitForNonExistence(timeout: 5), "OK did not close the guide")
        FocusLook.wait(app, "the start page after the guide", timeout: 5) { $0 == "start.first" }

        // The device remembers it: the next launch, the same install, opens on the start page.
        let again = launch(fresh: false)
        FocusLook.wait(again, "the start page on the second launch", timeout: 10) { $0 == "start.first" }
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(again.buttons["remoteGuide.ok"].exists, "the guide came back on the second launch")

        // Found again where its last line says: the first row of Settings > Siri Remote.
        ToolbarPath.openSettings(again)
        let page = NSPredicate(
            format: "hasFocus == true AND (label == 'Siri Remote' OR label BEGINSWITH 'Siri Remote,')")
        XCTAssertTrue(press(.down, again, until: page), "Settings has no Siri Remote page")
        XCUIRemote.shared.press(.select)
        let row = NSPredicate(format: "hasFocus == true AND label == 'Remote Controls Guide'")
        XCTAssertTrue(
            again.descendants(matching: .any).matching(row).firstMatch.waitForExistence(timeout: 5),
            "Siri Remote does not open on its Remote Controls Guide row")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(again.buttons["controlsGuide.done"].waitForExistence(timeout: 5), "the row opened no guide")
        XCTAssertTrue(
            again.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Hold Play / Pause'"))
                .firstMatch.exists,
            "the full guide lacks a row the first launch showed")
    }

    /// Back on the guide closes it and stays in the app: on the start page of the only tab Back
    /// leaves the app (`BackPress`), and a new user who backs out of the guide must not land on
    /// the Home Screen.
    @MainActor
    func testBackClosesTheGuideAndStaysInTheApp() {
        let app = launch(fresh: true)
        let ok = app.buttons["remoteGuide.ok"]
        XCTAssertTrue(ok.waitForExistence(timeout: 10), "a fresh install did not open on the guide to the remote")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(ok.waitForNonExistence(timeout: 5), "Back did not close the guide")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(app.state, .runningForeground, "Back on the guide left the app")
        FocusLook.wait(app, "the start page after Back on the guide", timeout: 5) { $0 == "start.first" }
    }

    /// Play/Pause on the guide closes it and does what its first row says, as if the guide were not
    /// there (owner, 2026-11-12, for the Settings guide): the first press a new user tries is not lost.
    @MainActor
    func testPlayPauseClosesTheGuideAndTakesItsStep() {
        let app = launch(fresh: true)
        let ok = app.buttons["remoteGuide.ok"]
        XCTAssertTrue(ok.waitForExistence(timeout: 10), "a fresh install did not open on the guide to the remote")
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(ok.waitForNonExistence(timeout: 5), "Play/Pause did not close the guide")
        XCTAssertTrue(
            ToolbarPath.waitForFocus(on: app.descendants(matching: .any)["toolbar.address"].firstMatch, timeout: 5)
                || ToolbarPath.waitForSidebar(app),
            "Play/Pause closed the guide but took no step of its cycle")
    }

    /// Launches the app with the guide allowed. `fresh`: also as if this install had never shown it
    /// (`-remoteGuide.shown NO`, which outranks the device's stored value for this launch only), so
    /// the test does not depend on the runner's fresh install.
    @MainActor
    private func launch(fresh: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBTestNoRemoteGuide", "NO",
            ]
            + (fresh ? ["-remoteGuide.shown", "NO"] : [])
        app.launch()
        return app
    }

    @MainActor
    private func press(_ button: XCUIRemote.Button, _ app: XCUIApplication, until predicate: NSPredicate) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<14 {
            if match.exists { return true }
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return match.exists
    }
}
