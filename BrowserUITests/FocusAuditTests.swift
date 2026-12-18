//
//  FocusAuditTests.swift
//  BrowserUITests
//
//  The focus audit of 2026-11-16 (main 50b06fed, tvOS 27.2 simulator): the places where a press
//  went nowhere, landed on the wrong item, or left focus on something dimmed. The rule each test
//  holds is tvOS's, as Apple's own apps behave (DESIGN.md, Focus): a press moves focus to the
//  nearest item that way; closing returns to the opener; focus never stays on something dimmed,
//  hidden or gone; a shelf remembers the item you left.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200` from the
//  repository (TEST_RUNNER_WB_SERVER overrides the address; `mise run ui:only` starts one).
//  Simulator only. See docs/testing.md.
//

import XCTest

nonisolated final class FocusAuditTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    static let surface = "browser.surface"

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches the app afresh with one tab on `page` from the test server (or what `arguments`
    /// open), no hints, and the touch surface moving the pointer unless `smartFocus`.
    @MainActor
    @discardableResult
    private func launch(page: String?, smartFocus: Bool = false, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        let surface = smartFocus ? [] : ["-settings.pointerMode", "pointer"]
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"] + surface
            + PhoneClient.portArguments
            + arguments
        if let page { app.launchArguments += ["-WBOpenURL", server + page] }
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        if page != nil {
            expectFocus(app, on: Self.surface, "the page after launch", timeout: 10)
            Thread.sleep(forTimeInterval: 1.5)
        }
        return app
    }

    /// Moves focus to the element with `identifier` and selects it.
    @MainActor
    private func choose(
        _ app: XCUIApplication, _ identifier: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen", file: file, line: line)
        moveFocus(app, to: target, file: file, line: line)
        XCUIRemote.shared.press(.select)
    }

    /// Presses arrows toward `target` until it has focus.
    @MainActor
    private func moveFocus(
        _ app: XCUIApplication, to target: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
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
        XCTAssertTrue(
            target.hasFocus, "could not move focus to \(target.identifier) \(target.label)", file: file, line: line)
    }

    /// Presses `button`, at most `presses` times, until an element matching `predicate` has focus.
    @MainActor
    private func press(
        _ button: XCUIRemote.Button, _ app: XCUIApplication, until predicate: NSPredicate, presses: Int = 20
    ) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<presses {
            if match.exists { return true }
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return match.exists
    }

    /// On Settings' first page, opens the page whose row starts with `title`.
    @MainActor
    private func openSettingsPage(_ app: XCUIApplication, _ title: String) {
        let row = NSPredicate(format: "hasFocus == true AND (label == %@ OR label BEGINSWITH %@)", title, title + ",")
        XCTAssertTrue(
            press(.up, app, until: row, presses: 12) || press(.down, app, until: row, presses: 16),
            "Settings has no \(title) page")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        FocusLook.wait(app, what, timeout: timeout, file: file, line: line) { $0 == identifier }
    }

    /// Waits until the focused element's label matches `predicate` (rows with no identifier).
    @MainActor
    @discardableResult
    private func expectFocusedLabel(
        _ app: XCUIApplication, _ what: String, timeout: TimeInterval = 5, file: StaticString = #filePath,
        line: UInt = #line, accepts: @escaping (String) -> Bool
    ) -> String {
        FocusLook.wait(
            app, what, timeout: timeout, file: file, line: line, identifier: { FocusLook.focused($0)?.label },
            accepts: accepts)
    }

    @MainActor
    private func ringLabel(_ app: XCUIApplication) -> String {
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        return ring.exists ? ring.label : ""
    }

    @MainActor
    private func expectRing(
        _ app: XCUIApplication, _ label: String, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: ring)
        XCTAssertEqual(
            XCTWaiter().wait(for: [match], timeout: 5), .completed,
            "\(what): the ring is on '\(ringLabel(app))', not '\(label)'", file: file, line: line)
    }

    // MARK: 1. History: Down from Clear History returns to the list

    /// Up from a History row lands on Clear History, at the header's trailing end. A list panel's
    /// content is a 1160 pt column on the leading side, so nothing lay under the button and Down
    /// did nothing: only Back left it, and Back closes History. Down goes back to the list.
    @MainActor
    func testHistoryDownFromClearHistoryReturnsToTheList() {
        let app = launch(page: "/find")
        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.history"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Find on Page'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "History lists no page")
        moveFocus(app, to: row)
        XCUIRemote.shared.press(.up)
        expectFocus(app, on: "history.clear.destructive", "Clear History after Up from the first row")
        XCUIRemote.shared.press(.down)
        expectFocusedLabel(app, "a History row after Down from Clear History") { $0.contains("Find on Page") }
    }
}

