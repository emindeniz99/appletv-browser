//
//  SidebarTests.swift
//  BrowserUITests
//
//  The sidebar (DESIGN.md, The sidebar; design stage 6b), beside the toolbar: the Play/Pause
//  cycle's third step, the toolbar's Sidebar button, and Left at the page's leading edge. These
//  check what the owner decided and a simulator can show: the cycle and Back, focus on the current
//  tab's row, the toolbar moved beside it, the rows for one and two profiles, each side of the
//  switch, the hint, the widths (`-WBTestSidebar narrow`), and the Share menu and page menu's open
//  state on the toolbar.
//
//  The held menu (Close Tab, Move) is not pressed here: XCUIRemote's long press does not open a
//  context menu (FocusTransitions, 2026-11-07). The phone presses its items as accessibility
//  actions (docs/remote.md, The screen list), and engine.md's sidebar section says how Move and
//  Close Tab were checked.
//
//  Needs the test server, as FocusTransitions does (`mise run ui:only` starts one).
//

import BrowserRemote
import XCTest

nonisolated final class SidebarTests: XCTestCase {
    /// ProfileTests' alpha profile: a second profile with a fixed id, so runs do not fill the list.
    static let secondProfile = "aaaaaaa1"

    override func setUp() {
        continueAfterFailure = false
    }

    /// Focus lands on the current tab's row, which is marked as selected; the rows sit in the 640 pt panel with their content on the safe area, and
    /// Bookmarks, History and Settings are pinned under the tabs. Play/Pause returns to the page
    /// and closes nothing.
    @MainActor
    func testOpensOnTheCurrentTabRow() {
        let app = launch(page: "/find")
        openNewTab(app)
        openSidebar(app)
        let rows = app.buttons.matching(identifier: "sidebar.tab")
        XCTAssertEqual(rows.count, 2)
        // The new tab is current and second: focus opens on it, not on the first row.
        XCTAssertTrue(hasFocus(app, rows.element(boundBy: 1)), "focus did not open on the current tab's row")
        XCTAssertTrue(rows.element(boundBy: 1).isSelected, "the current tab's row is not marked current")
        XCTAssertFalse(rows.element(boundBy: 0).isSelected)

        // A system list row, 600 pt from x 60: the 640 pt panel is 40 pt in and pads its content
        // 40 pt, and the list sits 20 pt outside that, as far as a row's own content is inside it,
        // so the icon starts on the 80 pt safe area.
        let first = cell(app, "sidebar.tab").frame
        XCTAssertEqual(first.minX, 60, accuracy: 2)
        XCTAssertEqual(first.width, 600, accuracy: 2)
        XCTAssertEqual(first.height, 66, accuracy: 2)
        let settings = cell(app, "sidebar.settings").frame
        XCTAssertGreaterThan(cell(app, "sidebar.bookmarks").frame.minY, rows.element(boundBy: 1).frame.maxY)
        XCTAssertEqual(settings.maxY, 1020, accuracy: 4, "Settings does not end on the safe area's foot")

        XCUIRemote.shared.press(.playPause)
        // The current tab is the new one, so its start page is what Play/Pause returns to.
        expectFocus(app, on: "start.first", "the current tab's start page, after Play/Pause in the sidebar")
        openSidebar(app)
        XCTAssertEqual(rows.count, 2, "Play/Pause closed a tab")
    }

    /// The cycle (DESIGN.md, The remote): Play/Pause on the page raises the toolbar, the next opens
    /// the sidebar with the toolbar moved beside it and its Sidebar button marked open, the next
    /// returns to the page. Back steps the other way: from the sidebar to the toolbar, then the page.
    @MainActor
    func testPlayPauseCycleAndBack() {
        let app = launch(page: "/find")
        let toolbar = app.buttons["toolbar.sidebar"]
        ToolbarPath.raise(app)
        let alone = toolbar.frame.minX
        XCUIRemote.shared.press(.playPause)
        expectFocus(app, on: "sidebar.tab", "the sidebar, the cycle's third step")
        XCTAssertTrue(toolbar.isSelected, "the toolbar's Sidebar button does not show the sidebar open")
        // The capsule starts 700 pt in, half a gutter past the 640 pt panel; alone it is centred.
        XCTAssertEqual(toolbar.frame.minX - alone, 700 - 338, accuracy: 4, "the toolbar did not move beside it")
        XCUIRemote.shared.press(.playPause)
        expectFocus(app, on: Self.surface, "the page, the cycle's end")
        XCTAssertFalse(app.buttons["sidebar.newTab"].exists, "the sidebar stayed")

        openSidebar(app)
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.address", "the toolbar after Back in the sidebar")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Back in the toolbar")
    }

    /// Right from a row below the top one closes the sidebar and the toolbar raised with it, as in
    /// the TV app: nothing lies to the right of those rows but the page (owner, 2026-11-15). On
    /// both sides of the switch, and with the page's highlight where it was: arrows pressed in the
    /// sidebar used to reach the page's own arrow handling as well and walk the highlight under it.
    @MainActor
    func testRightFromALowerRowClosesIt() {
        let app = launch(page: "/links?kind=list")
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "no highlight on the page")
        let ringed = ring.label
        openSidebar(app)
        expectFocus(app, on: "sidebar.tab", "the current tab's row")
        // Moving in the sidebar, past its last row too, leaves the page's highlight alone. Down to
        // the last row and once past it, then Up back to the tab row, by what has focus: a fixed
        // count of presses ended on Bookmarks once Save for Later added a fourth pinned row
        // (docs/bugs/2026-11-16-ui-sidebar-right-test-counts-pinned-rows.md).
        moveFocus(app, .down, toAnyOf: ["sidebar.settings"])
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 0.4)
        expectFocus(app, on: "sidebar.settings", "the last row after a Down past it")
        moveFocus(app, .up, toAnyOf: ["sidebar.tab"])
        XCUIRemote.shared.press(.right)
        expectFocus(app, on: Self.surface, "the page after Right from a tab row")
        XCTAssertEqual(ring.label, ringed, "the highlight moved while the sidebar was open")
        XCTAssertFalse(app.buttons["sidebar.newTab"].exists, "the sidebar stayed")
        XCTAssertFalse(app.buttons["toolbar.address"].exists, "the toolbar raised with the sidebar stayed")

        openSidebar(app)
        choose(app, "sidebar.side.private")
        moveFocus(app, .down, toAnyOf: ["sidebar.newTab"])
        XCUIRemote.shared.press(.right)
        expectFocus(app, on: Self.surface, "the page after Right from the Private side's New Tab row")
        XCTAssertFalse(app.buttons["sidebar.newTab"].exists, "the sidebar stayed on the Private side")
    }

    /// The top row sits on the toolbar's line, so Right from it goes into the toolbar beside it
    /// and the sidebar stays. From the second profile on that row is the profile row, and the
    /// switch under it is a lower row, whose Right closes the sidebar. Where the switch is the top
    /// row, with one profile, is not checked here: a pool simulator keeps ProfileTests' profiles
    /// (`testProfileRowFromTheSecondProfile`); the rule is the same, by where the row sits.
    @MainActor
    func testRightFromTheTopRowGoesToTheToolbar() {
        let app = launch(page: "/find", arguments: ["-WBProfile", Self.secondProfile])
        openSidebar(app)
        moveFocus(app, .up, toAnyOf: ["sidebar.profile"])
        XCUIRemote.shared.press(.right)
        expectFocus(app, on: "toolbar.sidebar", "the toolbar after Right from the profile row")
        XCTAssertTrue(app.buttons["sidebar.newTab"].exists, "Right from the profile row closed the sidebar")

        XCUIRemote.shared.press(.left)
        expectFocus(app, on: "sidebar.profile", "the profile row after Left from the toolbar")
        moveFocus(app, .down, toAnyOf: ["sidebar.side.normal", "sidebar.side.private"])
        // Right first crosses the switch to its trailing side, then leaves it.
        moveFocus(app, .right, toAnyOf: ["sidebar.side.private"])
        XCUIRemote.shared.press(.right)
        expectFocus(app, on: Self.surface, "the page after Right from the switch under the profile row")
        XCTAssertFalse(app.buttons["sidebar.newTab"].exists, "Right from the switch kept the sidebar")
    }

    /// Left with nothing further left, pressed at the page's leading edge, opens the sidebar, as in
    /// the TV app (DESIGN.md, The sidebar), with focus on the row level with the highlight: it came
    /// from there (owner, 2026-11-16). The list page's links have nothing left of them; the
    /// highlight is walked down the screen first, so the row level with it is a pinned one and not
    /// the current tab's row, where the sidebar opened before.
    @MainActor
    func testLeftAtTheLeadingEdgeLandsLevelWithTheHighlight() {
        let app = launch(page: "/links?kind=list")
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "no highlight on the page")
        for _ in 0..<12 where ring.frame.midY < 700 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        let highlight = ring.frame
        XCTAssertGreaterThan(highlight.midY, 600, "the highlight did not reach the lower screen")
        let row = app.buttons["sidebar.newTab"]
        for _ in 0..<3 where !row.exists {
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 1)
        }
        let landed = expectLanded(
            app, levelWith: highlight.midY, within: nil, "the sidebar after Left at the leading edge")
        let current = app.buttons.matching(identifier: "sidebar.tab")
            .matching(NSPredicate(format: "selected == true")).firstMatch.frame
        XCTAssertNotEqual(landed.midY, current.midY, "the test needs the current tab's row elsewhere: \(current)")
        XCUIRemote.shared.press(.menu)
    }

    /// On the start page, Left from the first item of the first shelf opens the sidebar too, with
    /// focus on the row at that tile's height, as tvOS moves focus toward where you pressed (owner,
    /// 2026-11-16), and the toolbar stays when Back closes it (owner, 2026-11-15). Five tabs, the
    /// current one the last, so the current tab's row lies below the tile (with three it was level
    /// with it).
    @MainActor
    func testLeftFromTheStartPageLandsOnTheRowAtTheTilesHeight() {
        let app = launch(tabs: 5)
        let tile = app.descendants(matching: .any)["start.first"].firstMatch.frame
        XCUIRemote.shared.press(.left)
        let landed = expectLanded(
            app, levelWith: tile.midY, within: 40, "the sidebar after Left from the start page's first item")
        let current = app.buttons.matching(identifier: "sidebar.tab")
            .matching(NSPredicate(format: "selected == true")).firstMatch.frame
        XCTAssertNotEqual(landed.midY, current.midY, "the test needs the current tab's row elsewhere: \(current)")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "start.first", "the tile after Back: it opened the sidebar")

        // A tile lower on the page: before, one at y 771 landed on the row at y 310 (focus audit).
        XCUIRemote.shared.press(.down)
        var lower = CGRect.zero
        for _ in 0..<6 {
            Thread.sleep(forTimeInterval: 0.5)
            lower = FocusLook.focused(app)?.frame ?? .zero
            if lower.midY > 600 { break }
            XCUIRemote.shared.press(.down)
        }
        XCTAssertGreaterThan(lower.midY, 600, "no lower shelf to press Left from: \(lower)")
        // Along the shelf to its first item, on the same line, and once more from there.
        for _ in 0..<8 where !app.buttons["sidebar.newTab"].exists {
            lower = FocusLook.focused(app)?.frame ?? lower
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        expectLanded(app, levelWith: lower.midY, within: nil, "the sidebar after Left from a lower shelf")
    }

    /// Left again from the toolbar's leading control, where nothing lies further left, opens the
    /// sidebar too, over a page and on the start page, and Back returns to the toolbar (owner,
    /// 2026-11-15; `ToolbarLeftCatcher`). Focus lands on the top row, the profile row, on the
    /// toolbar's line: never on the current tab's row in the middle first (owner, on the TV,
    /// 2026-11-16: it jumped there).
    @MainActor
    func testLeftFromTheToolbarsLeadingControlLandsOnTheTopRow() {
        let app = launch(page: "/find", arguments: ["-WBProfile", Self.secondProfile])
        ToolbarPath.raise(app)
        // Along the toolbar to its leading control (Select would press it, so only Left).
        moveFocus(app, .left, toAnyOf: ["toolbar.sidebar"])
        XCTAssertFalse(app.buttons["sidebar.newTab"].exists, "the sidebar opened before the Left")
        XCUIRemote.shared.press(.left)
        var path = focusPath(app, "the profile row after Left from the toolbar's first control") {
            $0.hasPrefix("sidebar.")
        }
        XCTAssertEqual(path, ["sidebar.profile"], "Left from the toolbar did not land on the top row alone")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.sidebar", "the Sidebar button after Back: a Left from it opened the sidebar")

        openNewTab(app)
        XCUIRemote.shared.press(.up)
        moveFocus(app, .left, toAnyOf: ["toolbar.sidebar"])
        XCTAssertFalse(app.buttons["sidebar.newTab"].exists, "the sidebar opened before the Left on the start page")
        XCUIRemote.shared.press(.left)
        path = focusPath(app, "the profile row after Left from the toolbar on the start page") {
            $0.hasPrefix("sidebar.")
        }
        XCTAssertEqual(
            path, ["sidebar.profile"], "Left from the start page's toolbar did not land on the top row alone")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.sidebar", "the start page's Sidebar button after Back")
    }

    /// Select on the toolbar's Sidebar button still opens on the current tab's row: the rule for a
    /// Left is where the press came from, and a Select comes from nowhere.
    @MainActor
    func testSidebarButtonStillOpensOnTheCurrentTabRow() {
        let app = launch(page: "/find", arguments: ["-WBProfile", Self.secondProfile])
        ToolbarPath.raise(app)
        moveFocus(app, .left, toAnyOf: ["toolbar.sidebar"])
        XCUIRemote.shared.press(.select)
        expectFocus(app, on: "sidebar.tab", "the current tab's row after Select on the Sidebar button")
    }

    /// With one profile the top row is the switch, level with the toolbar: Left from the toolbar
    /// enters it on its selected segment, Tabs on the normal side, as tvOS enters a segmented
    /// control (owner, 2026-11-16), not on Private, the nearer one. From the second profile on the
    /// profile row is the top row. A pool simulator may keep ProfileTests' profiles, so the test
    /// checks whichever top row the sidebar has.
    @MainActor
    func testLeftFromTheToolbarEntersTheTopRowsSelectedPart() {
        let app = launch(page: "/find")
        ToolbarPath.raise(app)
        moveFocus(app, .left, toAnyOf: ["toolbar.sidebar"])
        XCUIRemote.shared.press(.left)
        let path = focusPath(app, "the top row after Left from the toolbar") { $0.hasPrefix("sidebar.") }
        let top = app.buttons["sidebar.profile"].exists ? "sidebar.profile" : "sidebar.side.normal"
        print("WB-ENTRY the top row from the toolbar: \(path), expected \(top)")
        XCTAssertEqual(path, [top], "Left from the toolbar did not enter the top row on its selected part")
    }

    /// Close Tab on the current tab's row, from its held menu, closes that tab and nothing else: the
    /// sidebar stays open with focus on the row that took its place (DESIGN.md, The sidebar), as for
    /// any other row. The current tab was the start page and the one left a page, so the tab shown
    /// changes kind; that change closed the sidebar and the toolbar and sent focus to the page
    /// (focus audit, 2026-11-16).
    @MainActor
    func testCloseTabOnTheCurrentRowKeepsTheSidebarOpen() {
        let app = launch(page: "/find")
        openNewTab(app)
        openSidebar(app)
        expectFocusOnCurrentRow(app, "the new tab's row")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        let closeTab = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Close Tab"))
            .firstMatch
        XCTAssertTrue(closeTab.waitForExistence(timeout: 5), "holding Select opened no menu")
        Thread.sleep(forTimeInterval: 0.5)
        XCUIRemote.shared.press(.select)
        let rows = app.buttons.matching(identifier: "sidebar.tab")
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count < 2"), object: rows)], timeout: 5)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["sidebar.newTab"].exists, "Close Tab on the current row closed the sidebar")
        XCTAssertEqual(rows.count, 1, "Close Tab closed more than the one tab")
        expectFocus(app, on: "sidebar.tab", "the row that took the closed tab's place")
    }

    /// Back from the sidebar returns to what opened it (DESIGN.md, Focus: "the control that opened
    /// it"): the Sidebar button when it or a Left from it opened the sidebar; the page when a Left at
    /// its leading edge did, since the toolbar was never up; the tile a Left on the start page came
    /// from. Play/Pause steps back along its cycle, to the address (`testPlayPauseCycleAndBack`).
    /// Before, every Back went to the address, and one Left from a page took two Backs to undo
    /// (focus audit, 2026-11-16).
    @MainActor
    func testBackReturnsToWhatOpenedTheSidebar() {
        let app = launch(page: "/find")
        ToolbarPath.raise(app)
        moveFocus(app, .left, toAnyOf: ["toolbar.sidebar"])
        XCUIRemote.shared.press(.select)
        expectFocus(app, on: "sidebar.tab", "the sidebar after Select on the Sidebar button")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.sidebar", "the Sidebar button after Back, when it opened the sidebar")
        XCUIRemote.shared.press(.left)
        _ = focusPath(app, "the sidebar after Left from the Sidebar button") { $0.hasPrefix("sidebar.") }
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.sidebar", "the Sidebar button after Back, when a Left from it opened it")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Back from the toolbar")

        Thread.sleep(forTimeInterval: 1)
        let row = app.buttons["sidebar.newTab"]
        for _ in 0..<3 where !row.exists {
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 1)
        }
        _ = focusPath(app, "the sidebar after Left at the page's edge") { $0.hasPrefix("sidebar.") }
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after one Back, when a Left at its edge opened the sidebar")
        XCTAssertFalse(app.buttons["toolbar.address"].exists, "Back left the toolbar up over the page")

        openNewTab(app)
        XCUIRemote.shared.press(.left)
        _ = focusPath(app, "the sidebar after Left from the start page's first item") { $0.hasPrefix("sidebar.") }
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "start.first", "the tile after Back, when a Left from it opened the sidebar")
    }

    /// Right out of the sidebar onto the start page returns to the tile the Left came from, lower on
    /// the page, not to the first one, which scrolled the page back up (focus audit, 2026-11-16).
    /// Back does too.
    @MainActor
    func testRightReturnsToTheTileThatOpenedTheSidebar() {
        let app = launch(tabs: 5)
        var tile = CGRect.zero
        for _ in 0..<6 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
            tile = FocusLook.focused(app)?.frame ?? .zero
            if tile.midY > 600 { break }
        }
        XCTAssertGreaterThan(tile.midY, 600, "no lower shelf: \(tile)")
        for _ in 0..<8 where !app.buttons["sidebar.newTab"].exists {
            tile = FocusLook.focused(app)?.frame ?? tile
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        _ = focusPath(app, "the sidebar after Left from a lower tile") { $0.hasPrefix("sidebar.") }
        XCUIRemote.shared.press(.right)
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.buttons["sidebar.newTab"])
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "Right did not close the sidebar")
        Thread.sleep(forTimeInterval: 1)
        let back = FocusLook.focused(app)
        XCTAssertNotEqual(back?.identifier, "start.first", "Right returned to the first tile")
        XCTAssertEqual(
            Double(back?.frame.midY ?? 0), Double(tile.midY), accuracy: 4,
            "Right did not return to the tile: \(String(describing: back?.frame)), not \(tile)")
        XCTAssertEqual(
            Double(back?.frame.midX ?? 0), Double(tile.midX), accuracy: 4, "Right returned to another tile on the shelf"
        )

        // Back returns there too.
        XCUIRemote.shared.press(.left)
        _ = focusPath(app, "the sidebar after Left from the lower tile again") { $0.hasPrefix("sidebar.") }
        XCUIRemote.shared.press(.menu)
        let closed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.buttons["sidebar.newTab"])
        XCTAssertEqual(XCTWaiter().wait(for: [closed], timeout: 5), .completed, "Back did not close the sidebar")
        Thread.sleep(forTimeInterval: 1)
        let afterBack = FocusLook.focused(app)?.frame ?? .zero
        XCTAssertEqual(
            Double(afterBack.midY), Double(tile.midY), accuracy: 4, "Back did not return to the tile: \(afterBack)")
    }

    /// Up from New Private Tab enters the switch on its selected segment, Private, as tvOS enters a
    /// segmented control: it landed on Tabs, where a stray Select switched sides (focus audit,
    /// 2026-11-16). The sidebar opens on the Private side, on the current private tab's row, so
    /// focus has not been on the switch: a segment it was on before is the one tvOS goes back to.
    @MainActor
    func testUpFromNewPrivateTabLandsOnTheSelectedSegment() {
        let app = launch(tabs: 2, arguments: ["-WBTestPrivate", "YES"])
        openSidebarFromStartPage(app)
        XCTAssertTrue(app.buttons["sidebar.side.private"].isSelected, "the sidebar did not open on the Private side")
        moveFocus(app, .up, toAnyOf: ["sidebar.newTab"])
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.6)
        expectFocus(app, on: "sidebar.side.private", "the selected segment after Up from New Private Tab")
    }

    /// Back drops a carried row where it is now, as Select does, and the sidebar stays: Back while
    /// carrying keeps the item where it was carried, everywhere (owner, 2026-11-15). XCUIRemote
    /// cannot open the held menu, so `-WBTestMove sidebar` lifts the current tab's row, the last.
    @MainActor
    func testBackDropsACarriedRowWhereItIs() {
        let app = launch(tabs: 3, arguments: ["-WBTestTabPages", "icons", "-WBTestMove", "sidebar"])
        openSidebarFromStartPage(app)
        let before = rowTitles(app)
        XCTAssertEqual(before.count, 3, "the test needs three rows: \(before)")
        var expected = before
        expected.swapAt(1, 2)
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(rowTitles(app), expected, "Up did not carry the row")
        XCUIRemote.shared.press(.menu, forDuration: 0.15)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["sidebar.newTab"].exists, "Back closed the sidebar instead of dropping the row")
        XCTAssertEqual(rowTitles(app), expected, "Back put the row back where it was lifted")
        // Dropped: Up now moves focus, not the row.
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(rowTitles(app), expected, "after Back, Up still carried the row")
    }

    /// Share is a menu under the toolbar's trailing end, like the page menu; while it or the page
    /// menu is open, its button carries the selected look, and Back returns to the button. Its rows
    /// come in groups: this page, then send. A page with no video and no YouTube link gets no Open In
    /// rows, which would open nothing, and Send to Phone says no phone is connected before it is
    /// pressed, since pressing it then opens Phone Remote instead.
    @MainActor
    func testShareMenuAndOpenButtons() {
        let app = launch(page: "/find")
        ToolbarPath.raise(app)
        choose(app, "toolbar.share")
        expectFocus(app, on: "share.addBookmark", "the Share menu's first row")
        var top = -Double.infinity
        for id in ["share.addBookmark", "share.addToFavorites", "share.sendToPhone", "share.qrCode"] {
            let row = app.buttons[id]
            XCTAssertTrue(row.exists, "\(id) is not in the Share menu")
            XCTAssertGreaterThan(Double(row.frame.minY), top, "\(id) is out of its group's order")
            top = Double(row.frame.minY)
        }
        XCTAssertEqual(app.buttons["share.sendToPhone"].value as? String, "No phone connected")
        XCTAssertFalse(app.buttons["share.openInInfuse"].exists, "Open in Infuse on a page with no video")
        XCTAssertFalse(app.buttons["share.openInYouTube"].exists, "Open in YouTube on a page that is not YouTube")
        XCTAssertTrue(app.buttons["toolbar.share"].isSelected, "Share does not show its menu open")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.share", "Share after Back in its menu")
        XCTAssertFalse(app.buttons["toolbar.share"].isSelected)
        choose(app, "toolbar.pageMenu")
        expectFocus(app, onAnyOf: ["page.zoomIn", "page.zoomOut"], "the page menu")
        XCTAssertTrue(app.buttons["toolbar.pageMenu"].isSelected, "the page menu's button does not show it open")
    }

    /// A saved page is unsaved from where it was saved, as in Safari (owner, 2026-11-15): Share's add
    /// rows turn into Remove Bookmark and Remove from Favorites. Remove from Favorites leaves the
    /// bookmark, and Remove Bookmark takes the page out of both, so the rows read Add again.
    @MainActor
    func testShareAddsThenRemovesTheBookmarkAndFavorite() {
        let app = launch(page: "/hop?p=share-remove")
        openShare(app)
        choose(app, "share.addToFavorites")
        expectToast(app, "★ Added to Favorites")
        openShare(app)
        let removeBookmark = app.buttons["share.removeBookmark"]
        XCTAssertTrue(removeBookmark.exists, "a favourite's Share has no Remove Bookmark")
        XCTAssertEqual(
            removeBookmark.value as? String, "Also removes it from Favorites", "Remove Bookmark does not warn")
        XCTAssertFalse(app.buttons["share.addBookmark"].exists, "Add Bookmark beside Remove Bookmark")
        choose(app, "share.removeFromFavorites")
        expectToast(app, "Removed from Favorites")
        openShare(app)
        XCTAssertTrue(app.buttons["share.addToFavorites"].exists, "the page is still a favourite")
        XCTAssertTrue(app.buttons["share.removeBookmark"].exists, "Remove from Favorites removed the bookmark too")
        choose(app, "share.removeBookmark")
        expectToast(app, "Removed from Bookmarks")
        openShare(app)
        XCTAssertTrue(app.buttons["share.addBookmark"].exists, "the bookmark was not removed")
        XCTAssertTrue(app.buttons["share.addToFavorites"].exists)
        XCUIRemote.shared.press(.menu)
    }

    /// Share from the toolbar, on its first row.
    @MainActor
    private func openShare(_ app: XCUIApplication) {
        Thread.sleep(forTimeInterval: 1)
        ToolbarPath.raise(app)
        choose(app, "toolbar.share")
        XCTAssertTrue(app.buttons["share.qrCode"].waitForExistence(timeout: 3), "Share did not open")
    }

    /// The toast that says what a row did.
    @MainActor
    private func expectToast(_ app: XCUIApplication, _ text: String) {
        XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout: 3), "no toast \"\(text)\"")
    }

    /// Down from the last tab row reaches the pinned rows, and Select on History opens History.
    @MainActor
    func testPinnedRowsOpenTheirScreens() {
        let app = launch(page: "/find")
        openSidebar(app)
        choose(app, "sidebar.history")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Find on Page'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "History did not open from the sidebar")
    }

    /// The first time the sidebar opens it teaches the hold; `-hints.seen ""` clears the memory of it.
    /// Not with the hints turned off (`-settings.showHints NO`, as every other UI test launches and
    /// the README screenshots): the hint showed there anyway until 2026-11-16, over the screenshot.
    @MainActor
    func testTeachesTheHoldOnlyWithHintsOn() {
        let off = launch(page: "/find", arguments: ["-hints.seen", ""])
        openSidebar(off)
        let quiet = off.descendants(matching: .any)["hint.toast"].firstMatch
        XCTAssertFalse(quiet.waitForExistence(timeout: 3), "the sidebar taught the hold with the hints off")
        off.terminate()

        let app = launch(page: "/find", hints: true, arguments: ["-hints.seen", ""])
        openSidebar(app)
        let hint = app.descendants(matching: .any)["hint.toast"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "the sidebar did not teach Hold Select to close a tab")
        XCTAssertFalse(hint.label.isEmpty)
    }

    /// The Private side lists no normal tab and offers New Private Tab; the tab it opens is private,
    /// and the sidebar then opens on the Private side with focus on that tab.
    @MainActor
    func testPrivateSide() {
        let app = launch(page: "/find")
        openSidebar(app)
        let privateSide = app.buttons["sidebar.side.private"]
        choose(app, "sidebar.side.private")
        let rows = app.buttons.matching(identifier: "sidebar.tab")
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 0"), object: rows)], timeout: 5)
        XCTAssertTrue(privateSide.isSelected, "the Private segment is not the chosen one")
        let newTab = app.buttons["sidebar.newTab"]
        XCTAssertEqual(newTab.label, "New Private Tab")
        choose(app, "sidebar.newTab")
        expectFocus(app, on: "start.first", "a new private tab's start page")

        openSidebar(app)
        XCTAssertTrue(privateSide.isSelected, "the sidebar did not open on the current tab's side")
        XCTAssertEqual(rows.count, 1, "the Private side lists a normal tab")
        XCTAssertTrue(hasFocus(app, rows.firstMatch) && rows.firstMatch.isSelected, "focus is not on the private tab")
        XCTAssertEqual(app.buttons["sidebar.side.normal"].label, "1 Tab")
        XCTAssertEqual(privateSide.label, "Private 1")
    }

    /// Japanese's "プライベート12" does not fit its half of the switch, so the segment draws the hand
    /// and the count alone. VoiceOver still reads the whole name: what the segment says is its
    /// title, not the shorter text it draws.
    @MainActor
    func testShortPrivateCountKeepsItsName() {
        let app = launch(tabs: 12, arguments: ["-WBTestPrivate", "YES", "-AppleLanguages", "(ja)"])
        openSidebarFromStartPage(app)
        let privateSide = app.buttons["sidebar.side.private"]
        XCTAssertTrue(privateSide.isSelected, "the sidebar did not open on the Private side")
        XCTAssertEqual(privateSide.label, "プライベート12")
    }

    /// From the second profile on, the profile row comes first, above the switch. That none shows
    /// with one profile is `SidebarTests` in BrowserCore: a pool simulator keeps ProfileTests' test
    /// profiles, so it may never have one profile again.
    @MainActor
    func testProfileRowFromTheSecondProfile() {
        let app = launch(page: "/find", arguments: ["-WBProfile", Self.secondProfile])
        openSidebar(app)
        let profile = app.buttons["sidebar.profile"]
        XCTAssertTrue(profile.exists, "no profile row with two profiles")
        XCTAssertLessThan(profile.frame.maxY, app.buttons["sidebar.side.normal"].frame.minY)
        // Its picture starts on the 80 pt content edge, where every other row's icon starts.
        XCTAssertEqual(profile.frame.minX, 80, accuracy: 1)
    }

    /// The narrow sidebar, to compare on the TV: a 490 pt panel, so rows of 450 pt from x 60.
    @MainActor
    func testNarrowWidth() {
        let app = launch(page: "/find", width: "narrow")
        openSidebar(app)
        XCTAssertEqual(cell(app, "sidebar.tab").frame.minX, 60, accuracy: 2)
        XCTAssertEqual(cell(app, "sidebar.tab").frame.width, 450, accuracy: 2, "the narrow row is not 450 pt")
    }

    /// Twenty tabs, the current one the last: the sidebar opens on its row, scrolled into view. The
    /// list builds only the rows near the screen, so the row did not exist when focus was asked for
    /// and focus fell back to the switch
    /// (docs/bugs/2026-11-15-sidebar-focus-misses-far-current-tab.md).
    @MainActor
    func testOpensOnAFarCurrentTabRow() {
        let app = launch(tabs: 20)
        openSidebarFromStartPage(app)
        expectFocusOnCurrentRow(app, "the Tabs side")
    }

    /// The same on the Private side: twenty private tabs, the current one the last.
    @MainActor
    func testOpensOnAFarCurrentPrivateTabRow() {
        let app = launch(tabs: 20, arguments: ["-WBTestPrivate", "YES"])
        openSidebarFromStartPage(app)
        XCTAssertTrue(app.buttons["sidebar.side.private"].isSelected, "the sidebar did not open on the Private side")
        expectFocusOnCurrentRow(app, "the Private side")
    }

    // MARK: Helpers

    /// `count` tabs (`-WBTestTabs`): the test server's /find page, then start pages, the last one
    /// current, so the app opens on a start page.
    @MainActor
    private func launch(tabs count: Int, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBTestSidebar", "wide", "-WBTestTabs",
                String(count),
            ] + PhoneClient.portArguments + arguments + ["-WBOpenURL", server + "/find"]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        expectFocus(app, on: "start.first", "the current tab's start page after launch", timeout: 10)
        return app
    }

    /// Over the start page: Play/Pause to the toolbar, then again to the sidebar.
    @MainActor
    private func openSidebarFromStartPage(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(app.buttons["sidebar.newTab"].waitForExistence(timeout: 5), "Play/Pause opened no sidebar")
    }

    /// Focus is on the current tab's row (marked selected), which is the last row and on screen.
    @MainActor
    private func expectFocusOnCurrentRow(
        _ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let rows = app.buttons.matching(identifier: "sidebar.tab")
        let current = rows.matching(NSPredicate(format: "selected == true")).firstMatch
        var focused = false
        let deadline = Date().addingTimeInterval(5)
        while !focused, Date() < deadline {
            focused = current.exists && hasFocus(app, current)
            if !focused { Thread.sleep(forTimeInterval: 0.25) }
        }
        if !focused { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(
            focused, "focus did not open on the current tab's row on \(what): \(focusedIdentifier(app))", file: file,
            line: line)
        let frame = current.frame
        XCTAssertFalse(
            rows.allElementsBoundByIndex.contains { $0.frame.minY > frame.maxY },
            "the focused row is not the last tab's",
            file: file, line: line)
        XCTAssertTrue(
            app.windows.firstMatch.frame.contains(frame), "the current tab's row is off screen on \(what): \(frame)",
            file: file, line: line)
    }

    static let surface = "browser.surface"

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(page: String, width: String = "wide", hints: Bool = false, arguments: [String] = [])
        -> XCUIApplication
    {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", hints ? "YES" : "NO", "-settings.restoreTabs", "NO", "-WBTestSidebar", width,
            ]
            + PhoneClient.portArguments + arguments + ["-WBOpenURL", server + page]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        expectFocus(app, on: Self.surface, "the page after launch", timeout: 10)
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    /// The tab rows' titles, top to bottom.
    @MainActor
    private func rowTitles(_ app: XCUIApplication) -> [String] {
        app.buttons.matching(identifier: "sidebar.tab").allElementsBoundByIndex
            .compactMap { try? $0.snapshot() }
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
    }

    /// The Play/Pause cycle's second and third steps: the toolbar, then the sidebar.
    @MainActor
    private func openSidebar(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.playPause)
        expectFocus(app, onAnyOf: ["sidebar.tab", "sidebar.newTab"], "the sidebar")
    }

    @MainActor
    private func openNewTab(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        choose(app, "toolbar.newTab")
        expectFocus(app, on: "start.first", "the start page of a new tab")
    }

    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 3), "\(identifier) is not on screen")
        for _ in 0..<24 {
            if hasFocus(app, target) { break }
            guard let from = FocusLook.focusedCell(app) ?? FocusLook.focused(app) else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(hasFocus(app, target), "could not move focus to \(identifier)")
        XCUIRemote.shared.press(.select)
    }

    /// Presses `button` until one of `identifiers` has focus, at most eight times.
    @MainActor
    private func moveFocus(
        _ app: XCUIApplication, _ button: XCUIRemote.Button, toAnyOf identifiers: Set<String>,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for _ in 0..<8 where !identifiers.contains(focusedIdentifier(app)) {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.4)
        }
        expectFocus(app, onAnyOf: identifiers, "\(identifiers.sorted()) after \(button)", file: file, line: line)
    }

    /// Every stop focus makes from now until `accepts` takes what holds it, then for `settle` more
    /// seconds, sampled as fast as XCUITest reads: each sidebar row it rested on, in order, a tab row
    /// told apart by where it lies ("sidebar.tab@320"). A focus that landed on one row and then jumped
    /// to another shows as two; one that left for anything outside the sidebar fails.
    @MainActor
    private func focusPath(
        _ app: XCUIApplication, _ what: String, settle: TimeInterval = 1.5, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line, accepts: (String) -> Bool
    ) -> [String] {
        var path: [String] = []
        var arrived: Date?
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, arrived.map({ Date().timeIntervalSince($0) < settle }) ?? true {
            guard let id = Self.identifier(app) else { continue }
            guard id.hasPrefix("sidebar.") else {
                if arrived != nil { XCTFail("focus left the sidebar for \(id) on \(what)", file: file, line: line) }
                continue
            }
            let frame = FocusLook.focusedCell(app)?.frame ?? .zero
            let stop = id == "sidebar.tab" ? "\(id)@\(Int(frame.minY))" : id
            if path.last != stop { path.append(stop) }
            if arrived == nil, accepts(id) { arrived = Date() }
        }
        if arrived == nil {
            print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
            XCTFail("focus never reached \(what): \(path)", file: file, line: line)
        }
        return path
    }

    /// Focus came to rest, with no stop on another row first, on the sidebar row nearest by height
    /// to `height`, the middle of what the Left came from, and within `distance` of it where a row
    /// lies at that height. Returns its frame.
    @MainActor
    @discardableResult
    private func expectLanded(
        _ app: XCUIApplication, levelWith height: CGFloat, within distance: CGFloat?, _ what: String,
        file: StaticString = #filePath, line: UInt = #line
    ) -> CGRect {
        let path = focusPath(app, what, file: file, line: line) { $0.hasPrefix("sidebar.") }
        guard let landed = FocusLook.focusedCell(app)?.frame ?? FocusLook.focusedSwitchSegment(app)?.frame else {
            XCTFail("no sidebar row has focus on \(what): \(path)", file: file, line: line)
            return .zero
        }
        let rows = sidebarRowFrames(app)
        let nearest = rows.min { abs($0.midY - height) < abs($1.midY - height) }
        XCTAssertEqual(
            Double(landed.midY), Double(nearest?.midY ?? 0), accuracy: 4,
            "focus landed at y \(landed.midY), not on the row nearest \(height) on \(what): \(rows)", file: file,
            line: line)
        if let distance {
            XCTAssertLessThan(
                abs(landed.midY - height), distance, "the row is not at the height \(height) on \(what)", file: file,
                line: line)
        }
        XCTAssertEqual(path.count, 1, "focus stopped on another row first on \(what): \(path)", file: file, line: line)
        print("WB-ENTRY \(what): from y \(height), landed \(landed), path \(path)")
        return landed
    }

    /// The frames of the open sidebar's rows that take focus: its list cells and the switch's two
    /// segments.
    @MainActor
    private func sidebarRowFrames(_ app: XCUIApplication) -> [CGRect] {
        let cells = app.cells.containing(NSPredicate(format: "identifier BEGINSWITH 'sidebar.'"))
            .allElementsBoundByIndex.map(\.frame)
        let segments = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sidebar.side.'"))
            .allElementsBoundByIndex.map(\.frame)
        let screen = app.windows.firstMatch.frame
        return (cells + segments).filter { screen.contains(CGPoint(x: $0.midX, y: $0.midY)) }
    }

    /// The list cell that holds the first button with `identifier`: the row's whole platter, where
    /// the button is only as wide as its content.
    @MainActor
    private func cell(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.cells.containing(.button, identifier: identifier).firstMatch
    }

    /// Whether `element` has focus, or sits in the focused list cell (`ToolbarPath.hasFocus`).
    @MainActor
    private func hasFocus(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        ToolbarPath.hasFocus(app, element)
    }

    /// The identifier of what has focus: the button in a focused cell, else the focused element
    /// that has one; "" when what has focus has none, nil when nothing has focus.
    @MainActor
    private static func identifier(_ app: XCUIApplication) -> String? {
        if let cell = FocusLook.focusedCell(app) {
            var pending = cell.children
            while !pending.isEmpty {
                let node = pending.removeFirst()
                if node.elementType == .button, node.identifier.hasPrefix("sidebar.") { return node.identifier }
                pending.insert(contentsOf: node.children, at: 0)
            }
            return ""
        }
        let named = app.descendants(matching: .any).matching(
            NSPredicate(format: "hasFocus == true AND identifier != ''"))
        if let element = FocusLook.read(named) { return element.identifier }
        return FocusLook.focused(app) == nil ? nil : ""
    }

    @MainActor
    private func focusedIdentifier(_ app: XCUIApplication) -> String {
        Self.identifier(app) ?? ""
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        expectFocus(app, onAnyOf: [identifier], what, timeout: timeout, file: file, line: line)
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, onAnyOf identifiers: Set<String>, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        FocusLook.wait(app, what, timeout: timeout, file: file, line: line, identifier: Self.identifier) {
            identifiers.contains($0)
        }
    }
}
