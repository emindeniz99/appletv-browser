//
//  KeyboardModeTests.swift
//  BrowserUITests
//
//  This Site > Pointer Mode > Keyboard (C7): on a site with its own TV or keyboard layout the
//  remote's arrows and Select reach the page as keys, and the remote still gets out: Play/Pause
//  raises the toolbar, Back stays the browser's, and a held Select switches the page to the
//  pointer. The `/keys` page lists every key it gets with isTrusted (docs/test-pages.md, 52). How
//  a held arrow's repeat feels is a TV check (docs/device-checklist.md).
//

import XCTest

nonisolated final class KeyboardModeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The arrows and Select arrive as the keys a TV layout reads (key, keyCode), each keydown
    /// with its keyup, Enter at the focused button. With Trusted Clicks on WebKit presses them:
    /// the page sees trusted events, and Enter clicks the focused button as a keyboard's would.
    @MainActor
    func testArrowsAndSelectReachThePageAsTrustedKeys() {
        let app = KeysPage.launch(query: "?focus=button", arguments: ["-settings.trustedClicks", "YES"])
        chooseKeyboard(app)
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.right)
        let arrows = KeysPage.waitForEvents { Self.keyups($0).count >= 2 }
        XCTAssertEqual(Self.runs(Self.keydowns(arrows), "key"), ["ArrowDown", "ArrowRight"], "\(arrows)")
        XCTAssertEqual(Self.runs(Self.keydowns(arrows), "keyCode"), ["40", "39"], "\(arrows)")
        XCTAssertEqual(Self.runs(Self.keyups(arrows), "key"), ["ArrowDown", "ArrowRight"], "\(arrows)")
        XCTAssertEqual(Set(arrows.map { $0["trusted"] }), ["true"], "WebKit's keys arrived untrusted: \(arrows)")
        XCUIRemote.shared.press(.select)
        let enter = KeysPage.waitForEvents { $0.contains { $0["event"] == "keyup" && $0["key"] == "Enter" } }
        XCTAssertTrue(
            enter.contains { $0["event"] == "keydown" && $0["key"] == "Enter" && $0["keyCode"] == "13" },
            "Select sent no Enter: \(enter)")
        XCTAssertNotNil(
            KeysPage.waitForState { $0["clicks"] == "1" },
            "Enter on the focused button did not click it: \(KeysPage.pageState())")
    }

    /// The script route, with Trusted Clicks off: the same keys and codes, untrusted, Enter with
    /// the keypress older pages submit on. The pointer, hidden in the middle of the screen, is over
    /// the button: the `field` run of the probe (docs/research/2026-12-18-key-delivery.md) showed
    /// that Select clicks nothing there, so the click is Enter's.
    @MainActor
    func testTheScriptRouteSendsTheSameKeysUntrusted() {
        let app = KeysPage.launch(query: "?focus=button", arguments: ["-settings.trustedClicks", "NO"])
        chooseKeyboard(app)
        XCUIRemote.shared.press(.up)
        XCUIRemote.shared.press(.select)
        let seen = KeysPage.waitForEvents { $0.contains { $0["event"] == "keyup" && $0["key"] == "Enter" } }
        XCTAssertEqual(Self.runs(Self.keydowns(seen), "keyCode"), ["38", "13"], "\(seen)")
        XCTAssertTrue(seen.contains { $0["event"] == "keypress" && $0["key"] == "Enter" }, "no keypress: \(seen)")
        XCTAssertEqual(Set(seen.map { $0["target"] }), ["b"], "the keys missed the focused button: \(seen)")
        XCTAssertEqual(Set(seen.map { $0["trusted"] }), ["false"], "\(seen)")
        // WebKit runs a button's Enter default for untrusted keys too (measured 2026-12-18).
        XCTAssertNotNil(
            KeysPage.waitForState { $0["clicks"] == "1" },
            "the scripted Enter did not click the focused button: \(KeysPage.pageState())")
    }

    /// A held arrow repeats. By script it is a keyboard's repeat: keydowns with `repeat` set and
    /// one keyup at the release. WebKit's press is a keydown and a keyup at once, so there each
    /// repeat is a whole press (docs/roadmap/candidates/c07-key-mode-site.md).
    @MainActor
    func testHeldArrowRepeats() {
        let app = KeysPage.launch(query: "?focus=button&prevent=1", arguments: ["-settings.trustedClicks", "NO"])
        chooseKeyboard(app)
        XCUIRemote.shared.press(.down, forDuration: 1.5)
        let seen = KeysPage.waitForEvents { Self.keyups($0).count >= 1 }
        let downs = Self.keydowns(seen)
        XCTAssertGreaterThanOrEqual(downs.count, 3, "a held Down did not repeat: \(seen)")
        XCTAssertEqual(downs.first?["repeat"], "false", "\(seen)")
        XCTAssertEqual(Set(downs.dropFirst().map { $0["repeat"] }), ["true"], "\(seen)")
        XCTAssertEqual(
            Self.keyups(seen).map { $0["key"] }, ["ArrowDown"], "a held arrow let go more than once: \(seen)")
    }

    /// The remote's way out: Play/Pause raises the toolbar and never reaches the page as a key;
    /// Back takes it down again; a held Select switches the page to the pointer, and the arrows
    /// stop being keys.
    @MainActor
    func testTheRemoteStillGetsOut() {
        let app = KeysPage.launch(query: "?focus=button")
        chooseKeyboard(app)
        XCUIRemote.shared.press(.playPause)
        FocusLook.wait(app, "the toolbar after Play/Pause", timeout: 5) { $0 == "toolbar.address" }
        XCUIRemote.shared.press(.menu)
        FocusLook.wait(app, "the page after Back", timeout: 5) { $0 == KeysPage.surface }
        XCTAssertEqual(KeysPage.events().count, 0, "Play/Pause or Back reached the page: \(KeysPage.events())")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(
            KeysPage.events().filter { $0["event"] == "keydown" && $0["key"] == "ArrowDown" }.count, 0,
            "Down still went to the page after a held Select: \(KeysPage.events())")
    }

    // MARK: Helpers

    /// This Site's Pointer Mode, from the page menu: Keyboard. Focus goes back to the page.
    @MainActor
    private func chooseKeyboard(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        choose(app, "toolbar.pageMenu")
        choose(app, "page.pointerMode")
        choose(app, "page.sitePointerMode.keys")
        // The site keeps Keyboard after a relaunch, so the next test on `/keys` (PointerFadeTests)
        // would get keys where it expects the pointer. Choosing what Default gives forgets the
        // site's choice; a teardown block runs after a failed test too.
        addTeardownBlock { @MainActor in
            ToolbarPath.raise(app)
            self.choose(app, "toolbar.pageMenu")
            self.choose(app, "page.pointerMode")
            self.choose(app, "page.sitePointerMode.smartFocus")
        }
        // The menu closes onto the toolbar; Back takes it down to the page.
        Thread.sleep(forTimeInterval: 1)
        if FocusLook.focused(app)?.identifier != KeysPage.surface { XCUIRemote.shared.press(.menu) }
        FocusLook.wait(app, "the page after Keyboard", timeout: 5) { $0 == KeysPage.surface }
        // The page's focus stays where it was: the button the page focused at load.
        _ = KeysPage.state(reset: true)
    }

    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen")
        for _ in 0..<24 where !target.hasFocus {
            guard let from = FocusLook.focused(app) else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(identifier)")
        XCUIRemote.shared.press(.select)
    }

    /// The page's (not the frame's) events of one type, in the page's order.
    private static func events(_ type: String, _ all: [[String: String]]) -> [[String: String]] {
        all.filter { $0["event"] == type && $0["where"] == "page" }
            .sorted { Int($0["seq"] ?? "") ?? 0 < Int($1["seq"] ?? "") ?? 0 }
    }

    /// `field` of each event, a run of the same value once: on a loaded Mac a press can arrive
    /// as a short hold, which repeats (docs/testing.md).
    private static func runs(_ events: [[String: String]], _ field: String) -> [String] {
        events.compactMap { $0[field] }.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }

    private static func keydowns(_ all: [[String: String]]) -> [[String: String]] { events("keydown", all) }
    private static func keyups(_ all: [[String: String]]) -> [[String: String]] { events("keyup", all) }
}