// MARK: 2. Toolbar: focus leaves a control that just dimmed

extension FocusAuditTests {
    /// Back until the first page dims Back, and Forward until the last dims Forward. Focus stayed
    /// on the dimmed button, where Select does nothing; it moves to the nearest control that
    /// applies (DESIGN.md, Focus: never on something dimmed).
    @MainActor
    func testToolbarFocusLeavesBackAndForwardWhenTheyDim() {
        let app = launch(page: "/link-actions", smartFocus: true)
        expectRing(app, "Target one", "the ring starts on the first link")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Link target one"), "the link did not open")
        ToolbarPath.raise(app)
        choose(app, "toolbar.back")
        expectEnabledControl(app, notOn: "toolbar.back", "the toolbar after Back reached the first page")
        choose(app, "toolbar.forward")
        expectEnabledControl(app, notOn: "toolbar.forward", "the toolbar after Forward reached the last page")
    }

    /// Focus is on a toolbar control other than `dimmed`, and that control applies.
    @MainActor
    private func expectEnabledControl(
        _ app: XCUIApplication, notOn dimmed: String, _ what: String, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        FocusLook.wait(app, what, timeout: 5, file: file, line: line) { $0.hasPrefix("toolbar.") && $0 != dimmed }
        XCTAssertEqual(
            FocusLook.focused(app)?.isEnabled, true, "\(what): focus is on a dimmed control", file: file, line: line)
    }
}

// MARK: 3. Back to a tab: the page's highlight is where it was

extension FocusAuditTests {
    /// The toolbar's New Tab, then Back on the new tab: the opener comes back with the highlight
    /// on the link it was on, as after the toolbar, the sidebar or the QR code. It went to the
    /// page's first link.
    @MainActor
    func testHighlightComesBackAfterANewTabFromTheToolbar() {
        let app = launch(page: "/link-actions", smartFocus: true)
        expectRing(app, "Target one", "the ring starts on the first link")
        let second = ringBelowFirst(app)
        ToolbarPath.raise(app)
        choose(app, "toolbar.newTab")
        expectFocus(app, on: "start.first", "the new tab's start page")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the opener after Back on the new tab")
        expectRing(app, at: second, "the opener after Back on the new tab")
    }

