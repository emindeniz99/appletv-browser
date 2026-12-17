//
//  TapToClickUITests.swift
//  BrowserUITests
//
//  Settings > Siri Remote > Tap to Click beyond the page (owner, 2026-11-15): a light tap on the
//  clickpad activates the focused control in the toolbar, the sidebar, menus and panels, and
//  clicks the page, but not while the page's own media plays. The simulator sends no clickpad
//  touches (XCUIRemote and axe cannot), so each tap comes from agent access's `key tap`, which runs
//  one through the same timing rule and the same dispatch as a touch on the clickpad would
//  (`TapToClickInput.testTap`). What it cannot show is the touch itself: whether the window's
//  recognizer gets the clickpad's touches on every screen needs the TV (device checklist 22c).
//
//  Needs the test server, as FocusTransitions does (`mise run ui:only` starts one).
//

import BrowserRemote
import XCTest

nonisolated final class TapToClickUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The toolbar's address field is a SwiftUI button: a tap opens the search screen, as Select
    /// does.
    @MainActor
    func testTapActivatesTheToolbar() async throws {
        let (app, phone) = try await launch(page: "/find")
        defer { phone.close() }
        ToolbarPath.raise(app)
        let error = await tap(phone)
        XCTAssertNil(error, "the tap did nothing on the toolbar")
        XCTAssertTrue(
            app.searchFields.firstMatch.waitForExistence(timeout: 5) || app.keyboards.firstMatch.exists,
            "a tap on the toolbar's address did not open the search screen")
    }

    /// The sidebar's rows are list cells: a tap on Settings opens Settings, and a tap on one of its
    /// rows opens that page, as Select does. A tap on a switch row turns it.
    @MainActor
    func testTapActivatesSidebarAndSettingsRows() async throws {
        let (app, phone) = try await launch(page: "/find")
        defer { phone.close() }
        ToolbarPath.openSidebar(app)
        let settings = app.buttons["sidebar.settings"]
        moveInSidebar(app, to: settings)
        var error = await tap(phone)
        XCTAssertNil(error, "the tap did nothing on the sidebar's Settings row")
        XCTAssertTrue(app.buttons["settings.page.general"].waitForExistence(timeout: 5), "Settings did not open")

        // A row that pushes a page: Siri Remote.
        let siriRemote = app.buttons["settings.page.siriRemote"]
        XCTAssertTrue(pressDown(app, until: siriRemote, presses: 20), "Settings has no Siri Remote page")
        error = await tap(phone)
        XCTAssertNil(error, "the tap did nothing on a Settings row")
        let snap = app.descendants(matching: .any).matching(identifier: "settings.snapToLinks").firstMatch
        XCTAssertTrue(
            snap.waitForExistence(timeout: 5), "a tap on Siri Remote did not open its page (\(focusedLabel(app)))")
        XCTAssertTrue(pressDown(app, until: snap, presses: 16), "Siri Remote has no Snap to Links")
        let before = snap.value as? String
        error = await tap(phone)
        XCTAssertNil(error, "the tap did nothing on a switch")
        XCTAssertTrue(waitForValue(snap, notEqualTo: before), "a tap did not turn Snap to Links")
        // Put it back.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitForValue(snap, equalTo: before), "Select did not turn Snap to Links back")
    }

    /// The page menu's rows are SwiftUI buttons: the toolbar's page menu button opens it on a tap,
    /// and a tap on Find on Page shows the find bar.
    @MainActor
    func testTapActivatesThePageMenu() async throws {
        let (app, phone) = try await launch(page: "/find")
        defer { phone.close() }
        ToolbarPath.raise(app)
        let pageMenu = app.buttons["toolbar.pageMenu"]
        moveFocus(app, to: pageMenu)
        var error = await tap(phone)
        XCTAssertNil(error, "the tap did nothing on the page menu button")
        let find = app.buttons["page.find"]
        XCTAssertTrue(find.waitForExistence(timeout: 5), "a tap did not open the page menu")
        moveFocus(app, to: find)
        error = await tap(phone)
        XCTAssertNil(error, "the tap did nothing on Find on Page")
        XCTAssertTrue(find.waitForNonExistence(timeout: 5), "a tap on Find on Page left the page menu open")
    }

    /// On a page, with the pointer, a tap clicks; while the page's audio plays it does not, so a
    /// resting thumb cannot pause a film; once the audio is paused, taps click again.
    @MainActor
    func testTapClicksThePageOnlyWhileItsMediaIsPaused() async throws {
        let (app, phone) = try await launch(page: "/audio?autoplay=1&clicks=1&pause=8")
        defer { phone.close() }
        let playing = app.buttons.matching(NSPredicate(format: "label == 'Pause'")).firstMatch
        XCTAssertTrue(playing.waitForExistence(timeout: 5), "the audio did not start")
        let error = await tap(phone)
        XCTAssertNotNil(error, "a tap acted on the page while its audio played")
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(clicks(app, 0).exists, "a tap clicked the page while its audio played")
        XCTAssertTrue(playing.exists, "the audio stopped")

        // The page pauses it after 8 s; its control then reads Play (as does the page's big button).
        XCTAssertTrue(playing.waitForNonExistence(timeout: 12), "the page did not pause its audio")
        try await Task.sleep(for: .seconds(1))
        let again = await tap(phone)
        XCTAssertNil(again, "a tap did nothing on the page with its audio paused")
        XCTAssertTrue(clicks(app, 1).waitForExistence(timeout: 5), "a tap did not click the page once paused")
    }

    /// The setting stays the switch: off, a tap does nothing anywhere, here on the toolbar.
    @MainActor
    func testTapDoesNothingWithTheSettingOff() async throws {
        let (app, phone) = try await launch(page: "/find", tapToClick: false)
        defer { phone.close() }
        ToolbarPath.raise(app)
        let error = await tap(phone)
        XCTAssertEqual(error?.hasPrefix("Tap to Click is off"), true, "unexpected answer: \(error ?? "none")")
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(app.searchFields.firstMatch.exists, "a tap with the setting off opened the search screen")
        XCTAssertTrue(app.buttons["toolbar.address"].hasFocus, "focus left the toolbar's address")
    }

    /// The timing rule holds beyond the page: a tap right after a press is the thumb settling, not
    /// a tap (`TapToClick.quietAfterPress`).
    @MainActor
    func testTapRightAfterAPressDoesNothing() async throws {
        let (app, phone) = try await launch(page: "/find")
        defer { phone.close() }
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.right)
        let error = await tap(phone, settle: false)
        XCTAssertEqual(error?.hasPrefix("not a tap"), true, "a tap right after a press counted: \(error ?? "none")")
        XCTAssertFalse(app.searchFields.firstMatch.waitForExistence(timeout: 1), "the tap opened something")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches the app on `page`, with agent access and Tap to Click on (or off), Pointer mode,
    /// and connects the test phone that sends the taps.
    @MainActor
    private func launch(page: String, tapToClick: Bool = true) async throws -> (XCUIApplication, PhoneClient) {
        let secret = RemotePairing.generate()
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.pointerMode", "pointer",
                "-settings.tapToClick", tapToClick ? "YES" : "NO", "-WBPhoneRemoteSecret",
                Base64URL.encode(secret.secret), "-WBAgentAccess", "YES", "-WBOpenURL", server + page,
            ] + PhoneClient.portArguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let surface = app.descendants(matching: .any)["browser.surface"].firstMatch
        XCTAssertTrue(ToolbarPath.waitForFocus(on: surface, timeout: 10), "the page did not open")
        try await Task.sleep(for: .seconds(1.5))
        var client: PhoneClient?
        for _ in 0..<10 where client == nil {
            client = await PhoneClient.connect(secret)
            if client == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        return (app, try XCTUnwrap(client, "the test phone could not connect"))
    }

    /// One tap through agent access, after the quiet time that follows a press (`settle`); nil
    /// when it did something, else the app's reason.
    @MainActor
    private func tap(_ phone: PhoneClient, settle: Bool = true) async -> String? {
        if settle { try? await Task.sleep(for: .milliseconds(700)) }
        await phone.send(["t": "key", "key": "tap", "settle": 0.5])
        let answer = await phone.next("ui", timeout: 10)
        XCTAssertNotNil(answer, "no answer to the tap")
        let error = answer?["error"] as? String
        if let error { print("Tap answered \(error); the screen:\n\(answer?["text"] as? String ?? "")") }
        return error
    }

    @MainActor
    private func clicks(_ app: XCUIApplication, _ count: Int) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == 'Clicks: \(count)'")).firstMatch
    }

    @MainActor
    private func focusedLabel(_ app: XCUIApplication) -> String {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        return focused.exists ? "\(focused.identifier) \(focused.label)" : "nothing focused"
    }

    @MainActor
    private func waitForValue(_ element: XCUIElement, equalTo value: String?) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        repeat {
            if (element.value as? String) == value { return true }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        return false
    }

    @MainActor
    private func waitForValue(_ element: XCUIElement, notEqualTo value: String?) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        repeat {
            if (element.value as? String) != value { return true }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        return false
    }

    /// Down until `target` has focus, at most `presses` times.
    @MainActor
    private func pressDown(_ app: XCUIApplication, until target: XCUIElement, presses: Int) -> Bool {
        for _ in 0..<presses {
            if ToolbarPath.hasFocus(app, target) { return true }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.3)
        }
        return ToolbarPath.hasFocus(app, target)
    }

    /// Up or Down in the open sidebar until `target` has focus.
    @MainActor
    private func moveInSidebar(_ app: XCUIApplication, to target: XCUIElement) {
        XCTAssertTrue(target.waitForExistence(timeout: 3), "\(target) is not in the sidebar")
        for _ in 0..<24 {
            if ToolbarPath.hasFocus(app, target) { return }
            guard let from = FocusLook.focusedCell(app) ?? FocusLook.focusedSwitchSegment(app) else { break }
            XCUIRemote.shared.press(target.frame.midY > from.frame.midY ? .down : .up)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(ToolbarPath.hasFocus(app, target), "could not move focus to \(target)")
    }

    /// Arrows towards `target` until it has focus.
    @MainActor
    private func moveFocus(_ app: XCUIApplication, to target: XCUIElement) {
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(target) is not on screen")
        for _ in 0..<24 {
            if target.hasFocus { return }
            let from = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
            guard from.exists else { break }
            let (a, b) = (from.frame, target.frame)
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(target.identifier)")
    }
}
