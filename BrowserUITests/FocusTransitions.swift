//
//  FocusTransitions.swift
//  BrowserUITests
//
//  Walks every screen change the browser has in a simulator and checks that something on the
//  screen on top holds focus afterwards. On the Apple TV, focus was lost after Home in the menu:
//  the start page showed with nothing highlighted, and no press moved. Focus had stayed on the
//  browsing surface under it, so these tests check *where* focus is, not only that some element
//  has it: the surface (`browser.surface`) counts only while a page is on screen.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200` from the
//  repository (TEST_RUNNER_WB_SERVER overrides the address). Simulator only: on an Apple TV a
//  UI test puts the TV in Automation Mode and the remote stops working. See docs/testing.md.
//

import BrowserRemote
import XCTest

// Like RemotePresses: the class opts out of the app's default MainActor isolation, and each
// test runs on the main actor.
nonisolated final class FocusTransitions: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Transitions

    @MainActor
    func testMenuHome() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.home")
        expectFocus(app, on: "start.first", "the start page after Home in the menu")
    }

    @MainActor
    func testMenuSearchAndBack() {
        let app = launch(page: "/find")
        openMenu(app)
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the search screen")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after leaving search")
    }

    @MainActor
    func testTabsAndCloseAll() {
        let app = launch(page: "/find")
        openNewTab(app)
        openMenu(app)
        choose(app, "menu.tabs")
        expectFocus(app, notOn: Self.surface, "the tab overview")
        // A card's own Close Tab is in its context menu, which XCUIRemote's long press does not
        // open (2026-11-07); the phone's test (e2e.mts) presses it as an accessibility action. This
        // closes them all from the header's More menu, which asks first.
        let more = app.descendants(matching: .any)["tabs.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 3))
        // Up from the cards reaches the header; Right then walks its controls to More.
        XCUIRemote.shared.press(.up)
        // The More menu's button is focused as an element with no identifier or label of its own, so
        // Right walks the header (the two segments, New Tab) until focus is on something unnamed.
        // Passing over the switch must not change the side: Select chooses a segment, not focus.
        var trail: [String] = []
        for _ in 0..<8 {
            let now = focusedElement(app)
            if now.exists && now.identifier.isEmpty { break }
            trail.append("\(now.identifier)|\(now.label)")
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertEqual(trail.last?.hasPrefix("tabs.newTab"), true, "Right did not walk the header to More: \(trail)")
        XCUIRemote.shared.press(.select)
        let closeAll = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Close All'"))
            .firstMatch
        if !closeAll.waitForExistence(timeout: 3) { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(closeAll.exists, "More has no Close All item")
        // Reopen Closed Tab is dimmed with nothing closed, so focus opens on Close All Tabs.
        // The system's menu reports no named focus, so the press goes by that.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "Close All Tabs asked nothing")
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close All'")).firstMatch
        moveFocus(app, to: confirm)
        XCUIRemote.shared.press(.select)
        expectFocus(app, on: "start.first", "the new start page after Close All Tabs")
    }

    /// A fresh profile opens on the Remote Controls Guide. Over the guide Play/Pause did nothing,
    /// so the first press a new user tried was lost (owner, 2026-11-12): it now closes the guide
    /// and does what it does on the page, which since stage 6a is the toolbar on the address.
    @MainActor
    func testPlayPauseOnTheControlsGuideRaisesTheToolbar() {
        let app = launch(page: nil, hints: true)
        let start = app.buttons["controlsGuide.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "a fresh profile opens on the Remote Controls Guide")
        XCUIRemote.shared.press(.playPause)
        expectFocus(app, on: "toolbar.address", "the toolbar, after Play/Pause on the guide")
        XCTAssertFalse(start.exists, "the guide closed under the toolbar")
    }

    /// All Tabs opens on the current tab's card, and Play/Pause returns to the page without closing
    /// anything: a slip on a hold-to-close screen must not cost a tab (owner, 2026-11-13).
    @MainActor
    func testPlayPauseLeavesAllTabsAndClosesNothing() {
        let app = launch(page: "/find")
        openNewTab(app)
        openMenu(app)
        choose(app, "menu.tabs")
        let cards = app.buttons.matching(identifier: "tabs.card")
        expectFocus(app, on: "tabs.card", "a card in the tab overview")
        XCTAssertEqual(cards.count, 2)
        // The new tab is the current one and sits second: focus opens on it, not on the first card.
        XCTAssertTrue(cards.element(boundBy: 1).hasFocus, "focus did not open on the current tab's card")
        XCUIRemote.shared.press(.playPause)
        expectFocus(app, notOn: "tabs.card", "the page, after Play/Pause in All Tabs")
        openMenu(app)
        XCTAssertTrue(app.descendants(matching: .any)["menu.tab.1"].exists, "Play/Pause closed a tab")
    }

    /// Bookmarks are site tiles, the start page's cell, and the star badge marks a favourite
    /// (DESIGN.md, Layout: one object, one cell). Focus opens on the first tile.
    @MainActor
    func testBookmarksAreSiteTiles() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.bookmarks")
        expectFocus(app, notOn: Self.surface, "Bookmarks")
        // A favourite carries the star badge, which reads "On Start Page" ahead of the title and host.
        let tile = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Google, google.com'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "Bookmarks has no tile with the title and its host under it")
        XCTAssertTrue(tile.hasFocus, "focus did not open on the first tile")
        XCTAssertGreaterThanOrEqual(tile.frame.width, 132, "the tile is narrower than the shared 132 pt icon")
        XCTAssertLessThanOrEqual(tile.frame.width, 260 + 4, "the tile is wider than the shared 260 pt cell")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after leaving Bookmarks")
    }

    /// History is a list in the 1160 pt column, and with nothing to list its message centres on the
    /// screen, not in the column.
    @MainActor
    func testHistoryColumnAndEmptyState() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.history")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Find on Page'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "History lists no page")
        XCTAssertLessThanOrEqual(row.frame.width, 1160 + 4, "History rows are wider than the 1160 pt column")
        // The system's list insets its rows by 20 points inside the column.
        XCTAssertEqual(row.frame.minX, 100, accuracy: 24, "the column's leading edge is not on the safe area")
        XCTAssertLessThanOrEqual(row.frame.maxX, 80 + 1160 + 4, "a row runs past the 1160 pt column")
        let clear = app.descendants(matching: .any)["history.clear.destructive"].firstMatch
        moveFocus(app, to: clear)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "Clear History asked nothing")
        let confirm = app.alerts.buttons["Clear"].firstMatch
        moveFocus(app, to: confirm)
        XCUIRemote.shared.press(.select)
        let empty = app.staticTexts["Pages you visit will appear here."].firstMatch
        XCTAssertTrue(empty.waitForExistence(timeout: 5), "an empty History says nothing")
        XCTAssertEqual(empty.frame.midX, 960, accuracy: 40, "the empty message is not centred on the screen")
        // The icon and message together centre on the screen (540), so the message sits 70 below it.
        XCTAssertEqual(
            empty.frame.midY, 610, accuracy: 20, "the empty message is centred under the header, not on the screen")
    }

    /// New Tab opens the start page, not the search screen, with focus on the first item of the first
    /// shelf (DESIGN.md, The start page).
    @MainActor
    func testNewTabOpensTheStartPageOnItsFirstItem() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.newTab")
        expectFocus(app, on: "start.first", "the new tab's start page")
        XCTAssertFalse(app.searchFields.firstMatch.exists, "a new tab opened the search screen")
    }

    /// The first time All Tabs opens, a hint teaches the hold; the launch argument clears the memory
    /// of it (`-hints.seen ""`), so a fresh simulator and a used one see the same.
    @MainActor
    func testAllTabsTeachesTheHold() {
        let app = launch(page: "/find", arguments: ["-hints.seen", ""])
        openMenu(app)
        choose(app, "menu.tabs")
        let hint = app.descendants(matching: .any)["hint.toast"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "All Tabs did not teach Hold Select to close a tab")
        XCTAssertFalse(hint.label.isEmpty)
    }

    /// The switch shows one side at a time: Private opens its own screen, whose New Tab opens a private tab.
    @MainActor
    func testSwitchOpensThePrivateSide() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.tabs")
        let privateSide = app.descendants(matching: .any)["tabs.side.private"].firstMatch
        XCTAssertTrue(privateSide.waitForExistence(timeout: 3), "no private side in the switch")
        moveFocus(app, to: privateSide)
        XCUIRemote.shared.press(.select)
        let none = NSPredicate(format: "count == 0")
        let cards = app.buttons.matching(identifier: "tabs.card")
        wait(for: [XCTNSPredicateExpectation(predicate: none, object: cards)], timeout: 5)
        choose(app, "tabs.newTab")
        expectFocus(app, on: "start.first", "a new private tab's start page")
    }

    @MainActor
    func testGoToSiteRoot() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.siteMore")
        expectWebsiteSettings(app)
        // Go to is the first row of Page, under the site's main choices. XCUITest reports the
        // Form's cell as focused, not the button inside it, so the row is found by its label.
        let goTo = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Go to'")
        XCTAssertTrue(pressDown(app, until: goTo), "Go to is not in Website Settings")
        XCUIRemote.shared.press(.select)
        expectFocus(app, on: Self.surface, "the site's front page")
        Thread.sleep(forTimeInterval: 1.5)
        openMenu(app)
        let address = app.buttons["menu.address"].label
        XCTAssertTrue(address.hasSuffix("/") && !address.contains("/find"), "not the site's root: \(address)")
    }

    /// At 100% the automatic fit does nothing (it never goes below 100%), so the zoom it reads
    /// afterwards is Fit to Width's own.
    @MainActor
    func testFitToWidthInThisSite() {
        let app = launch(page: "/narrow", arguments: ["-settings.defaultZoom", "1"])
        openMenu(app)
        choose(app, "menu.siteMore")
        expectWebsiteSettings(app)
        // Fit to Width is the last of the site's main choices, a few rows under Block Ads.
        let fit = NSPredicate(format: "hasFocus == true AND label == 'Fit to Width'")
        XCTAssertTrue(pressDown(app, until: fit), "Fit to Width is not in Website Settings")
        XCUIRemote.shared.press(.select)
        expectFocus(app, on: Self.surface, "the page after Fit to Width")
        Thread.sleep(forTimeInterval: 1.5)
        openMenu(app)
        let zoom = app.buttons["menu.zoomReset"].label
        // The 1000-pixel column on a 1920-point screen, less the body's margins: about 155%.
        XCTAssertNotEqual(zoom, "100%", "Fit to Width left the zoom at 100%")
        // The zoom is kept for the test server's host; reset it so other tests load at Default.
        choose(app, "menu.zoomReset")
    }

    /// Default Page Zoom is 175%, where `/narrow` (a 1,000-pixel column in a body with margins)
    /// is wider than the screen's 1,097 CSS pixels. After it loads it is fitted to 155% for that
    /// page only (DESIGN.md, The page menu): `/find` on the same host must still open at 175%, or
    /// one wide page would shrink its whole site. A zoom the owner then chooses on `/narrow`, even
    /// the default level, must survive a relaunch: the fit must not undo it.
    @MainActor
    func testWidePageIsFittedPerPageAndOwnerZoomWins() {
        let app = launch(page: "/narrow")
        Thread.sleep(forTimeInterval: 1)
        openMenu(app)
        let zoom = app.buttons["menu.zoomReset"]
        XCTAssertTrue(waitForLabel(zoom, "155%"), "the wide page was not fitted to 155%: \(zoom.label)")
        XCUIRemote.shared.press(.menu)
        let other = launch(page: "/find")
        openMenu(other)
        XCTAssertEqual(other.buttons["menu.zoomReset"].label, "175%", "the fit was kept for the whole site")
        XCUIRemote.shared.press(.menu)
        let owner = launch(page: "/narrow")
        Thread.sleep(forTimeInterval: 1)
        openMenu(owner)
        let fitted = owner.buttons["menu.zoomReset"]
        XCTAssertTrue(waitForLabel(fitted, "155%"), "the wide page was not fitted again: \(fitted.label)")
        choose(owner, "menu.zoomIn")
        XCTAssertTrue(waitForLabel(fitted, "175%"), "Zoom In did not reach 175%: \(fitted.label)")
        XCUIRemote.shared.press(.menu)
        // The site's zoom is written at once; the relaunch loads the page afresh.
        let again = launch(page: "/narrow")
        Thread.sleep(forTimeInterval: 1)
        openMenu(again)
        let kept = again.buttons["menu.zoomReset"]
        XCTAssertEqual(kept.label, "175%", "the automatic fit undid the owner's zoom")
        // Default forgets the site's zoom, so other tests load at Default.
        choose(again, "menu.zoomReset")
    }

    /// Page zoom reflows the page (docs/engine.md, Page zoom): at 200% `/reflow` must take its
    /// one-column layout, since its media queries see 960 CSS pixels, with nothing wider than the
    /// screen. Under the old CSS zoom it kept its four-column desktop layout. The page puts its
    /// layout and whether it overflows in its title, which the menu's header shows. Zoom Out must
    /// reach the page on screen too: 175% is 1,097 CSS pixels, the two-column layout.
    @MainActor
    func testPageZoomReflows() {
        // Default Page Zoom from a launch argument, so no per-site zoom is left behind.
        let app = launch(page: "/reflow", arguments: ["-settings.defaultZoom", "2"])
        openMenu(app)
        XCTAssertEqual(app.buttons["menu.zoomReset"].label, "200%")
        XCTAssertTrue(
            app.staticTexts["Reflow narrow fits"].waitForExistence(timeout: 3),
            "at 200% the page did not take its narrow layout, or something overflows sideways")
        // Zoom Out keeps the menu open on itself (`MenuBehavior`); closed, the page shows the
        // reflow.
        choose(app, "menu.zoomOut")
        XCTAssertTrue(waitForLabel(app.buttons["menu.zoomReset"], "175%"), "Zoom Out did not reach 175%")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after the menu")
        Thread.sleep(forTimeInterval: 1.5)
        openMenu(app)
        XCTAssertTrue(
            app.staticTexts["Reflow medium fits"].waitForExistence(timeout: 3),
            "Zoom Out did not reflow the page on screen to its two-column layout")
        // Back to Default, which forgets the site's zoom.
        choose(app, "menu.zoomReset")
    }

    /// Scroll Mode scrolls what is under the pointer when it begins (`PageScroll.swift`): on the
    /// TV a station list in its own scroll box beside a map could not be scrolled, since the
    /// remote moved only the page. On `/scrollers` the pointer starts over such a panel: Down
    /// jumps the panel, not the page, and once the panel is at its end the next jump goes to the
    /// page, as a desktop wheel chains. The page puts both positions in its title.
    @MainActor
    func testScrollModeScrollsThePanelUnderThePointer() {
        let app = launch(page: "/scrollers")
        openMenu(app)
        choose(app, "menu.toggleMode")
        // Scroll Mode keeps the menu open on itself; Menu closes it.
        expectFocus(app, on: "menu.toggleMode", "Scroll Mode after pressing it")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page in Scroll Mode")
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1.5)
        openMenu(app)
        let moved = scrollPositions(app)
        XCTAssertTrue(moved.panel > 0 && moved.page == 0, "Down did not scroll the panel alone: \(moved)")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after the menu")
        // Two more jumps of 60% of the panel reach its end (976 pixels of room); the fourth goes
        // to the page.
        for _ in 0..<3 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.8)
        }
        Thread.sleep(forTimeInterval: 1)
        openMenu(app)
        let chained = scrollPositions(app)
        XCTAssertTrue(
            chained.panel == 976 && chained.page > 0, "the panel's end did not hand on to the page: \(chained)")
    }

    /// With the thumb moving the pointer, the clickpad's arrows scroll what is under the pointer
    /// instead of moving it too (owner, 2026-11-08); with Clicks Only they still move the pointer,
    /// the only way left to move it, and nothing scrolls.
    @MainActor
    func testArrowsScrollWhenTheTouchSurfaceMovesThePointer() {
        let app = launch(page: "/scrollers", arguments: ["-settings.touchSurface", "movePointer"])
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1.5)
        openMenu(app)
        let moved = scrollPositions(app)
        XCTAssertTrue(moved.panel > 0 && moved.page == 0, "Down did not scroll the panel under the pointer: \(moved)")

        let clicksOnly = launch(page: "/scrollers", arguments: ["-settings.touchSurface", "clicksOnly"])
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1.5)
        openMenu(clicksOnly)
        let still = scrollPositions(clicksOnly)
        XCTAssertTrue(still.panel == 0 && still.page == 0, "Down scrolled with Clicks Only: \(still)")
    }

    /// The panel's and the page's scroll positions from `/scrollers`' title in the menu's header
    /// ("Scrollers panel=420 page=0"), or (-1, -1).
    @MainActor
    private func scrollPositions(_ app: XCUIApplication) -> (panel: Int, page: Int) {
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Scrollers panel='")).firstMatch
        guard title.waitForExistence(timeout: 3) else { return (-1, -1) }
        let numbers = title.label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        return numbers.count == 2 ? (numbers[0], numbers[1]) : (-1, -1)
    }

    /// Website Settings' per-site choices: Right on Dark Pages turns it on for the site, the
    /// menu's Dark button shows it, the menu's Dark button turns it back to Default, and Reset
    /// This Site's alert hands focus back to the panel.
    @MainActor
    func testThisSiteChoicesAndReset() {
        let app = launch(page: "/article")
        openMenu(app)
        let darkButton = app.buttons["menu.toggleDarkPages"]
        XCTAssertEqual(darkButton.value as? String, "Off")
        choose(app, "menu.siteMore")
        expectWebsiteSettings(app)
        let dark = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Dark Pages'")
        XCTAssertTrue(pressDown(app, until: dark), "Dark Pages is not in Website Settings")
        // Default (Off), then On: Right steps the choice in place (`ChoiceStep`).
        XCUIRemote.shared.press(.right)
        let darkOn = NSPredicate(format: "hasFocus == true AND label == 'Dark Pages, On'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(darkOn).firstMatch.waitForExistence(timeout: 3),
            "Right did not turn Dark Pages on")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after This Site")
        openMenu(app)
        XCTAssertEqual(darkButton.value as? String, "On", "the menu does not show the site's Dark Pages")
        // The menu's Dark goes back to what the site would get anyway, which forgets the choice.
        // The menu stays open on it (`MenuBehavior.adjusts`).
        choose(app, "menu.toggleDarkPages")
        expectFocus(app, on: "menu.toggleDarkPages", "Dark after pressing it")
        XCTAssertTrue(waitForValue(darkButton, "Off"), "the menu's Dark did not go back to Off")
        choose(app, "menu.siteMore")
        expectWebsiteSettings(app)
        let reset = NSPredicate(format: "hasFocus == true AND label == 'Reset This Site'")
        XCTAssertTrue(pressDown(app, until: reset), "Reset This Site is not in This Site")
        XCUIRemote.shared.press(.select)
        let confirm = app.alerts.buttons["Reset"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "Reset This Site asked nothing")
        moveFocus(app, to: confirm)
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "This Site after its alert")
        XCTAssertTrue(app.descendants(matching: .any).matching(reset).firstMatch.waitForExistence(timeout: 3))
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after This Site")
    }

    /// Menu in a list Website Settings opens (Request As, Pointer Mode) goes back to Website
    /// Settings, not out of it. The rows changed least unfold under Privacy &
    /// Security, and Right and Left step them there as anywhere in the panel.
    @MainActor
    func testThisSiteListsAndPrivacyRows() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.siteMore")
        expectWebsiteSettings(app)
        let listed = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Default ('")
        let requestAs = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Request As'")
        XCTAssertTrue(pressDown(app, until: requestAs), "Request As is not in Website Settings")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(listed).firstMatch.waitForExistence(timeout: 3),
            "Request As did not open its list")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(requestAs).firstMatch.waitForExistence(timeout: 3),
            "Menu in Request As' list left This Site")
        let pointer = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Pointer Mode'")
        XCTAssertTrue(pressDown(app, until: pointer), "Pointer Mode is not in This Site")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(listed).firstMatch.waitForExistence(timeout: 3),
            "Pointer Mode did not open its list")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(pointer).firstMatch.waitForExistence(timeout: 3),
            "Menu in Pointer Mode's list left This Site")
        let privacy = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Privacy & Security'")
        XCTAssertTrue(pressDown(app, until: privacy), "Privacy & Security is not in This Site")
        XCUIRemote.shared.press(.select)
        let javaScript = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'JavaScript'")
        XCTAssertTrue(pressDown(app, until: javaScript), "JavaScript did not unfold under Privacy & Security")
        XCUIRemote.shared.press(.right)
        let off = NSPredicate(format: "hasFocus == true AND label == 'JavaScript, Off'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(off).firstMatch.waitForExistence(timeout: 3),
            "Right did not step JavaScript")
        XCUIRemote.shared.press(.left)
        let on = NSPredicate(format: "hasFocus == true AND label == 'JavaScript, On'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(on).firstMatch.waitForExistence(timeout: 3),
            "Left did not step JavaScript back")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after This Site")
    }

    /// Website Settings works in a private tab too, for private tabs only: 200% chosen there
    /// zooms the private page, and after a relaunch the site's page in a normal tab is at Default
    /// (175%) again.
    @MainActor
    func testThisSiteQuickRowInPrivateTab() {
        let privateApp = launch(page: "/find", arguments: ["-WBTestPrivate", "YES"])
        openMenu(privateApp)
        choose(privateApp, "menu.siteMore")
        expectWebsiteSettings(privateApp)
        let zoom = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Page Zoom'")
        XCTAssertTrue(pressDown(privateApp, until: zoom), "Page Zoom is not in Website Settings")
        XCUIRemote.shared.press(.select)
        let level = NSPredicate(format: "hasFocus == true AND label == '200%'")
        XCTAssertTrue(pressDown(privateApp, until: level, presses: 30), "200% is not in Page Zoom's list")
        XCUIRemote.shared.press(.select)
        let zoomed = NSPredicate(format: "label == 'Page Zoom, 200%'")
        XCTAssertTrue(
            privateApp.descendants(matching: .any).matching(zoomed).firstMatch.waitForExistence(timeout: 3),
            "200% did not zoom the private page")
        XCUIRemote.shared.press(.menu)
        expectFocus(privateApp, on: Self.surface, "the private page after Website Settings")
        openMenu(privateApp)
        XCTAssertEqual(privateApp.buttons["menu.zoomReset"].label, "200%")
        let app = launch(page: "/find")
        openMenu(app)
        XCTAssertEqual(
            app.buttons["menu.zoomReset"].label, "175%", "a private tab's zoom reached a normal tab or outlived the app"
        )
    }

    @MainActor
    func testCloseTabFromMenu() {
        let app = launch(page: "/find")
        openNewTab(app)
        openMenu(app)
        choose(app, "menu.closeTab")
        expectFocus(app, on: Self.surface, "the remaining tab's page after Close Tab")
    }

    @MainActor
    func testSettingsListAndBack() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.settings")
        expectFocus(app, notOn: Self.surface, "Settings")
        openSettingsPage(app, "Search")
        // The page's first row (Search Engine) opens a list.
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the Search Engine list")
        XCUIRemote.shared.press(.menu)
        expectFocusedLabel(app, "Search Engine", "the Search page after the list")
        XCUIRemote.shared.press(.menu)
        expectFocusedLabel(app, "Search", "Settings' first page after the Search page")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Settings")
    }

    /// Back in a pushed page goes back one page, to the row that opened it, and only the first page
    /// closes Settings (docs/bugs/2026-11-12-settings-pushed-page-back.md: Back in Search Engines,
    /// Ad Blocking, Userscripts and Edit Profile closed all of Settings). Every page of the first
    /// list, and every page those push, is pressed.
    @MainActor
    func testSettingsBackGoesBackOnePage() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.settings")
        let pages = [
            "General", "Search", "Appearance", "Reading", "Tabs", "Siri Remote", "Profiles", "Phone Remote", "Privacy",
            "iCloud", "About", "Advanced",
        ]
        // The rows each page pushes, by the start of their labels, and their identifiers.
        let pushed: [String: [(String, String)]] = [
            "General": [
                ("Ad Blocking", "settings.adBlocking"), ("Website Settings", "settings.websiteSettings"),
                ("Userscripts", "settings.userscripts"), ("Extensions", "settings.extensions"),
            ],
            "Search": [("Search Engines", "settings.searchEngines")],
            "Profiles": [("Me", "settings.profile.default")],
            "Advanced": [("My Filters", "settings.myFilters")],
        ]
        for page in pages {
            openSettingsPage(app, page)
            for (row, identifier) in pushed[page] ?? [] {
                let target = NSPredicate(format: "hasFocus == true AND label BEGINSWITH %@", row)
                XCTAssertTrue(
                    press(.up, app, until: target) || pressDown(app, until: target, presses: 30),
                    "\(page) has no \(row) row")
                XCUIRemote.shared.press(.select)
                Thread.sleep(forTimeInterval: 1)
                // The row is gone from the screen once its page is pushed over it. (A label is no
                // proof: My Filters' page starts with a switch named My Filters.)
                XCTAssertFalse(app.buttons[identifier].firstMatch.exists, "\(row) did not open")
                XCUIRemote.shared.press(.menu)
                expectFocusedLabel(app, row, "\(page) after Back in \(row)")
            }
            XCUIRemote.shared.press(.menu)
            expectFocusedLabel(app, page, "Settings' first page after Back in \(page)")
        }
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Back on Settings' first page")
    }

    /// The reading and zoom lists are long (15 and 21 choices, the owner asked for no ceiling,
    /// 2026-11-08): focus must scroll the list down to its last choice, and Menu must come back.
    @MainActor
    func testLongReadingListsScrollToTheirLastChoice() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.settings")
        // Down only: each row is below the one before it on its page.
        var openPage: String?
        for (page, title, last) in [
            ("Reading", "Minimum Font Size", "96 px"), ("Reading", "Text Size", "800%"),
            ("General", "Default Page Zoom", "1[.,]000%"),
        ] {
            if openPage != page {
                if openPage != nil { XCUIRemote.shared.press(.menu) }
                openSettingsPage(app, page)
                openPage = page
            }
            let row = NSPredicate(format: "hasFocus == true AND label BEGINSWITH %@", title)
            XCTAssertTrue(pressDown(app, until: row, presses: 70), "focus did not reach the \(title) row")
            XCUIRemote.shared.press(.select)
            // A regular expression, as the thousands separator follows the simulator's region.
            let end = NSPredicate(format: "hasFocus == true AND label MATCHES %@", last)
            XCTAssertTrue(pressDown(app, until: end), "focus did not reach \(last) in the \(title) list")
            XCUIRemote.shared.press(.menu)
            expectFocus(app, notOn: Self.surface, "Settings after the \(title) list")
        }
        XCUIRemote.shared.press(.menu)
        expectFocusedLabel(app, "General", "Settings' first page after General")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Settings")
    }

    @MainActor
    func testNativePlayer() {
        let app = launch(page: "/video")
        expectFocus(app, on: Self.surface, "the video page")
        // Holding Play/Pause plays the page's video in the native player, which takes focus.
        XCUIRemote.shared.press(.playPause, forDuration: 1.2)
        expectFocus(app, notOn: Self.surface, "the native player", timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        // Menu may first hide the player's controls; the next one closes it.
        pressMenu(app, until: [Self.surface])
        expectFocus(app, on: Self.surface, "the page after the native player closed")
    }

    /// A site's own full-screen request with Native Player, the default: the native player opens
    /// over the page and takes focus; Menu brings the page back.
    @MainActor
    func testPageFullScreenOpensTheNativePlayer() {
        let app = launch(page: "/fullscreen?anyclick=1")
        // The page asks for player 1's full screen on a click anywhere but its buttons.
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player for the page's request", timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        pressMenu(app, until: [Self.surface])
        openMenu(app)
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after the menu")
    }

    /// Site's Player (owner, 2026-11-08): the same request leaves the page full screen with the
    /// site's own controls, and no native player opens, so focus stays on the page. Menu leaves
    /// full screen. After that the menu must still open with focus in it: the browser's window
    /// remembered the page's surface while WebKit's full-screen window was key, and focus went back
    /// there under every screen opened later, so the menu showed with nothing focused and Menu sent
    /// the app to the background (docs/bugs/2026-11-08-menu-unfocused-after-full-screen.md).
    @MainActor
    func testSitesPlayerKeepsThePageFullScreen() {
        let app = launch(page: "/fullscreen?anyclick=1", arguments: ["-settings.fullScreenPlayer", "site"])
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 3)
        expectFocus(app, on: Self.surface, "the full-screen page with the site's player, not the native player")
        openMenu(app)
        XCTAssertTrue(
            app.staticTexts["Full screen: p1"].waitForExistence(timeout: 3),
            "the page did not go full screen with its own player")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the full-screen page after the menu")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Menu left full screen")
        openMenu(app)
        XCTAssertTrue(
            app.staticTexts["Full screen: none"].waitForExistence(timeout: 3), "Menu did not leave full screen")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after the menu")
    }

    /// Smart focus is the default, and the pointer is one held Select away, for this page only
    /// (DESIGN.md, "Hold Select for the pointer"): a hold shows the pointer and names it, a
    /// second hold returns to smart focus with no toast (the default is named nowhere), and the
    /// profile's choice is not written. A new document starts in smart focus again: before stage
    /// 6c the switch lasted until the tab moved to another site.
    @MainActor
    func testHoldSelectSwitchesThisPageToThePointerAndBack() {
        // Smart focus, what a new profile gets (`launch` gives the other tests the pointer).
        let app = launch(page: "/links", arguments: ["-settings.touchSurface", "links"])
        let surface = app.descendants(matching: .any)[Self.surface]
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "the page opened without smart focus's highlight")
        XCTAssertFalse(surface.label.contains("mode"), "smart focus is named on screen: \(surface.label)")

        // The status capsule names the pointer and keeps naming it. The toast that says it too
        // fades 1.6 s after the hold fires, about when the first accessibility query answers, so
        // the test does not wait for it (it missed the toast once in two runs).
        XCUIRemote.shared.press(.select, forDuration: 0.7)
        XCTAssertTrue(
            waitFor(surface, "label CONTAINS 'Pointer mode'"), "the page is not in the pointer: \(surface.label)")
        XCTAssertTrue(waitFor(ring, "exists == false"), "the highlight stayed with the pointer")
        expectFocus(app, on: Self.surface, "the page with the pointer")
        Thread.sleep(forTimeInterval: 2)

        XCUIRemote.shared.press(.select, forDuration: 0.7)
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "a second hold did not bring smart focus back")
        XCTAssertFalse(app.staticTexts["Smart Focus"].exists, "a toast named the default")
        XCTAssertFalse(surface.label.contains("mode"), "smart focus is named on screen: \(surface.label)")
        Thread.sleep(forTimeInterval: 2)

        // The pointer again, then the same address loads anew: the new document is in smart focus.
        XCUIRemote.shared.press(.select, forDuration: 0.7)
        XCTAssertTrue(waitFor(surface, "label CONTAINS 'Pointer mode'"), "the page is not in the pointer")
        openMenu(app)
        choose(app, "menu.reload")
        expectFocus(app, on: Self.surface, "the page after Reload")
        XCTAssertTrue(ring.waitForExistence(timeout: 8), "the reloaded page kept the pointer of the one before")
        XCTAssertFalse(surface.label.contains("mode"), "the new page is not in smart focus: \(surface.label)")
    }

    /// Waits up to 5 s for `predicate` to hold for `element`.
    @MainActor
    private func waitFor(_ element: XCUIElement, _ predicate: String) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: 5) == .completed
    }

    @MainActor
    func testReaderOnAndOff() {
        let app = launch(page: "/article")
        openMenu(app)
        // Reader keeps the menu open on itself; Select again turns it off.
        choose(app, "menu.reader")
        XCTAssertTrue(waitForValue(app.buttons["menu.reader"], "On"), "Reader did not turn on")
        expectFocus(app, on: "menu.reader", "Reader after pressing it")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitForValue(app.buttons["menu.reader"], "Off"), "Reader did not turn off")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after the menu")
    }

    @MainActor
    func testFind() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.find")
        expectFocus(app, notOn: Self.surface, "the find bar")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Find")
    }

    @MainActor
    func testPageDialog() {
        // The page calls alert() as soon as it loads.
        let app = launch(page: "/dialogs?auto=1")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 8), "the page's alert did not show")
        expectFocus(app, notOn: Self.surface, "the alert")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        expectFocus(app, on: Self.surface, "the page after its alert")
    }

    @MainActor
    func testBackgroundAndForeground() {
        let app = launch(page: "/find")
        expectFocus(app, on: Self.surface, "the page")
        XCUIRemote.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        expectFocus(app, on: Self.surface, "the page after the app came back")

        openMenu(app)
        choose(app, "menu.home")
        expectFocus(app, on: "start.first", "the start page")
        XCUIRemote.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        expectFocus(app, notOn: Self.surface, "the start page after the app came back")
    }

    /// The app switcher's card must not show private content. A private page was covered, but the
    /// native player was not: presented full screen, it takes the browser's view out of the window,
    /// and the cover was added to `view.window`, which was nil then (owner, Apple TV, 2026-11-08,
    /// docs/bugs/2026-11-08-app-switcher-private-video.md). The cover goes away when the app is
    /// back, and focus with it.
    @MainActor
    func testPrivacyCoverOverPrivatePageAndNativePlayer() {
        let app = launch(page: "/video", arguments: ["-WBTestPrivate", "YES"])
        openAppSwitcher()
        XCTAssertTrue(privacyCover(app).waitForExistence(timeout: 3), "no cover over a private page")
        app.activate()
        expectNoPrivacyCover(app, "after the app came back from the switcher")
        expectFocus(app, on: Self.surface, "the private page after the app came back")

        // Holding Play/Pause plays the page's video in the native player.
        XCUIRemote.shared.press(.playPause, forDuration: 1.2)
        expectFocus(app, notOn: Self.surface, "the native player", timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        openAppSwitcher()
        XCTAssertTrue(
            privacyCover(app).waitForExistence(timeout: 3), "no cover over a private tab's native player")
        app.activate()
        expectNoPrivacyCover(app, "after the app came back to the native player")
        pressMenu(app, until: [Self.surface])
    }

    /// A normal tab's page and native player show in the app switcher as they are.
    @MainActor
    func testNoPrivacyCoverOverNormalTab() {
        let app = launch(page: "/video")
        openAppSwitcher()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(privacyCover(app).exists, "a normal page was covered")
        app.activate()
        expectFocus(app, on: Self.surface, "the page after the app came back")
        XCUIRemote.shared.press(.playPause, forDuration: 1.2)
        expectFocus(app, notOn: Self.surface, "the native player", timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        openAppSwitcher()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(privacyCover(app).exists, "a normal tab's native player was covered")
        app.activate()
        pressMenu(app, until: [Self.surface])
    }

    @MainActor
    func testTabSwitch() {
        let app = launch(page: "/find")
        openNewTab(app)
        // The menu's first thumbnail is the current tab (the new one); the second, the page's.
        openMenu(app)
        choose(app, "menu.tab.1")
        expectFocus(app, on: Self.surface, "the page after switching tabs")
    }

    @MainActor
    func testStartPageRows() {
        let app = launch(page: nil)
        expectFocus(app, on: "start.first", "the start page at launch")
        var trail: [String] = []
        for _ in 0..<4 {
            XCUIRemote.shared.press(.down)
            trail.append(expectFocus(app, notOn: Self.surface, "the start page after Down"))
        }
        XCTAssertGreaterThan(Set(trail).count, 1, "Down never moved focus on the start page: \(trail)")
        for _ in 0..<6 {
            XCUIRemote.shared.press(.up)
            expectFocus(app, notOn: Self.surface, "the start page after Up")
        }
        // Up from the first shelf reaches the toolbar's address, not the control straight above
        // (design check of stage 6b; DESIGN.md, Focus): the address is what a new tab is for.
        expectFocus(app, on: "toolbar.address", "the address after Up to the top")
    }

    /// A page that cannot load shows the native error screen (DESIGN.md, Dialogs, toasts, errors),
    /// not a blank page, and focus is on it: before, the tab showed nothing and a toast named the
    /// system's error. Edit Address opens the search screen, and Menu comes back to it.
    @MainActor
    func testErrorScreenHoldsFocus() {
        // Nothing listens on this port of the Mac: the load fails with "cannot connect".
        let app = launch(page: nil, arguments: ["-WBOpenURL", "http://127.0.0.1:8399/"])
        expectFocus(app, on: "error.reload", "the error screen's Reload", timeout: 15)
        XCTAssertTrue(app.buttons["error.editAddress"].exists, "the error screen has no Edit Address")
        choose(app, "error.editAddress")
        Thread.sleep(forTimeInterval: 1)
        // Focus goes back to the control that opened the search screen (DESIGN.md, Focus).
        pressMenu(app, until: ["error.editAddress"])
    }

    // MARK: The toolbar (design stage 6a)

    /// The toolbar replaces the menu's 46 buttons with one row: it must sit inside the safe area,
    /// and focus must stop on at most ten controls (DESIGN.md, The toolbar). Dimmed controls keep
    /// their places and focus passes over them.
    @MainActor
    func testToolbarFitsTheSafeAreaWithAtMostTenStops() {
        let app = launch(page: "/find")
        ToolbarPath.raise(app)
        let safe = CGRect(x: 80, y: 60, width: 1760, height: 960)
        let controls = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'toolbar.'"))
        XCTAssertGreaterThanOrEqual(controls.count, 10, "the toolbar lost a control")
        for control in controls.allElementsBoundByIndex {
            XCTAssertTrue(
                safe.contains(control.frame), "\(control.identifier) is outside the safe area: \(control.frame)")
        }
        XCTAssertTrue(app.buttons["toolbar.sidebar"].isEnabled, "the sidebar is a stop since stage 6b")
        // Walk to the leading end, then count every stop to the trailing one.
        for _ in 0..<12 { XCUIRemote.shared.press(.left) }
        Thread.sleep(forTimeInterval: 0.5)
        var stops: [String] = [ToolbarPath.focusedControl(app).identifier]
        for _ in 0..<12 {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.4)
            let now = ToolbarPath.focusedControl(app).identifier
            if now == stops.last { break }
            stops.append(now)
        }
        // A first page has nothing to go back or forward to: from the Sidebar button focus passes
        // over Back and Forward to the page menu.
        XCTAssertEqual(
            Array(stops.prefix(2)), ["toolbar.sidebar", "toolbar.pageMenu"],
            "focus stopped on a dimmed control: \(stops)")
        for id in stops { XCTAssertTrue(app.buttons[id].isEnabled, "focus stopped on dimmed \(id): \(stops)") }
        XCTAssertLessThanOrEqual(stops.count, 10, "more than ten stops: \(stops)")
        XCTAssertTrue(stops.contains("toolbar.share"), "Share is a stop on a page since stage 6b: \(stops)")
    }

    /// Down and Back leave the toolbar for the page, and nothing collapses it by itself: the old
    /// chrome hid after 10 s while it was being read (owner, 2026-11-13).
    @MainActor
    func testDownAndBackLeaveTheToolbarAndNoTimerDoes() {
        let app = launch(page: "/find")
        ToolbarPath.raise(app)
        Thread.sleep(forTimeInterval: 6)
        expectFocus(app, on: "toolbar.address", "the toolbar, still up after 6 s")
        XCUIRemote.shared.press(.down)
        expectFocus(app, on: Self.surface, "the page after Down from the toolbar")
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Back in the toolbar")
        // The cycle: Play/Pause again opens the sidebar (stage 6b), and once more is the page.
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.playPause)
        // The sidebar's rows are list cells, which have no identifier; SidebarTests checks its focus.
        XCTAssertTrue(
            app.buttons["sidebar.newTab"].waitForExistence(timeout: 5), "the second Play/Pause opened no sidebar")
        XCUIRemote.shared.press(.playPause)
        expectFocus(app, on: Self.surface, "the page after the third Play/Pause")
    }

    /// Back on a tab's first page that no tab opened raises the toolbar; a second Back right after
    /// leaves the app, as Back does at the top of any tvOS app. Before, it closed the tab.
    @MainActor
    func testBackOnAFirstPageRaisesTheToolbarThenLeaves() {
        let app = launch(page: "/find")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.address", "the toolbar after Back on the first page")
        XCUIRemote.shared.press(.menu)
        let away = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "state == %d", XCUIApplication.State.runningBackground.rawValue), object: app
        )
        XCTAssertEqual(XCTWaiter().wait(for: [away], timeout: 5), .completed, "the second Back did not leave the app")
        app.activate()
    }

    /// A New Tab counts as opened by the tab you were on until it loads a page, so Back on its start
    /// page closes it and shows that tab again (owner, 2026-11-13).
    @MainActor
    func testBackOnANewTabReturnsToItsOpener() {
        let app = launch(page: "/find")
        ToolbarPath.raise(app)
        choose(app, "toolbar.newTab")
        expectFocus(app, on: "start.first", "the new tab's start page")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the opener's page after Back on the new tab")
        openMenu(app)
        XCTAssertFalse(app.descendants(matching: .any)["menu.tab.1"].exists, "Back left the new tab open")
        XCUIRemote.shared.press(.menu)
    }

    /// Up raises the toolbar only when the page is already at its top: an Up that scrolls the page
    /// to its top stops there (DESIGN.md, When the toolbar shows). The arrows jump the page while
    /// the thumb moves the pointer (`ArrowPress`).
    @MainActor
    func testUpRaisesTheToolbarOnlyFromTheTop() {
        let app = launch(page: "/find", arguments: ["-settings.touchSurface", "movePointer"])
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 1.5)
        expectFocus(app, on: Self.surface, "the page, after an Up that scrolled it to the top")
        XCUIRemote.shared.press(.up)
        expectFocus(app, on: "toolbar.address", "the toolbar after Up at the top")
    }

    /// In smart focus, the default, Up raises the toolbar only when nothing lies above the
    /// highlight and the page was already at its top; an Up that scrolled to the top stops there.
    /// `/find` has no link, so each Up there either scrolls or raises.
    @MainActor
    func testSmartFocusUpRaisesTheToolbarOnlyFromTheTop() {
        let app = launch(page: "/find", arguments: ["-settings.touchSurface", "links"])
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 1.5)
        expectFocus(app, on: Self.surface, "the page, after an Up that scrolled it to the top")
        XCUIRemote.shared.press(.up)
        expectFocus(app, on: "toolbar.address", "the toolbar after Up at the top in smart focus")
    }

    /// The page menu hangs from the toolbar's address field, and Pointer Mode's choices open beside
    /// it with a gap, as a system submenu does; they overlapped the menu by 24 points before.
    @MainActor
    func testPageMenuHangsFromTheToolbar() {
        let app = launch(page: "/find")
        openPageMenu(app)
        let field = app.buttons["toolbar.pageMenu"].frame
        let find = app.buttons["page.find"].frame
        XCTAssertGreaterThan(find.minY, field.maxY, "the page menu is not under the toolbar")
        XCTAssertEqual(find.minX, field.minX + 6, accuracy: 14, "the page menu does not start under the field")
        let menuEnd = find.maxX + 12
        choose(app, "page.pointerMode")
        let choice = app.buttons["page.sitePointerMode.smartFocus"].frame
        XCTAssertGreaterThanOrEqual(choice.minX, menuEnd + 8, "Pointer Mode's choices overlap the menu")
        XCUIRemote.shared.press(.menu)
        XCUIRemote.shared.press(.menu)
    }

    /// A private tab's pill says "Private" in words (DESIGN.md, Private browsing): colour alone
    /// must not carry the state, and the purple is gone.
    @MainActor
    func testPrivatePillSaysPrivate() {
        let app = launch(page: "/find", arguments: ["-WBTestPrivate", "YES"])
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.address", "the private tab's toolbar")
        XCTAssertTrue(app.buttons["toolbar.address"].label.hasPrefix("Private"), "the address does not say Private")
        XCUIRemote.shared.press(.down)
        let pill = app.descendants(matching: .any)["pill"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 3), "no pill within the 4 s after the toolbar")
        XCTAssertTrue(pill.label.hasPrefix("Private Tab"), "the pill does not say Private: \(pill.label)")
    }

    // MARK: The menu

    @MainActor
    func testMenuRowsUpAndDown() {
        let app = launch(page: "/find")
        openMenu(app)
        let library: Set<String> = [
            "menu.toggleBookmark", "menu.bookmarks", "menu.history", "menu.tabHistory", "menu.newPrivateTab",
            "menu.showQRCode", "menu.phoneRemote", "menu.sendToPhone", "menu.settings", "menu.controls",
        ]
        let rows: [(String, Set<String>)] = [
            (
                "TABS",
                ["menu.tab.0", "menu.tab.1", "menu.tab.2", "menu.tab.3", "menu.newTab", "menu.tabs", "menu.closeTab"]
            ),
            (
                "GO",
                [
                    "menu.back", "menu.forward", "menu.reload", "menu.stop", "menu.home", "menu.scrollToTop",
                    "menu.scrollToBottom", "menu.toggleMode", "menu.clearOverlays",
                ]
            ),
            (
                "PAGE",
                [
                    "menu.find", "menu.reader", "menu.toggleMobile", "menu.zoomOut", "menu.zoomReset", "menu.zoomIn",
                ]
            ),
            // LIBRARY wraps onto two rows; Down reaches each.
            ("LIBRARY, first row", library),
            ("LIBRARY, second row", library),
            (
                "THIS SITE",
                [
                    "menu.toggleSiteBlocking", "menu.toggleDarkPages", "menu.siteRequestAs", "menu.sitePopups",
                    "menu.siteAutoplay", "menu.siteJavaScript", "menu.siteFullScreen", "menu.siteMore",
                ]
            ),
        ]
        var trail: [String] = []
        for (name, members) in rows {
            XCUIRemote.shared.press(.down)
            trail.append(expectFocus(app, onAnyOf: members, "the \(name) row after Down"))
        }
        XCTAssertNotEqual(trail[3], trail[4], "Down did not move from LIBRARY's first row to its second")
        for (name, members) in rows.reversed().dropFirst() {
            XCUIRemote.shared.press(.up)
            expectFocus(app, onAnyOf: members, "the \(name) row after Up")
        }
        XCUIRemote.shared.press(.up)
        expectFocus(app, on: "menu.address", "the address bar after Up")
        // Above it, the header: the blocked count (the site's blocking switch) and the context slot.
        XCUIRemote.shared.press(.up)
        expectFocus(app, onAnyOf: ["menu.blocking", "menu.context"], "the header after Up")
        XCUIRemote.shared.press(.down)
        expectFocus(app, on: "menu.address", "the address bar after Down from the header")
    }

    /// Zoom In pressed three times: the menu stays open, focus stays on Zoom In, and the zoom
    /// shows each step (owner, 2026-11-08). Reopened, the Play/Pause menu starts on its address
    /// bar: only the page menu reopens on the last adjustment (2026-11-14).
    @MainActor
    func testZoomInKeepsMenuOpenAndFocus() {
        let app = launch(page: "/find")
        openMenu(app)
        let zoom = app.buttons["menu.zoomReset"]
        XCTAssertEqual(zoom.label, "175%")
        choose(app, "menu.zoomIn")
        for expected in ["200%", "250%", "300%"] {
            XCTAssertTrue(waitForLabel(zoom, expected), "the zoom did not reach \(expected): \(zoom.label)")
            expectFocus(app, on: "menu.zoomIn", "Zoom In at \(expected)")
            if expected != "300%" { XCUIRemote.shared.press(.select) }
        }
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after the menu")
        openMenu(app)
        // Back to Default for the other tests: the zoom is kept for the test server's host.
        choose(app, "menu.zoomReset")
        XCTAssertTrue(waitForLabel(zoom, "175%"))
        expectFocus(app, on: "menu.zoomReset", "the zoom after resetting it")
    }

    /// Home goes somewhere: the menu closes, and when it opens again it starts at the address bar,
    /// not on Home and not on the switch pressed before it.
    @MainActor
    func testHomeClosesMenuAndIsNotRemembered() {
        let app = launch(page: "/find")
        openMenu(app)
        choose(app, "menu.toggleMode")
        expectFocus(app, on: "menu.toggleMode", "Scroll Mode after pressing it")
        choose(app, "menu.home")
        expectFocus(app, on: "start.first", "the start page after Home")
        openMenu(app)
    }

    /// The page menu (DESIGN.md, The page menu) opens on Zoom. An adjustment keeps it open with
    /// focus on the button, and it reopens there on the same page; a row that goes somewhere
    /// (Find on Page) closes it and is forgotten, so it opens on Zoom again. The owner presses
    /// Zoom several times in a row and must not hunt for the button each time.
    @MainActor
    func testPageMenuOpensOnZoomAndReopensOnTheLastAdjustment() {
        let app = launch(page: "/find")
        openPageMenu(app)
        let level = app.descendants(matching: .any)["page.zoomReset"]
        XCTAssertEqual(level.value as? String, "175%, Default")
        choose(app, "page.zoomOut")
        XCTAssertTrue(waitForValue(level, "150%, This Site"), "Zoom's smaller did not reach 150%: \(level.value ?? "")")
        expectFocus(app, on: "page.zoomOut", "smaller, after pressing it")
        XCUIRemote.shared.press(.menu)
        // Any layer closes onto the control that opened it (DESIGN.md, Focus).
        expectFocus(app, on: "toolbar.pageMenu", "the toolbar's page menu control after the page menu")
        openPageMenu(app, focus: "page.zoomOut")
        choose(app, "page.find")
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: level)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "Find on Page left the page menu open")
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1)
        openPageMenu(app)
        // Back to Default: the zoom is kept for the test server's host.
        choose(app, "page.zoomReset")
        XCTAssertTrue(waitForValue(level, "175%, Default"), "Select on the level did not go back to Default")
    }

    /// A page too wide for 175% is fitted for that load only, so the site has no zoom of its own:
    /// the Zoom row must show the level the page is drawn at, not "Default (175%)".
    @MainActor
    func testPageMenuZoomRowShowsTheFittedLevel() {
        let app = launch(page: "/narrow")
        Thread.sleep(forTimeInterval: 1)
        openPageMenu(app)
        let level = app.descendants(matching: .any)["page.zoomReset"]
        XCTAssertTrue(
            waitForValue(level, "155%, Fitted"), "the Zoom row does not show the fit: \(level.value ?? "")")
        XCTAssertTrue(level.isEnabled, "a fitted page can go back to Default Page Zoom")
    }

    /// Pointer Mode is the site's lasting choice of three. Its row opens the choices on the one the
    /// site has; choosing one closes the menu, and the row then names it. Choosing what Default
    /// gives forgets the site's choice, which is how the test leaves the host clean.
    @MainActor
    func testPageMenuPointerModeChoices() {
        let app = launch(page: "/find", arguments: ["-settings.touchSurface", "movePointer"])
        openPageMenu(app)
        let row = app.buttons["page.pointerMode"]
        XCTAssertEqual(row.value as? String, "Pointer")
        choose(app, "page.pointerMode")
        expectFocus(app, on: "page.sitePointerMode.pointer", "the choice the site has")
        for id in ["page.sitePointerMode.smartFocus", "page.sitePointerMode.clicksOnly"] {
            XCTAssertTrue(app.buttons[id].exists, "\(id) is not a choice")
        }
        // Back returns to the rows, on Pointer Mode, without closing the menu.
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "page.pointerMode", "Pointer Mode after Back in its choices")
        choose(app, "page.pointerMode")
        choose(app, "page.sitePointerMode.smartFocus")
        expectFocus(app, on: "toolbar.pageMenu", "the toolbar after choosing a Pointer Mode")
        openPageMenu(app)
        XCTAssertEqual(row.value as? String, "Smart Focus", "the site did not keep Smart Focus")
        choose(app, "page.pointerMode")
        choose(app, "page.sitePointerMode.pointer")
    }

    /// In a private tab the page menu's choices are for private tabs only, in memory: Request
    /// Desktop Website switched there is as it was in a normal tab on the same site after a
    /// relaunch. Default asks every site for its desktop page, so the row starts checked.
    @MainActor
    func testPageMenuChoicesStayPrivate() {
        let privateApp = launch(page: "/find", arguments: ["-WBTestPrivate", "YES"])
        openPageMenu(privateApp)
        let desktop = privateApp.buttons["page.siteRequestDesktop"]
        XCTAssertEqual(desktop.value as? String, "On")
        choose(privateApp, "page.siteRequestDesktop")
        XCTAssertTrue(waitForValue(desktop, "Off"), "Request Desktop Website did not switch in the private tab")
        expectFocus(privateApp, on: "page.siteRequestDesktop", "Request Desktop Website after pressing it")
        XCUIRemote.shared.press(.menu)
        expectFocus(privateApp, on: "toolbar.pageMenu", "the private page's toolbar after the page menu")
        let app = launch(page: "/find")
        openPageMenu(app)
        XCTAssertEqual(
            app.buttons["page.siteRequestDesktop"].value as? String, "On",
            "a private tab's Request Desktop Website reached a normal tab or outlived the app")
    }

    /// Phone Remote's This Network (owner, 2026-11-08): Home is the default and its code opens the
    /// TV's own page; Shared is dimmed in a build without a public loader. With one (a launch's
    /// test loader here), Shared can be chosen, its code opens that page, and the TV keeps it.
    @MainActor
    func testPhoneRemoteNetworkChoice() {
        let secret = ["-WBPhoneRemoteSecret", "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA"]
        let loader = ["-WBRemoteLoaderURL", "https://loader.example/remote/"]
        func open(_ arguments: [String]) -> XCUIApplication {
            let app = launch(page: nil, arguments: secret + arguments)
            openMenu(app)
            choose(app, "menu.phoneRemote")
            XCTAssertTrue(app.buttons["phoneRemote.network.home"].waitForExistence(timeout: 5), "This Network")
            return app
        }
        func shows(_ app: XCUIApplication, _ prefix: String) -> Bool {
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
                .waitForExistence(timeout: 10)
        }

        var app = open(["-settings.phoneRemoteNetwork", "home"])
        XCTAssertTrue(app.buttons["phoneRemote.network.home"].isSelected, "Home is chosen")
        XCTAssertFalse(app.buttons["phoneRemote.network.shared"].isEnabled, "Shared needs a public loader")
        XCTAssertTrue(shows(app, "http://"), "the code opens the TV's own page")

        app = open(loader + ["-settings.phoneRemoteNetwork", "home"])
        let shared = app.buttons["phoneRemote.network.shared"]
        XCTAssertTrue(shared.isEnabled)
        moveFocus(app, to: shared)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(shows(app, "https://loader.example/remote/"), "the code opens the public page")
        XCTAssertTrue(shared.isSelected)

        // Kept: the next launch (without the override) still has Shared; then back to Home.
        app = open(loader)
        XCTAssertTrue(app.buttons["phoneRemote.network.shared"].isSelected, "the TV kept the choice")
        let home = app.buttons["phoneRemote.network.home"]
        moveFocus(app, to: home)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(shows(app, "http://"))
    }

    /// Settings > Phone Remote lists the paired phones, and removing one leaves the other (owner,
    /// 2026-11-08: "I don't want to forget all of them at once"). Two real phones pair over the
    /// WebSocket, each with the code it reads off the Phone Remote screen: the code is one-time,
    /// so the second needs the new code the screen shows. Left alone, the code rotates within a
    /// minute; the old one still pairs for 15 s. After Remove, the TV refuses the removed phone's
    /// credential and still accepts the other one's. The launch runs the code's times at half
    /// length (`-WBTestTimeScale`): 30 s and 7.5 s, still long enough for a screenshot to find the
    /// new code inside the grace.
    @MainActor
    func testRemoveOnePairedPhone() async throws {
        let code = RemotePairing.generate()
        let testPhone = RemotePairing.generate()
        let scale = 0.5
        let app = launch(
            page: nil,
            arguments: [
                "-WBPhoneRemoteSecret", Base64URL.encode(testPhone.secret), "-WBPhoneRemoteCode",
                Base64URL.encode(code.secret), "-WBTestTimeScale", String(scale),
            ])
        // Each phone scans the code on the Phone Remote screen. The code is one-time: once the first
        // phone pairs, the screen shows a new one, and the old one is refused.
        openMenu(app)
        choose(app, "menu.phoneRemote")
        var shown: RemotePairing?
        for _ in 0..<20 where shown == nil {
            shown = ScreenCode.read()
            if shown == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        XCTAssertEqual(shown, code, "the screen shows the launch's code")
        let scanned = try XCTUnwrap(shown, "no code could be read off the screen")
        var kitchen: RemotePairing?
        for _ in 0..<20 where kitchen == nil {
            kitchen = await PhoneClient.enrol(scanned, name: "Kitchen iPhone")
            if kitchen == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        let first = try XCTUnwrap(kitchen, "no phone could pair with the code")
        let next = try await ScreenCode.next(after: code)
        XCTAssertNotEqual(next, code, "the screen shows a new code at once")
        let photo = await PhoneClient.enrol(code, name: "Photo of the old code")
        XCTAssertNil(photo, "the used code paired a second phone")
        let hall = await PhoneClient.enrol(next, name: "Hall iPad")
        let second = try XCTUnwrap(hall, "the new code did not pair the second phone")
        let third = try await ScreenCode.next(after: next)
        // Nobody pairs now: within a minute the code on screen rotates by itself, so a photo of an
        // idle screen stops working. The code it replaced still opens a pairing for 15 s, for a
        // camera that was reading it, and after that nothing (both at this launch's scale).
        let started = Date()
        let rotation = CodeSchedule.rotation * scale
        let grace = CodeSchedule.rotationGrace * scale
        let rotated = try await ScreenCode.next(after: third, within: Int(rotation) + 15)
        XCTAssertNotEqual(rotated, third)
        let lateCamera = await PhoneClient.connect(third)
        XCTAssertEqual(lateCamera?.hello["enrol"] as? Bool, true, "the code that just rotated no longer pairs")
        lateCamera?.close()
        try await Task.sleep(for: .seconds(grace + 2))
        let photo2 = await PhoneClient.connect(third)
        XCTAssertNil(photo2, "the rotated code still opens a pairing after its grace")
        XCTAssertLessThan(Date().timeIntervalSince(started), rotation + grace + 25)
        choose(app, "phoneRemote.done")

        openMenu(app)
        choose(app, "menu.settings")
        openSettingsPage(app, "Phone Remote")
        let rows = app.buttons.matching(identifier: "settings.pairedPhone")
        let kitchenRow = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Kitchen iPhone'")
        XCTAssertTrue(pressDown(app, until: kitchenRow, presses: 70), "focus did not reach the Kitchen iPhone row")
        XCTAssertEqual(rows.count, 2, "both phones are listed")
        XCTAssertTrue(rows.matching(NSPredicate(format: "label BEGINSWITH 'Hall iPad'")).firstMatch.exists)

        XCUIRemote.shared.press(.select)
        // The row offers Rename and Remove; Remove asks again.
        let removeChoice = app.buttons["settings.pairedPhone.remove.destructive"].firstMatch
        XCTAssertTrue(removeChoice.waitForExistence(timeout: 5), "the row offers Remove")
        focusInDialog(app, "settings.pairedPhone.remove.destructive")
        XCUIRemote.shared.press(.select)
        let remove = app.alerts.buttons["Remove"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "Remove asks first")
        moveFocus(app, to: remove)
        XCUIRemote.shared.press(.select)

        let oneLeft = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [oneLeft], timeout: 5), .completed, "one row is left")
        XCTAssertTrue(rows.firstMatch.label.hasPrefix("Hall iPad"), "the other phone stays: \(rows.firstMatch.label)")
        let removed = await PhoneClient.connect(first)
        XCTAssertNil(removed, "the TV still accepts the removed phone")
        let kept = await PhoneClient.connect(second)
        XCTAssertNotNil(kept, "the TV refused the phone that was not removed")
        XCTAssertNil(kept?.hello["enrol"], "the kept phone needs no new code")
        kept?.close()
        // The old code was replaced with the removal, so a copy of it pairs nobody.
        let again = await PhoneClient.enrol(code, name: "Copy")
        XCTAssertNil(again, "the old code still pairs a phone")
    }

    /// My Filters on the TV (docs/engine.md, My Filters): Settings > Ad Blocking > My Filters lists
    /// the rules one row per line, and a rule typed with the TV keyboard in Add Rule… becomes a row
    /// and counts; the row's Delete Rule takes it away again. Typing is slow with a Siri Remote,
    /// but it must be possible without a phone.
    @MainActor
    func testMyFiltersWithTheTVKeyboard() throws {
        let app = launch(page: nil, arguments: ["-WBProfile", "default"])
        openMenu(app)
        choose(app, "menu.settings")
        // My Filters is engine work, so it is in Advanced (DESIGN.md, Panels and Settings).
        openSettingsPage(app, "Advanced")
        let mine = NSPredicate(
            format: "hasFocus == true AND (identifier == 'settings.myFilters' OR label BEGINSWITH 'My Filters')")
        XCTAssertTrue(pressDown(app, until: mine, presses: 20), "Advanced has no My Filters row")
        XCUIRemote.shared.press(.select)
        let add = NSPredicate(
            format: "hasFocus == true AND (identifier == 'myFilters.add' OR label BEGINSWITH 'Add Rule')")
        XCTAssertTrue(pressDown(app, until: add, presses: 6), "My Filters has no Add Rule… button")
        XCUIRemote.shared.press(.select)
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Add Rule asks for the rule")
        moveFocus(app, to: field)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        app.typeText("##.wb-ui-test")
        XCUIRemote.shared.press(.menu)
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        moveFocus(app, to: save)
        XCUIRemote.shared.press(.select)
        // A run stopped halfway leaves its rule; every copy goes, and the count follows.
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS '##.wb-ui-test'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "the typed rule is not a row")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]+ rules?' OR label == 'Converting…'"))
                .firstMatch.waitForExistence(timeout: 5), "the rules are not counted")
        let onRow = NSPredicate(format: "hasFocus == true AND label CONTAINS '##.wb-ui-test'")
        for _ in 0..<3 where rows.firstMatch.exists {
            XCTAssertTrue(
                press(.down, app, until: onRow) || press(.up, app, until: onRow), "focus did not reach the rule's row")
            XCUIRemote.shared.press(.select)
            let delete = app.buttons["Delete Rule"].firstMatch
            XCTAssertTrue(delete.waitForExistence(timeout: 5), "the row offers Delete Rule")
            moveFocus(app, to: delete)
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertFalse(rows.firstMatch.exists, "the deleted rule is still a row")
    }

    /// A paired phone can be renamed on the TV (owner, 2026-11-08: tell the phones apart): the row
    /// offers Rename, the name typed replaces the phone's own, and the row shows its details.
    @MainActor
    func testRenamePairedPhone() async throws {
        let code = RemotePairing.generate()
        let app = launch(
            page: nil,
            arguments: [
                "-WBPhoneRemoteSecret", Base64URL.encode(RemotePairing.generate().secret), "-WBPhoneRemoteCode",
                Base64URL.encode(code.secret),
            ])
        var phone: RemotePairing?
        for _ in 0..<20 where phone == nil {
            phone = await PhoneClient.enrol(code, name: "iPhone · Safari")
            if phone == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        XCTAssertNotNil(phone, "no phone could pair with the code")
        openMenu(app)
        choose(app, "menu.settings")
        openSettingsPage(app, "Phone Remote")
        let row = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'iPhone · Safari'")
        XCTAssertTrue(pressDown(app, until: row, presses: 70), "focus did not reach the phone's row")
        XCUIRemote.shared.press(.select)
        let rename = app.buttons["settings.pairedPhone.rename"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5), "the row offers Rename")
        focusInDialog(app, "settings.pairedPhone.rename")
        XCUIRemote.shared.press(.select)
        let field = app.textFields["settings.pairedPhone.name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Rename asks for a name")
        moveFocus(app, to: field)
        XCUIRemote.shared.press(.select)
        try await Task.sleep(for: .seconds(1))
        app.typeText("Living Room iPhone")
        XCUIRemote.shared.press(.menu)
        let save = app.buttons["settings.pairedPhone.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        moveFocus(app, to: save)
        XCUIRemote.shared.press(.select)
        let renamed = app.buttons.matching(identifier: "settings.pairedPhone")
            .matching(NSPredicate(format: "label BEGINSWITH 'Living Room iPhone'")).firstMatch
        XCTAssertTrue(renamed.waitForExistence(timeout: 5), "the row did not take the new name")
    }

    /// The typed code (owner, 2026-11-08): the Phone Remote screen shows the QR code's short code
    /// under it; a phone that types it waits, the TV asks "Allow a new phone?" with the number the
    /// phone shows, with focus on Deny so a stray Select refuses, and only Allow pairs the phone.
    /// Only the Siri Remote answers it: an already paired phone's Select, Back and Home change
    /// nothing while it is open.
    @MainActor
    func testTypedCodeAsksTheTV() async throws {
        let code = RemotePairing.generate()
        let pairedPhone = RemotePairing.generate()
        let app = launch(
            page: nil,
            arguments: [
                "-WBPhoneRemoteSecret", Base64URL.encode(pairedPhone.secret), "-WBPhoneRemoteCode",
                Base64URL.encode(code.secret),
            ])
        openMenu(app)
        choose(app, "menu.phoneRemote")
        let short = ShortCode.of(code)
        let label = app.staticTexts["phoneRemote.shortCode"]
        XCTAssertTrue(label.waitForExistence(timeout: 10), "no short code under the QR code")
        XCTAssertEqual(label.label, "Or type \(ShortCode.display(short))", "the short code is the QR code's")

        let request = await PhoneClient.requestApproval(ShortCode.pairing(short), name: "Typed iPhone")
        let (phone, match) = try XCTUnwrap(request, "the typed code did not ask the TV")
        let deny = app.buttons["tvOnly.approval.deny"]
        XCTAssertTrue(deny.waitForExistence(timeout: 10), "the TV did not ask")
        let question = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Typed iPhone wants to use this browser'")
        ).firstMatch
        XCTAssertTrue(question.exists, "the question names the phone")
        let onTV = question.label.split(separator: " ").last.map { String($0.dropLast()) }
        expectFocus(app, on: "tvOnly.approval.deny", "Deny, first")
        // A phone that is already paired presses Select, Back and Home: the question stays.
        let paired = await PhoneClient.connect(pairedPhone)
        XCTAssertNotNil(paired, "the paired phone did not connect")
        for button in ["select", "back", "home"] { await paired?.send(["t": "btn", "b": button]) }
        try await Task.sleep(for: .seconds(1.5))
        paired?.close()
        XCTAssertTrue(deny.exists && app.buttons["tvOnly.approval.allow"].exists, "a phone's press answered the TV")
        expectFocus(app, on: "tvOnly.approval.deny", "Deny, after the phone's presses")
        moveFocus(app, to: app.buttons["tvOnly.approval.allow"])
        XCUIRemote.shared.press(.select)
        let credential = await phone.enrolled(timeout: 10)
        XCTAssertNotNil(credential, "Allow did not pair the phone")
        XCTAssertEqual(onTV, match, "the TV and the phone show the same number")
        XCTAssertFalse(deny.waitForExistence(timeout: 1) && deny.isHittable, "the question stayed after Allow")
        // The typed code was used: the screen shows a new short code, and the old one is refused.
        let again = await PhoneClient.connect(ShortCode.pairing(short))
        XCTAssertNil(again, "the used typed code opened a session")
        XCTAssertNotEqual(label.label, "Or type \(ShortCode.display(short))", "the short code did not change")
    }

    /// Every menu row has at most eight buttons, and every button lies inside the screen once the
    /// menu has scrolled to its row. A ninth button in the PAGE row once pushed the row past both
    /// edges, and only the owner's TV showed it. The menu scrolls since 2026-11-08, so each row is
    /// checked after focus has moved to it. THIS SITE's buttons are dimmed on the start page, not
    /// gone.
    @MainActor
    func testMenuRowsFitTheScreen() {
        for page in ["/find", nil] as [String?] {
            let name = page ?? "the start page"
            let app = launch(page: page)
            openMenu(app)
            let screen = app.frame
            let header: Set<String> = [
                "menu.profiles", "menu.address", "menu.blocking", "menu.pageMenu", "menu.context",
            ]
            var rows: [Int: [String]] = [:]
            for button in app.buttons.allElementsBoundByIndex {
                let id = button.identifier
                guard id.hasPrefix("menu."), !header.contains(id) else { continue }
                rows[Int(button.frame.midY / 40), default: []].append(id)
            }
            XCTAssertEqual(
                rows.count, 6, "\(name): expected TABS, GO, PAGE, two LIBRARY rows and THIS SITE, got \(rows)")
            for (_, ids) in rows.sorted(by: { $0.key < $1.key }) {
                XCTAssertLessThanOrEqual(ids.count, 8, "\(name): a menu row has more than eight buttons: \(ids)")
                // Down until focus is in this row: the menu scrolls it into view.
                let members = Set(ids)
                let inRow = NSPredicate(format: "hasFocus == true AND identifier IN %@", members)
                XCTAssertTrue(pressDown(app, until: inRow, presses: 8), "\(name): focus did not reach \(ids)")
                Thread.sleep(forTimeInterval: 0.6)
                for id in ids {
                    let frame = app.buttons[id].frame
                    XCTAssertTrue(
                        screen.contains(frame), "\(id) on \(name) is cut off: \(frame) is not inside \(screen)")
                }
            }
            for id in ["menu.toggleSiteBlocking", "menu.siteRequestAs", "menu.siteJavaScript", "menu.siteMore"] {
                XCTAssertTrue(
                    app.buttons[id].exists, "\(id) left the menu on \(name); buttons are dimmed, never removed")
                if page == nil { XCTAssertFalse(app.buttons[id].isEnabled, "\(id) is not dimmed on \(name)") }
            }
        }
    }

    /// Block Ads in THIS SITE turns blocking off for the site in one press, with the menu kept
    /// open on it; the page reloads when the menu closes. The test puts it back, since a normal
    /// tab's choice is kept for the test server's host.
    @MainActor
    func testPauseBlockingFromMenu() {
        let app = launch(page: "/find")
        openMenu(app)
        let blocking = app.buttons["menu.toggleSiteBlocking"]
        XCTAssertEqual(blocking.value as? String, "On")
        choose(app, "menu.toggleSiteBlocking")
        expectFocus(app, on: "menu.toggleSiteBlocking", "Block Ads after pressing it")
        XCTAssertTrue(waitForValue(blocking, "Off"), "the site's blocking did not turn off")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitForValue(blocking, "On"), "the site's blocking did not turn on again")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after the menu")
    }

    /// In a private tab the same button works, for private tabs only: the choice lives in memory,
    /// so after a relaunch the site's page in a normal tab still blocks.
    @MainActor
    func testPauseBlockingInPrivateTab() {
        let privateApp = launch(page: "/find", arguments: ["-WBTestPrivate", "YES"])
        openMenu(privateApp)
        choose(privateApp, "menu.toggleSiteBlocking")
        XCTAssertTrue(waitForValue(privateApp.buttons["menu.toggleSiteBlocking"], "Off"))
        XCUIRemote.shared.press(.menu)
        expectFocus(privateApp, on: Self.surface, "the private page after the menu")
        let app = launch(page: "/find")
        openMenu(app)
        XCTAssertEqual(
            app.buttons["menu.toggleSiteBlocking"].value as? String, "On",
            "a private tab's choice reached a normal tab or outlived the app")
    }

    /// THIS SITE's switches work in a private tab, for private tabs only (memory): JavaScript and
    /// Pop-ups change there, and after a relaunch a normal tab on the same site has neither.
    @MainActor
    func testThisSiteSwitchesStayPrivate() {
        let privateApp = launch(page: "/find", arguments: ["-WBTestPrivate", "YES"])
        openMenu(privateApp)
        let javaScript = privateApp.buttons["menu.siteJavaScript"]
        let popups = privateApp.buttons["menu.sitePopups"]
        XCTAssertEqual(javaScript.value as? String, "On")
        choose(privateApp, "menu.siteJavaScript")
        XCTAssertTrue(waitForValue(javaScript, "Off"), "JavaScript did not turn off in the private tab")
        expectFocus(privateApp, on: "menu.siteJavaScript", "JavaScript after pressing it")
        choose(privateApp, "menu.sitePopups")
        XCTAssertTrue(waitForValue(popups, "Block"), "Pop-ups did not step to Block in the private tab")
        XCUIRemote.shared.press(.menu)
        expectFocus(privateApp, on: Self.surface, "the private page after the menu")
        let app = launch(page: "/find")
        openMenu(app)
        XCTAssertEqual(
            app.buttons["menu.siteJavaScript"].value as? String, "On",
            "a private tab's JavaScript choice reached a normal tab or outlived the app")
        XCTAssertEqual(
            app.buttons["menu.sitePopups"].value as? String, "Default (After a Click)",
            "a private tab's Pop-ups choice reached a normal tab or outlived the app")
    }

    /// Any of This Site's choices works in a private tab the same way; the menu's Dark is the
    /// one a single press reaches. It is the site's choice in private tabs only, so a normal tab
    /// on the same site after a relaunch is not darkened.
    @MainActor
    func testPrivateDarkPagesStayPrivate() {
        let privateApp = launch(page: "/article", arguments: ["-WBTestPrivate", "YES"])
        openMenu(privateApp)
        XCTAssertEqual(privateApp.buttons["menu.toggleDarkPages"].value as? String, "Off")
        choose(privateApp, "menu.toggleDarkPages")
        XCTAssertTrue(
            waitForValue(privateApp.buttons["menu.toggleDarkPages"], "On"), "Dark did not apply in the private tab")
        let app = launch(page: "/article")
        openMenu(app)
        XCTAssertEqual(
            app.buttons["menu.toggleDarkPages"].value as? String, "Off",
            "a private tab's Dark Pages reached a normal tab or outlived the app")
    }

    /// Holding Select on the menu's Back opens Tab History, as a held Back button does in a
    /// desktop browser (the remote's own Back cannot be held: tvOS takes it).
    @MainActor
    func testHoldBackInMenuOpensTabHistory() {
        let app = launch(page: "/branch?step=a")
        XCTAssertTrue(waitForAddress(app, containing: "step=b"), "the page did not move on to step b")
        openMenu(app)
        let back = app.buttons["menu.back"]
        moveFocus(app, to: back)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        // Tab History's map holds focus, on the current page (TabHistoryTests has the rest).
        let current = NSPredicate(
            format: "hasFocus == true AND identifier == 'tabHistory.map' AND label BEGINSWITH 'Branch step b'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(current).firstMatch.waitForExistence(timeout: 5),
            "holding Select on Back did not open Tab History on the current page")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Tab History")
        XCTAssertTrue(waitForAddress(app, containing: "step=b"), "holding Back also went back")
    }

    /// While page media plays, a Play/Pause tap goes to the media on the TV, so holding it is a
    /// way to the toolbar (owner, 2026-11-08): the hold raises it, not the native player. The
    /// toolbar is not presented, so the audio plays on under it; the test server's log shows its
    /// `audio=playing` reports.
    @MainActor
    func testHoldPlayPauseRaisesTheToolbarWhileMediaPlays() {
        let app = launch(page: "/audio?autoplay=1")
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.playPause, forDuration: 1.2)
        expectFocus(app, on: "toolbar.address", "the toolbar after holding Play/Pause over playing audio")
        Thread.sleep(forTimeInterval: 5)
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: Self.surface, "the page after Back in the toolbar")
    }

    @MainActor
    func testContextSlotPlaysVideo() {
        let app = launch(page: "/video")
        openMenu(app)
        let slot = app.buttons["menu.context"].firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 4), "the context slot is empty on a page with a video")
        XCTAssertEqual(slot.label, "Play Video")
        moveFocus(app, to: slot)
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player from the context slot", timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        pressMenu(app, until: [Self.surface])
    }

    @MainActor
    func testContextSlotSendsEnter() {
        // The page focuses a field of its form B as it loads.
        let app = launch(page: "/forms?focus=B")
        openMenu(app)
        let slot = app.buttons["menu.context"].firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 4), "the context slot is empty with a field active")
        XCTAssertEqual(slot.label, "Send Enter")
    }

    @MainActor
    func testContextSlotEmptyWithoutVideoOrField() {
        let app = launch(page: "/find")
        openMenu(app)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.buttons["menu.context"].exists, "the context slot offers something on a plain page")
    }

    // MARK: Helpers

    /// The full-screen view that holds focus while a page is on screen.
    static let surface = "browser.surface"

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches the app afresh: one tab, no hints (with `hints`, the Remote Controls Guide a fresh
    /// profile opens on), and `page` from the test server if given.
    /// TEST_RUNNER_WB_LAUNCH_ARGS adds arguments (space-separated), TEST_RUNNER_WB_APP_ENV
    /// environment variables (`NAME=value`, space-separated; scripts/sanitizers.sh).
    @MainActor
    private func launch(page: String?, hints: Bool = false, arguments: [String] = []) -> XCUIApplication {
        if page != nil { expectServer() }
        let app = XCUIApplication()
        // Most of these tests aim with the pointer, which starts in the middle of the screen. A
        // test of smart focus, the default since stage 6c, passes its own Pointer Mode.
        let surface = arguments.contains("-settings.touchSurface") ? [] : ["-settings.touchSurface", "movePointer"]
        app.launchArguments =
            ["-settings.showHints", hints ? "YES" : "NO", "-settings.restoreTabs", "NO"] + surface
            + PhoneClient.portArguments + arguments
        if let page { app.launchArguments += ["-WBOpenURL", server + page] }
        let extra = ProcessInfo.processInfo.environment["WB_LAUNCH_ARGS"] ?? ""
        app.launchArguments += extra.split(separator: " ").map(String.init)
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        if page != nil {
            expectFocus(app, on: Self.surface, "the page after launch", timeout: 10)
            // Let the page finish loading, so the menu shows its real state.
            Thread.sleep(forTimeInterval: 1.5)
        }
        return app
    }

    /// Stops the test when the test server does not answer. Without it every page loads empty, and
    /// the tests that need a page's content (a video, an active field, a narrow column, an alert)
    /// failed as if focus or the menu were wrong (docs/bugs/2026-11-07-focus-ui-tests-failing.md).
    @MainActor
    private func expectServer() {
        guard let url = URL(string: server + "/") else {
            XCTFail("The test server's address is not a URL: \(server)")
            return
        }
        let answered = XCTestExpectation(description: "the test server answers")
        let request = URLSession.shared.dataTask(with: url) { _, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { answered.fulfill() }
        }
        request.resume()
        let result = XCTWaiter().wait(for: [answered], timeout: 5)
        request.cancel()
        XCTAssertEqual(
            result, .completed,
            "No test server answers at \(server). Start /usr/bin/python3 scripts/test-server.py --port 8200 "
                + "(docs/testing.md); without it the pages are empty.")
    }

    /// Opens the menu and checks where focus starts: the address bar, or the button the menu
    /// remembers (`focus`).
    @MainActor
    private func openMenu(_ app: XCUIApplication, focus: String = "menu.address") {
        // Play/Pause raises the toolbar since design stage 6a; the old menu is behind its More.
        ToolbarPath.openMenu(app)
        expectFocus(app, on: focus, "the menu")
    }

    /// The page menu, from the toolbar's leading control in the address field (stage 6a), with
    /// focus on `focus`.
    @MainActor
    private func openPageMenu(_ app: XCUIApplication, focus: String = "page.zoomIn") {
        ToolbarPath.raise(app)
        choose(app, "toolbar.pageMenu")
        expectFocus(app, on: focus, "the page menu")
    }

    /// Waits up to 8 s for the page's address to contain `text`, opening the menu to read it and
    /// closing it again.
    @MainActor
    private func waitForAddress(_ app: XCUIApplication, containing text: String) -> Bool {
        let deadline = Date().addingTimeInterval(8)
        repeat {
            Thread.sleep(forTimeInterval: 1.5)
            openMenu(app)
            let address = app.buttons["menu.address"].label
            XCUIRemote.shared.press(.menu)
            expectFocus(app, on: Self.surface, "the page after reading its address")
            if address.contains(text) { return true }
        } while Date() < deadline
        return false
    }

    /// Waits up to 5 s for `element`'s label to read `label`.
    @MainActor
    private func waitForLabel(_ element: XCUIElement, _ label: String) -> Bool {
        let match = NSPredicate(format: "label == %@", label)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: match, object: element)], timeout: 5)
            == .completed
    }

    /// Waits up to 5 s for `element`'s value to read `value`.
    @MainActor
    private func waitForValue(_ element: XCUIElement, _ value: String) -> Bool {
        let match = NSPredicate(format: "value == %@", value)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: match, object: element)], timeout: 5)
            == .completed
    }

    /// A second tab, on the start page.
    @MainActor
    private func openNewTab(_ app: XCUIApplication) {
        openMenu(app)
        choose(app, "menu.newTab")
        // With no home page set, a new tab opens the start page, with focus on its first item.
        expectFocus(app, on: "start.first", "the start page of a new tab")
    }

    /// Presses Menu, at most six times, until one of `identifiers` holds focus. Each press
    /// waits for its result first, so no extra press reaches the screen underneath. The native
    /// player took two to five in the simulator (its controls, the resume prompt, then close),
    /// and XCUITest sees no named focused element inside it.
    @MainActor
    private func pressMenu(
        _ app: XCUIApplication, until identifiers: Set<String>, file: StaticString = #filePath, line: UInt = #line
    ) {
        for _ in 0..<6 {
            XCUIRemote.shared.press(.menu)
            let deadline = Date().addingTimeInterval(3)
            repeat {
                let focused = focusedElement(app)
                if focused.exists, identifiers.contains(focused.identifier) { return }
                Thread.sleep(forTimeInterval: 0.25)
            } while Date() < deadline
        }
        expectFocus(app, onAnyOf: identifiers, "after Menu", timeout: 0.5, file: file, line: line)
    }

    /// Two quick presses of the TV button: the app switcher, with the app inactive behind it.
    @MainActor
    private func openAppSwitcher() {
        XCUIRemote.shared.press(.home)
        XCUIRemote.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// The black cover the app puts over everything while it is inactive with private content
    /// on screen.
    @MainActor
    private func privacyCover(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["privacy.cover"]
    }

    @MainActor
    private func expectNoPrivacyCover(
        _ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: privacyCover(app))
        XCTAssertEqual(
            XCTWaiter().wait(for: [gone], timeout: 5), .completed, "the cover stayed \(what)", file: file, line: line)
    }

    /// Presses Down, at most 24 times, until an element matching `predicate` has focus.
    @MainActor
    private func pressDown(_ app: XCUIApplication, until predicate: NSPredicate, presses: Int = 24) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<presses {
            if match.exists { return true }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return match.exists
    }

    /// On Settings' first page, opens the page whose row starts with `title`.
    @MainActor
    private func openSettingsPage(
        _ app: XCUIApplication, _ title: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let row = NSPredicate(format: "hasFocus == true AND (label == %@ OR label BEGINSWITH %@)", title, title + ",")
        XCTAssertTrue(
            press(.up, app, until: row) || pressDown(app, until: row, presses: 14),
            "Settings has no \(title) page", file: file, line: line)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
    }

    /// Focus is on the row whose label is `title` or starts with it (a row's label carries its
    /// value after a comma). In a Form XCUITest reports the cell, so rows are found by label.
    @MainActor
    private func expectFocusedLabel(
        _ app: XCUIApplication, _ title: String, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let row = NSPredicate(format: "hasFocus == true AND (label == %@ OR label BEGINSWITH %@)", title, title + ",")
        let found = app.descendants(matching: .any).matching(row).firstMatch.waitForExistence(timeout: 5)
        if !found { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(found, "focus is not on \(title): \(what)", file: file, line: line)
    }

    /// Website Settings opens with focus on its first row, Block Ads and Trackers.
    @MainActor
    private func expectWebsiteSettings(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let first = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Block Ads and Trackers'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(first).firstMatch.waitForExistence(timeout: 5),
            "Block Ads is not focused first in Website Settings", file: file, line: line)
    }

    /// Presses `button`, at most 12 times, until an element matching `predicate` has focus.
    @MainActor
    private func press(_ button: XCUIRemote.Button, _ app: XCUIApplication, until predicate: NSPredicate) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<12 {
            if match.exists { return true }
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return match.exists
    }

    /// Moves focus to `identifier` in a confirmation dialog, whose buttons sit in a list that the
    /// frame-based `moveFocus` misjudges: Down, then Up, until it has focus.
    @MainActor
    private func focusInDialog(_ app: XCUIApplication, _ identifier: String) {
        let label = app.buttons[identifier].firstMatch.label
        let focused = NSPredicate(
            format: "hasFocus == true AND (identifier == %@ OR label == %@)", identifier, label)
        if press(.down, app, until: focused) || press(.up, app, until: focused) { return }
        print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
        XCTFail("could not move focus to \(identifier) (\(label)) in the dialog")
    }

    /// Moves focus to the element with `identifier` and selects it.
    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 3), "\(identifier) is not on screen")
        moveFocus(app, to: target)
        XCUIRemote.shared.press(.select)
    }

    /// Presses arrows toward `target` until it has focus.
    @MainActor
    private func moveFocus(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<24 {
            if target.hasFocus { return }
            let from = focusedElement(app)
            guard from.exists else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(target.identifier) \(target.label)")
    }

    @MainActor
    private func focusedElement(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        expectFocus(app, onAnyOf: [identifier], what, timeout: timeout, file: file, line: line)
    }

    @MainActor
    @discardableResult
    private func expectFocus(
        _ app: XCUIApplication, onAnyOf identifiers: Set<String>, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) -> String {
        waitForFocus(app, what, timeout: timeout, file: file, line: line) { identifiers.contains($0) }
    }

    /// Waits until something other than `excluded` holds focus; returns a description of it.
    @MainActor
    @discardableResult
    private func expectFocus(
        _ app: XCUIApplication, notOn excluded: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) -> String {
        waitForFocus(app, what, timeout: timeout, file: file, line: line) { $0 != excluded }
    }

    @MainActor
    @discardableResult
    private func waitForFocus(
        _ app: XCUIApplication, _ what: String, timeout: TimeInterval, file: StaticString, line: UInt,
        accepts: (String) -> Bool
    ) -> String {
        let deadline = Date().addingTimeInterval(timeout)
        var seen = "nothing"
        repeat {
            let element = focusedElement(app)
            if element.exists {
                seen = "\(element.identifier)|\(element.label)"
                if accepts(element.identifier) { return seen }
            } else {
                seen = "nothing"
            }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        // The tree shows what was on screen instead (WB-TREE lines, as in RemotePresses).
        print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
        XCTFail("Focus is wrong on \(what): \(seen) holds it", file: file, line: line)
        return seen
    }
}