    /// Down from the first link to the second (its name is in a web component's shadow root, so
    /// the ring may have none): the ring's frame there.
    @MainActor
    private func ringBelowFirst(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> CGRect {
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        let first = ring.frame
        XCUIRemote.shared.press(.down)
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, !(ring.exists && ring.frame.minY > first.maxY) { Thread.sleep(forTimeInterval: 0.25) }
        XCTAssertTrue(
            ring.exists && ring.frame.minY > first.maxY, "Down did not move the ring to the second link", file: file,
            line: line)
        return ring.frame
    }

    /// The ring is shown at `frame`, give or take its animation.
    @MainActor
    private func expectRing(
        _ app: XCUIApplication, at frame: CGRect, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        let deadline = Date().addingTimeInterval(5)
        func there() -> Bool {
            ring.exists && abs(ring.frame.midY - frame.midY) < 8 && abs(ring.frame.midX - frame.midX) < 8
        }
        while Date() < deadline, !there() { Thread.sleep(forTimeInterval: 0.25) }
        XCTAssertTrue(
            there(),
            "\(what): the ring is at \(ring.exists ? "\(ring.frame) on '\(ring.label)'" : "nowhere"), not at \(frame)",
            file: file, line: line)
    }

    /// The link menu's Open in New Tab, then Back on the new tab's first page: the same.
    @MainActor
    func testHighlightComesBackAfterOpenInNewTab() {
        let app = launch(page: "/link-actions", smartFocus: true)
        expectRing(app, "Target one", "the ring starts on the first link")
        let second = ringBelowFirst(app)
        XCUIRemote.shared.press(.select, forDuration: 0.7)
        let open = app.buttons["Open in New Tab"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5), "holding Select on a link opened no link menu")
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: open)
        XCTAssertEqual(
            XCTWaiter().wait(for: [focused], timeout: 3), .completed, "focus did not start on Open in New Tab")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            ToolbarPath.waitForTitle(app, containing: "Link target two"), "the new tab did not open the second link")
        expectFocus(app, on: Self.surface, "the new tab's page")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Link actions"), "Back did not return to the opener")
        expectRing(app, at: second, "the opener after Back on the new tab")
    }
}

// MARK: 4. Pair a Phone: Down from the network choice lands on Done

extension FocusAuditTests {
    /// Down from This Network landed on Forget All Phones, the destructive button, because it
    /// lies under the wide choices' middle. Down lands on Done, under their leading edge, and the
    /// destructive button is the last one reached.
    @MainActor
    func testPairAPhoneDownFromTheNetworkLandsOnDone() {
        let app = launch(page: "/find", arguments: ["-settings.phoneRemote", "NO"])
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Phone Remote")
        let pair = NSPredicate(
            format: "hasFocus == true AND (label == 'Pair a Phone' OR label BEGINSWITH 'Pair a Phone,')")
        XCTAssertTrue(press(.down, app, until: pair, presses: 6), "Phone Remote has no Pair a Phone row")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["phoneRemote.done"].waitForExistence(timeout: 5), "Pair a Phone showed no code")
        let network = app.buttons["phoneRemote.network.home"].firstMatch
        moveFocus(app, to: network)
        XCUIRemote.shared.press(.down)
        expectFocus(app, on: "phoneRemote.done", "Down from This Network")
        // Turn Off puts the remote back as the test found it.
        choose(app, "phoneRemote.turnOff")
        XCTAssertTrue(app.buttons["Turn On"].waitForExistence(timeout: 5), "Turn Off left the remote on")
    }
}

// MARK: 5. Up then Down comes back to the item left

extension FocusAuditTests {
    /// All Tabs: Up from the first card reaches the header; Down comes back to that card, not to
    /// the current tab's, as a tvOS shelf remembers the item you left.
    @MainActor
    func testAllTabsUpThenDownReturnsToTheCardLeft() {
        let app = launch(page: "/find")
        ToolbarPath.raise(app)
        choose(app, "toolbar.newTab")
        expectFocus(app, on: "start.first", "the new tab's start page")
        ToolbarPath.raise(app)
        choose(app, "toolbar.allTabs")
        let cards = app.buttons.matching(identifier: "tabs.card")
        XCTAssertTrue(cards.element(boundBy: 1).waitForExistence(timeout: 5), "All Tabs shows no second card")
        let first = cards.element(boundBy: 0)
        moveFocus(app, to: first)
        XCUIRemote.shared.press(.up)
        FocusLook.wait(app, "the header after Up from the first card", timeout: 5) { $0 != "tabs.card" }
        XCUIRemote.shared.press(.down)
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: first)
        XCTAssertEqual(
            XCTWaiter().wait(for: [back], timeout: 5), .completed,
            "Down from the header did not return to the card left: \(FocusLook.focused(app)?.label ?? "nothing")")
    }

    /// The start page: Up from the first favourite reaches the toolbar's address; Down comes back
    /// to that favourite. It landed on the one nearest the address's middle.
    @MainActor
    func testStartPageUpThenDownReturnsToTheItemLeft() {
        let app = launch(page: "/find")
        ToolbarPath.raise(app)
        choose(app, "toolbar.newTab")
        expectFocus(app, on: "start.first", "the new tab's start page")
        let label = FocusLook.focused(app)?.label ?? ""
        XCUIRemote.shared.press(.up)
        expectFocus(app, on: "toolbar.address", "the address after Up from the first favourite")
        XCUIRemote.shared.press(.down)
        expectFocus(app, on: "start.first", "the favourite left (\(label)) after Down from the address")
    }
}

// MARK: 6a. The PIN pad: Down from 7 reaches 0

extension FocusAuditTests {
    /// The PIN pad: Down from 7 reaches 0, the nearest key below; it did nothing, since the cell
    /// under 7 is empty. 0 stays under 8.
    @MainActor
    func testPINPadDownFromSevenReachesZero() {
        let beta = "aaaaaaa2"
        // The first launch after an install deletes the Keychain items of profiles.
        launch(page: nil, arguments: ["-WBProfile", beta, "-WBProfilePIN", "none"]).terminate()
        let app = launch(page: "/find", arguments: ["-WBProfile", beta])
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let row = NSPredicate(format: "hasFocus == true AND label CONTAINS 'Test \(beta)'")
        XCTAssertTrue(press(.down, app, until: row, presses: 40), "the beta profile is not in Settings")
        XCUIRemote.shared.press(.select)
        let setPIN = NSPredicate(format: "hasFocus == true AND label == 'Set PIN'")
        XCTAssertTrue(press(.down, app, until: setPIN, presses: 30), "Edit Profile has no Set PIN")
        XCUIRemote.shared.press(.select)
        let seven = app.buttons["pin.key.7"].firstMatch
        XCTAssertTrue(seven.waitForExistence(timeout: 5), "no PIN pad")
        moveFocus(app, to: seven)
        XCUIRemote.shared.press(.down)
        expectFocus(app, on: "pin.key.0", "Down from 7")
        XCTAssertEqual(
            app.buttons["pin.key.0"].frame.midX, app.buttons["pin.key.8"].frame.midX, accuracy: 2, "0 is not under 8")
        // Back cancels Set PIN: the profile gets no lock.
        XCUIRemote.shared.press(.menu)
    }
}

// MARK: 6b. The page menu: Left in a row's choices goes back

extension FocusAuditTests {
    /// The page menu's Pointer Mode choices: Left goes back to the row that opened them, as Back
    /// does. It did nothing.
    @MainActor
    func testPageMenuSubmenuLeftReturnsToItsRow() {
        let app = launch(page: "/find")
        ToolbarPath.raise(app)
        choose(app, "toolbar.pageMenu")
        expectFocus(app, on: "page.zoomIn", "the page menu")
        choose(app, "page.pointerMode")
        expectFocus(app, on: "page.sitePointerMode.pointer", "the choice the site has")
        XCUIRemote.shared.press(.left)
        expectFocus(app, on: "page.pointerMode", "Pointer Mode after Left in its choices")
        XCTAssertFalse(app.buttons["page.sitePointerMode.pointer"].exists, "Left left the choices open")
    }
}

// MARK: 6c. The error screen: Up raises the toolbar

extension FocusAuditTests {
    /// The error screen: Up from Reload raises the toolbar, as Up at a page's top does. It did
    /// nothing.
    @MainActor
    func testErrorScreenUpRaisesTheToolbar() {
        // Nothing listens on this port of the Mac: the load fails with "cannot connect".
        let app = launch(page: nil, arguments: ["-WBOpenURL", "http://127.0.0.1:8399/"])
        expectFocus(app, on: "error.reload", "the error screen's Reload", timeout: 15)
        XCUIRemote.shared.press(.up)
        expectFocus(app, on: "toolbar.address", "the toolbar after Up from Reload")
    }
}

// MARK: 6d. Add Profile: a refused name puts focus on the field

extension FocusAuditTests {
    /// Add Profile with no name: the error shows and focus goes to the name field, where the fix
    /// is. It stayed on the button.
    @MainActor
    func testAddProfileWithNoNameFocusesTheName() {
        let app = launch(page: "/find")
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "Profiles")
        let addRow = NSPredicate(format: "hasFocus == true AND label == 'Add Profile'")
        XCTAssertTrue(press(.down, app, until: addRow, presses: 60), "Add Profile is not in Settings")
        XCUIRemote.shared.press(.select)
        let field = app.textFields["profiles.edit.name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Add Profile has no name field")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(press(.down, app, until: addRow, presses: 20), "Add Profile's button is not reachable")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.staticTexts["Give the profile a name."].waitForExistence(timeout: 5), "no error for an empty name")
        // In a Form XCUITest may report the cell as focused rather than the field in it.
        let cellWithName = app.cells.containing(.textField, identifier: "profiles.edit.name")
            .matching(NSPredicate(format: "hasFocus == true")).firstMatch
        let deadline = Date().addingTimeInterval(5)
        while !(field.hasFocus || cellWithName.exists), Date() < deadline { Thread.sleep(forTimeInterval: 0.25) }
        XCTAssertTrue(
            field.hasFocus || cellWithName.exists,
            "focus did not move to the name field: \(FocusLook.focused(app)?.label ?? "nothing") holds it")
        XCUIRemote.shared.press(.menu)
    }
}

// MARK: 5b. The start page: Down from a short shelf reaches the lazy one under it

extension FocusAuditTests {
    /// One Frequently Visited tile (every test page is one host) over a Save for Later shelf of
    /// three pages: Down from the tile lands on the shelf under it. The shelf's grid makes its
    /// cells only once it scrolls into view, so with nothing made under the tile Down went
    /// nowhere (screenshot agent, 2026-11-16). With a new profile's one row of favourites the shelf
    /// is on screen at once, and this passed on main too: it guards the shelves' focus section, and
    /// does not reproduce a shelf that starts below the screen.
    @MainActor
    func testStartPageDownFromAShortShelfReachesSaveForLater() {
        // A test profile of its own: the pool simulator's default profile keeps nothing.
        let profile = ["-WBProfile", "5a5a5f02"]
        for page in ["one", "two", "three"] {
            let app = launch(page: "/hop?p=\(page)", arguments: profile)
            ToolbarPath.raise(app)
            choose(app, "toolbar.share")
            choose(app, "share.saveForLater")
            Thread.sleep(forTimeInterval: 1)
            app.terminate()
        }
        let app = launch(page: "/find", arguments: profile)
        ToolbarPath.raise(app)
        choose(app, "toolbar.newTab")
        expectFocus(app, on: "start.first", "the new tab's start page")
        // Frequently Visited's tiles carry no name of their own; Save for Later's cells do.
        let notSaved = NSPredicate(format: "label CONTAINS '127.0.0.1' AND identifier != 'start.saved'")
        let tile = app.buttons.matching(notSaved).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "Frequently Visited has no tile for the test server")
        XCTAssertEqual(
            app.buttons.matching(notSaved).count, 1,
            "Frequently Visited has more than the one tile this test needs")
        moveFocus(app, to: tile)
        XCUIRemote.shared.press(.down)
        expectFocusedLabel(app, "the Save for Later shelf after Down from the one tile", timeout: 5) {
            $0.contains("Hop")
        }
        XCTAssertEqual(FocusLook.focused(app)?.identifier, "start.saved", "Down did not land on a Save for Later cell")
    }
}
