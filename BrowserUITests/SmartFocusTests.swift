//
//  SmartFocusTests.swift
//  BrowserUITests
//
//  Smart focus, what a new profile gets since stage 6c: the arrows move a
//  highlight between the page's links, buttons and fields, and Select clicks what it holds. The
//  tests launch with no Pointer Mode setting, so they check the default itself. The ring is a view of the
//  browser whose accessibility label is its element's name (`browser.linkRing`), so these tests
//  read where it is; the `/links` pages put the last click and their scroll positions in their
//  title, which the menu's header shows.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200` from the
//  repository (TEST_RUNNER_WB_SERVER overrides the address). Simulator only. See docs/testing.md.
//

import XCTest

nonisolated final class SmartFocusTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The arrows go where they point on a grid, from the sticky bar down into it, and Select
    /// clicks the element under the ring through the browser's click.
    @MainActor
    func testArrowsMoveTheRingAcrossAGridAndSelectClicks() {
        let app = launch(page: "/links")
        // The highlight starts on the page's first element, in the bar; Up keeps it there or walks
        // to it.
        XCTAssertTrue(press(.up, app, until: ["Home", "News", "Help"]), "Up never reached the sticky bar")
        XCTAssertTrue(press(.left, app, until: ["Home"]), "Left did not reach Home")
        XCUIRemote.shared.press(.down)
        expectRing(app, "r1c1", "Down from Home: the cell under it")
        XCUIRemote.shared.press(.right)
        expectRing(app, "r1c2", "Right in the first row")
        XCUIRemote.shared.press(.down)
        expectRing(app, "r2c2", "Down in the second column")
        XCUIRemote.shared.press(.left)
        expectRing(app, "r2c1", "Left in the second row")
        XCUIRemote.shared.press(.right)
        expectRing(app, "r2c2", "Right back")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(pageState(app).clicked, "r2c2", "Select did not click the ringed cell")
    }

    /// Down past the screen scrolls the page, and the ring stays in the middle band of the screen,
    /// never under the sticky bar.
    @MainActor
    func testRingStaysOnScreenWhileThePageScrolls() {
        let app = launch(page: "/links")
        XCTAssertTrue(press(.up, app, until: ["Home", "News", "Help"]), "Up never reached the sticky bar")
        XCTAssertTrue(press(.down, app, until: ["Deep link 2"], presses: 30), "Down never reached Deep link 2")
        expectRingInMiddleBand(app, "on Deep link 2")
        XCTAssertGreaterThan(pageState(app).page, 0, "the page did not scroll")
    }

    /// A list in its own scrolling panel: the ring walks down it and the panel scrolls with it,
    /// with the ring kept in the middle band; holding Down keeps moving; Select clicks the item.
    /// Item 15 lies past the panel's own bottom edge, so only a scroll of the panel can show it.
    /// The page may scroll as well: at the default zoom (175%) the panel is taller than the
    /// screen's middle band, and the page scrolls just enough to bring the ring into it. At 100%
    /// the page fits the screen and cannot scroll at all, so a check that it stayed at 0 tested
    /// nothing there and only failed at a larger zoom.
    ///
    /// Each move asks the page for its elements, one move at a time, and the app keeps at most two
    /// arrows that come meanwhile (`moveLinkFocus`). So the test waits for each press's move
    /// before the next, and judges the hold by how far it went, not how fast: fourteen presses
    /// 0.4 s apart, then "past Item 18 after two seconds of holding", passed alone and failed once
    /// in a full UI run on a loaded Mac (2026-12-17).
    @MainActor
    func testLongListInAPanelScrollsWithTheRing() {
        let app = launch(page: "/links?kind=list")
        XCTAssertTrue(press(.up, app, until: ["Item 1"], presses: 30), "Up never reached Item 1")
        for item in 2...15 {
            XCUIRemote.shared.press(.down)
            expectRing(app, "Item \(item)", "Down from Item \(item - 1)", timeout: 20)
        }
        expectRingInMiddleBand(app, "on Item 15")
        let state = pageState(app)
        XCTAssertGreaterThan(state.list, 0, "the panel did not scroll with the ring (the page scrolled \(state.page))")
        expectPageFocus(app)
        // A press moves one item; held, Down moves on after `linkRepeatDelay`, as often as the page
        // answers. A busy Mac gets fewer moves; only a first move slower than the hold gets one.
        XCUIRemote.shared.press(.down, forDuration: 3)
        let held = itemNumber(settledRingLabel(app))
        XCTAssertGreaterThan(held, 16, "holding Down moved the ring no further than one press: Item \(held)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            ToolbarPath.waitForTitle(app, containing: "clicked=item-\(held) ", timeout: 20),
            "Select did not click the ringed item (Item \(held)): \(ToolbarPath.pageTitle(app))")
    }

    /// A text field opens the TV keyboard's prompt, as a click with the pointer does, and the
    /// ring never lands on a link that a box covers.
    @MainActor
    func testFieldOpensThePromptAndCoveredLinkIsSkipped() {
        let app = launch(page: "/links?kind=form")
        // The form's row is at the top, above the pointer's starting place in the middle; Up lands
        // on whichever of its elements is nearest the middle, which depends on the zoom (Send at
        // 100%, the select at 175%), and Left walks the row to the field. The select's name is its
        // chosen option (`PageFunctions.linkName`), "One", not every option's text.
        XCTAssertTrue(
            press(.up, app, until: ["Your name", "One", "Agree", "Send"], presses: 10), "Up never reached the form")
        XCTAssertTrue(press(.left, app, until: ["Your name"], presses: 5), "Left never reached the field")
        var seen: Set<String> = []
        for _ in 0..<4 {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
            seen.insert(ringLabel(app))
        }
        XCTAssertTrue(seen.contains("After the cover"), "Down never reached the link under the box: \(seen)")
        XCTAssertFalse(seen.contains("Covered link"), "the ring landed on the covered link")
        XCTAssertTrue(press(.up, app, until: ["Your name"], presses: 5), "Up never got back to the field")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5), "no text prompt for the field")
    }

    /// The ring moves into a frame and clicks its button, from the same origin and from another.
    @MainActor
    func testRingReachesFrames() {
        for page in ["/links?kind=frame", "/links?kind=frame&cross=1"] {
            let app = launch(page: page)
            XCTAssertTrue(press(.up, app, until: ["Before the frame"], presses: 10), "no Before the frame on \(page)")
            XCUIRemote.shared.press(.down)
            expectRing(app, "Frame button A", "Down into the frame on \(page)")
            XCUIRemote.shared.press(.right)
            expectRing(app, "Frame button B", "Right in the frame on \(page)")
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(pageState(app).clicked, "frame-b", "the frame's button was not clicked on \(page)")
            expectPageFocus(app)
            XCUIRemote.shared.press(.down)
            expectRing(app, "After the frame", "Down out of the frame on \(page)")
        }
    }

    // MARK: The owner's site trial, 2026-11-14

    /// Down with nothing that way scrolls the page, and the ring's element with it, off screen.
    /// Select then shows the ring instead of clicking: it used to click where the element had
    /// been, on whatever the scroll had brought there (here a paragraph, which reports itself).
    @MainActor
    func testSelectWithNoRingOnScreenDoesNotClick() {
        let app = launch(page: "/links?kind=gap")
        expectRing(app, "Top link", "the ring starts on the page's first link")
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 0.8)
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(pageState(app).clicked, "none", "Select clicked with no ring on screen")
    }

    /// A display: none menu of 7,000 items before the content used up the scan's budget, and
    /// Down never reached a tile, only scrolled.
    @MainActor
    func testRingReachesContentAfterALargeHiddenMenu() {
        let app = launch(page: "/links?kind=hidden-menu")
        expectRing(app, "Logo", "the ring starts on the logo")
        XCTAssertTrue(
            press(.down, app, until: ["Tile 1", "Tile 2", "Tile 3"], presses: 3), "Down never reached a tile")
    }

    /// The three player shapes are each one target, reached from above and below, and Select
    /// starts each: a click-to-play poster, a frame from another origin that is all play layer,
    /// and a video under its own controls layer (the click lands on the layer).
    @MainActor
    func testPlayersAreTargetsAndSelectStartsThem() {
        let app = launch(page: "/links?kind=player")
        expectRing(app, "Above the players", "the ring starts above the players")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Play poster", "Down onto the poster")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Play in frame", "Down onto the player frame")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Video C", "Down onto the video")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(pageState(app).clicked, "layer", "Select did not reach the video's controls layer")
        expectPageFocus(app)
        XCUIRemote.shared.press(.up)
        expectRing(app, "Play in frame", "Up onto the player frame")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(pageState(app).clicked, "frame-play", "Select did not start the framed player")
        expectPageFocus(app)
        XCUIRemote.shared.press(.up)
        expectRing(app, "Play poster", "Up onto the poster")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(pageState(app).clicked, "poster", "Select did not click the poster")
    }

    /// A modal that lets clicks through round its panel: the ring stays in the modal whatever
    /// the arrows, reaches the close button in the corner of the panel's one big link, and once
    /// the modal is closed, the page.
    @MainActor
    func testRingStaysInAModalAndReachesItsCloseButton() {
        let app = launch(page: "/links?kind=modal")
        expectRing(app, "Promo", "the ring starts on the modal's link")
        var seen: Set<String> = []
        for button in [XCUIRemote.Button.down, .down, .left, .up, .up, .right] {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.6)
            stayOnThePage(app)
            seen.insert(ringLabel(app))
        }
        XCTAssertTrue(seen.isSubset(of: ["Promo", "Close"]), "the ring left the modal: \(seen)")
        XCTAssertTrue(press(.down, app, until: ["Promo"], presses: 3), "Down from Close never got back to Promo")
        XCUIRemote.shared.press(.up)
        expectRing(app, "Close", "Up from the big link onto its close button")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(pageState(app).clicked, "close", "Select did not click Close")
        expectPageFocus(app)
        XCTAssertTrue(
            press(.down, app, until: Set((1...18).map { "Card \($0)" }), presses: 4), "the page after the modal")
    }

    // MARK: Hover on Select (docs/bugs/2026-11-14-hover-menu-traps-down.md)

    /// The ring passing a navigation link no longer hovers it, so its `:hover` menu stays shut and
    /// Down from it reaches the grid in one press. Before, the menu opened under the ring and Down
    /// walked its items first (eight presses on the owner's site).
    @MainActor
    func testDownPassesAHoverMenuInOnePress() {
        let app = launch(page: "/links?kind=hover-menu")
        reachProducts(app)
        XCUIRemote.shared.press(.down)
        expectRing(app, in: ["r1c1", "r1c2", "r1c3"], "Down from Products: the grid, not the menu")
    }

    /// Select on the trigger hovers it and stops: the menu opens and nothing is clicked. Down then
    /// enters the menu, the menu stays open while the ring walks it, and Select on an item clicks
    /// the item: the page saw one click in all, the item's.
    @MainActor
    func testSelectOpensAHoverMenuAndDownEntersIt() {
        let app = launch(page: "/links?kind=hover-menu")
        reachProducts(app)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        expectRing(app, "Products", "Select on the trigger keeps the ring there")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Menu item 1", "Down from the opened trigger: into its menu")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Menu item 2", "Down in the open menu")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        let state = pageState(app)
        XCTAssertEqual(state.clicked, "menu-2", "Select on the menu's item did not click it")
        XCTAssertEqual(state.clicks, 1, "Select on the trigger clicked it as well as opening the menu")
    }

    /// Leaving the trigger and its menu ends the hover and closes the menu: back on the trigger,
    /// Down reaches the grid again. Up from the menu onto the trigger keeps it open.
    @MainActor
    func testLeavingAHoverMenuClosesIt() {
        let app = launch(page: "/links?kind=hover-menu")
        reachProducts(app)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.down)
        expectRing(app, "Menu item 1", "Down into the menu")
        XCUIRemote.shared.press(.up)
        expectRing(app, "Products", "Up from the menu onto its trigger")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Menu item 1", "the menu stayed open on the trigger")
        XCUIRemote.shared.press(.up)
        expectRing(app, "Products", "Up onto the trigger again")
        XCUIRemote.shared.press(.right)
        expectRing(app, "Help", "Right off the trigger: the menu's hover ends")
        XCUIRemote.shared.press(.left)
        expectRing(app, "Products", "Left back onto the trigger")
        XCUIRemote.shared.press(.down)
        expectRing(app, in: ["r1c1", "r1c2", "r1c3"], "Down after leaving: the menu closed")
        XCTAssertEqual(pageState(app).clicks, 0, "walking the menu clicked something")
    }

    /// A second Select on the trigger, its menu open, clicks it, once.
    @MainActor
    func testSecondSelectClicksTheTrigger() {
        let app = launch(page: "/links?kind=hover-menu")
        reachProducts(app)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        let state = pageState(app)
        XCTAssertEqual(state.clicked, "products", "the second Select did not click the trigger")
        XCTAssertEqual(state.clicks, 1)
    }

    /// A plain link, whose hover opens nothing, still clicks on the first Select.
    @MainActor
    func testPlainLinkClicksOnTheFirstSelect() {
        let app = launch(page: "/links?kind=hover-menu")
        reachProducts(app)
        XCUIRemote.shared.press(.right)
        expectRing(app, "Help", "Right from Products")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        let state = pageState(app)
        XCTAssertEqual(state.clicked, "help", "Select did not click the plain link")
        XCTAssertEqual(state.clicks, 1)
    }

    /// A hover that changes the page without adding a target (a caption shows) clicks on the
    /// first Select. One whose hover brings out a target (a preview player) takes two: the first
    /// stops at the hover, as for a menu, and the second clicks. This is the rule's cost.
    @MainActor
    func testHoverPreviewTakesTwoSelectsOnlyWhenATargetAppears() {
        let app = launch(page: "/links?kind=hover-preview")
        expectRing(app, "Still card", "the ring starts on the first card")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        var state = pageState(app)
        XCTAssertEqual(state.clicked, "still", "a caption that appeared on hover held the first Select back")
        expectPageFocus(app)
        XCUIRemote.shared.press(.right)
        expectRing(app, "Moving card", "Right onto the second card")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        state = pageState(app)
        XCTAssertEqual(state.clicked, "moving", "the second Select did not click the card")
        XCTAssertEqual(state.clicks, 2, "the preview's first Select clicked the card: want one click on each card")
    }

    // MARK: The owner's site trial, second round (2026-11-15)

    /// A popup that opens a moment after the page loaded takes the ring from the element its
    /// backdrop now covers, without an arrow: onto its autofocus button, else its first.
    /// docs/bugs/2026-11-15-ring-starts-behind-late-popup.md
    @MainActor
    func testLatePopupTakesTheRing() {
        var app = launch(page: "/links?kind=late-modal")
        expectRing(app, "Accept", "the popup's autofocus button, with no arrow pressed")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(pageState(app).clicked, "accept", "Select did not click the popup's button")
        app = launch(page: "/links?kind=late-modal&autofocus=0")
        expectRing(app, "Decline", "with no autofocus, the popup's first button")
    }

    /// Down from links over the top of a player's picture reaches the player, not its progress
    /// bar under the picture; Down again reaches the bar.
    /// docs/bugs/2026-11-15-down-skips-player-holding-links.md
    @MainActor
    func testDownFromLinksOverAPlayerReachesIt() {
        let app = launch(page: "/links?kind=player-links")
        // The player's box is nearer the screen's corner than the link inside it, so the ring
        // starts on the box; Up walks in, through the video, to the link at the top of the
        // picture (`nestedStep`: each holds the next, whose middle lies higher).
        expectRing(app, "Main player", "the ring starts on the player's box")
        XCUIRemote.shared.press(.up)
        expectRing(app, "Main video", "Up from the box: its video")
        XCUIRemote.shared.press(.up)
        expectRing(app, in: ["Channel", "Episode title"], "Up from the video: a link over the picture")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Main video", "Down from the links: the player's picture")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Progress", "Down again: the control row")
    }

    /// The ring on a player with no name reads "Video", and on a player frame its title. When
    /// Select replaces the poster with the player frame, the ring moves onto the player, so the
    /// film starts with the second Select, not the third.
    /// docs/bugs/2026-11-15-player-ring-has-no-name.md
    @MainActor
    func testPosterReplacedByItsPlayerKeepsTheRing() {
        let app = launch(page: "/links?kind=player-swap")
        expectRing(app, "Above the player", "the ring starts above the poster")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Video", "an unnamed poster reads as a video")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2)
        expectRing(app, "Film frame", "the ring moved onto the player that replaced the poster")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        let state = pageState(app)
        XCTAssertEqual(state.clicked, "frame-play", "the second Select did not start the player")
        XCTAssertEqual(state.clicks, 2, "the poster's click and the player's")
    }

    /// Select on a player that shows its controls on a click moves the ring into the controls,
    /// onto Play in the middle, and the next Select clicks Play.
    /// docs/bugs/2026-11-15-player-controls-unreachable.md
    @MainActor
    func testPlayerControlsTakeTheRingAfterSelect() {
        let app = launch(page: "/links?kind=player-controls")
        expectRing(app, "Above the player", "the ring starts above the player")
        XCUIRemote.shared.press(.down)
        expectRing(app, "Episode player", "Down onto the player")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2)
        expectRing(app, "Play", "the ring moved into the controls the click showed")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(pageState(app).clicked, "play", "the second Select did not click Play")
    }

    /// Select on a search button that the page hides, putting its search field where the button
    /// was: the ring moves onto the field, and the next Select opens the prompt. The ring was gone,
    /// and that Select only brought it back (first-time walkthrough, 2026-12-16, finding 6).
    @MainActor
    func testSearchButtonThatBecomesAFieldKeepsTheRing() {
        let app = launch(page: "/links?kind=search-swap")
        expectRing(app, "Above the search", "the ring starts above the search")
        XCTAssertTrue(press(.down, app, until: ["Open search"]), "Down did not reach the search button")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2)
        expectRing(app, "Search the site", "the ring moved onto the field that took the button's spot")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.textFields.firstMatch.waitForExistence(timeout: 5), "the Select after the change opened no prompt")
    }

    /// Select on a search box that the page hides, opening a search bar at the top of the page and
    /// focusing its field, far from the box: the ring moves onto that field, and the next Select
    /// opens the prompt. On YouTube's mobile site the ring was gone, and two more Selects reached
    /// the prompt (new-user walkthrough, 2026-12-17).
    @MainActor
    func testSearchBoxThatOpensABarElsewhereKeepsTheRingOnItsField() {
        let app = launch(page: "/links?kind=search-bar")
        XCTAssertTrue(press(.up, app, until: ["Open the search"]), "Up did not reach the search box")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 2)
        expectRing(app, "Search the videos", "the ring moved onto the field the page focused")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.textFields.firstMatch.waitForExistence(timeout: 5), "the Select after the change opened no prompt")
    }

    /// A new fragment keeps the page, and the ring with it: a script that writes the reading place
    /// into the address every 1.5 s, and a link that only sets #settings. A new path is another
    /// page, and the ring goes. Before, any change of address took the ring away, so the ticking
    /// script left a page without one.
    @MainActor
    func testFragmentChangeKeepsTheRingAndAPathChangeDoesNot() {
        let app = launch(page: "/links?kind=hash")
        XCTAssertTrue(press(.down, app, until: ["Open the settings tab"]), "Down did not reach the link")
        Thread.sleep(forTimeInterval: 3.5)
        expectRing(app, "Open the settings tab", "the script rewrote the fragment twice")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        expectRing(app, "Open the settings tab", "Select on a link that only sets #settings")
        XCTAssertTrue(press(.right, app, until: ["Show page two"]), "Right did not reach the button")
        XCUIRemote.shared.press(.select)
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: ring)
        XCTAssertEqual(
            XCTWaiter().wait(for: [gone], timeout: 3), .completed,
            "a new path is another page, yet the ring stayed on '\(ringLabel(app))'")
    }

    /// Held Select on a highlighted link opens the link menu (C5), which shows where the link goes,
    /// and Open in New Tab opens that address in a new tab after this one: the relative link's
    /// address is the one WebKit resolved, and Back on the new tab's first page returns to the page
    /// the link was on. On a `javascript:` link the hold does what it does off a link: it switches
    /// the page to the pointer.
    @MainActor
    func testHeldSelectOnALinkOpensItInANewTab() {
        let app = launch(page: "/link-actions")
        expectRing(app, "Target one", "the ring starts on the first link")
        XCUIRemote.shared.press(.select, forDuration: 0.7)
        let open = app.buttons["Open in New Tab"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5), "holding Select on a link opened no link menu")
        let address = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '/link-actions-target?n=one'"))
        XCTAssertTrue(address.firstMatch.exists, "the menu does not show where the link goes")
        XCTAssertTrue(app.buttons["Open in New Private Tab"].exists, "a normal tab's link menu has no private tab")
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: open)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 3), .completed, "focus did not start on the first row")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            ToolbarPath.waitForTitle(app, containing: "Link target one"), "the new tab did not open the link's address")
        expectPageFocus(app)
        // Back on the new tab's first page closes it, back to the tab the link was on.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Link actions"), "the link did not open in a new tab")

        // A javascript: link has no address to open elsewhere: no menu, the hold switches the page.
        expectPageFocus(app)
        XCTAssertTrue(press(.down, app, until: ["Script link"]), "Down never reached the script link")
        XCUIRemote.shared.press(.select, forDuration: 0.7)
        let surface = app.descendants(matching: .any)["browser.surface"]
        let pointer = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS 'Pointer mode'"), object: surface)
        XCTAssertEqual(
            XCTWaiter().wait(for: [pointer], timeout: 5), .completed, "the hold did not switch to the pointer")
        XCTAssertFalse(app.buttons["Open in New Tab"].exists, "a javascript: link opened the link menu")
    }

    /// The link menu keeps Send to Phone and QR Code under one Share… row (owner, 2026-11-16: seven
    /// actions made the sheet too long). Share… opens the toolbar's Share menu for the link, not the
    /// page: its QR Code shows the link's address.
    @MainActor
    func testLinkMenuShareActsOnTheLink() {
        let app = launch(page: "/link-actions")
        expectRing(app, "Target one", "the ring starts on the first link")
        XCUIRemote.shared.press(.select, forDuration: 0.7)
        XCTAssertTrue(
            app.buttons["Open in New Tab"].firstMatch.waitForExistence(timeout: 5),
            "holding Select on a link opened no link menu")
        for row in ["Open in New Private Tab", "Add Bookmark", "Save for Later", "Share…", "Use Pointer", "Cancel"] {
            XCTAssertTrue(app.buttons[row].exists, "the link menu has no \(row)")
        }
        XCTAssertFalse(app.buttons["Send to Phone"].exists, "Send to Phone is still a row of the link menu")
        XCTAssertFalse(app.buttons["QR Code"].exists, "QR Code is still a row of the link menu")
        XCTAssertTrue(focus(app.buttons["Share…"].firstMatch, pressing: .down), "Down never reached Share…")
        XCUIRemote.shared.press(.select)
        let qrCode = app.buttons["share.qrCode"].firstMatch
        XCTAssertTrue(qrCode.waitForExistence(timeout: 4), "Share… did not open the Share menu")
        XCTAssertTrue(app.buttons["share.sendToPhone"].exists, "the Share menu has no Send to Phone")
        XCTAssertTrue(focus(qrCode, pressing: .down), "Down never reached QR Code")
        XCUIRemote.shared.press(.select)
        let linkAddress = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '/link-actions-target?n=one'"))
        XCTAssertTrue(
            linkAddress.firstMatch.waitForExistence(timeout: 4), "the QR code is not of the link's address")
        XCUIRemote.shared.press(.menu)
    }

    /// Presses `button` until `target` has focus, at most `presses` times.
    @MainActor
    private func focus(_ target: XCUIElement, pressing button: XCUIRemote.Button, presses: Int = 8) -> Bool {
        for _ in 0..<presses where !target.hasFocus {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.5)
        }
        return target.hasFocus
    }

    /// After the link menu closes with Back, the first Select follows the highlighted link
    /// (docs/bugs/2026-11-14-select-lost-after-held-menu.md: after a held menu the next Select was
    /// lost). It waits until the menu is gone and the page has focus, so a press lost to the menu's
    /// closing is not what it measures.
    @MainActor
    func testSelectAfterTheLinkMenuClosesFollowsTheLink() {
        let app = launch(page: "/link-actions")
        expectRing(app, "Target one", "the ring starts on the first link")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        let open = app.buttons["Open in New Tab"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5), "holding Select on a link opened no link menu")
        XCUIRemote.shared.press(.menu, forDuration: 0.15)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: open)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "Back did not close the link menu")
        expectPageFocus(app)
        expectRing(app, "Target one", "the ring is still on the link after the menu")
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            ToolbarPath.waitForTitle(app, containing: "Link target one"),
            "the first Select after the link menu closed did not follow the link")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches the app afresh on `page`, in the default, smart focus.
    @MainActor
    private func launch(page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBOpenURL", server + page,
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let surface = app.descendants(matching: .any)["browser.surface"]
        XCTAssertTrue(surface.waitForExistence(timeout: 10), "no page")
        // Let the page finish loading and lay out.
        Thread.sleep(forTimeInterval: 2)
        return app
    }

    /// Waits until the page holds focus again after `pageState`'s trip through the sidebar, so the
    /// next press reaches the page and not the closing sidebar.
    @MainActor
    private func expectPageFocus(_ app: XCUIApplication) {
        let surface = app.descendants(matching: .any)["browser.surface"]
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: surface)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the page did not get focus back")
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// From the hover-menu page's first element, Home, onto Products, the menu's trigger.
    @MainActor
    private func reachProducts(_ app: XCUIApplication) {
        expectRing(app, "Home", "the ring starts on the bar's first link")
        XCUIRemote.shared.press(.right)
        expectRing(app, "Products", "Right from Home")
    }

    @MainActor
    private func ringLabel(_ app: XCUIApplication) -> String {
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        return ring.exists ? ring.label : ""
    }

    /// Up with nothing above the highlight and the page at its top raises the toolbar (design stage
    /// 6a), and Left with nothing further left opens the sidebar beside it (6b): back to the page,
    /// the highlight where it was, so a walk of the arrows stays a walk on the page.
    @MainActor
    private func stayOnThePage(_ app: XCUIApplication) {
        if app.buttons["sidebar.newTab"].exists {
            XCUIRemote.shared.press(.menu)
            Thread.sleep(forTimeInterval: 0.5)
        }
        if ToolbarPath.focusedControl(app).exists {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// Presses `button` until the ring's label is one of `labels`, at most `presses` times.
    @MainActor
    private func press(
        _ button: XCUIRemote.Button, _ app: XCUIApplication, until labels: Set<String>, presses: Int = 12
    ) -> Bool {
        var seen: [String] = []
        // Already there: a press would go past it, or out of the page (Left at the leading edge
        // opens the sidebar since stage 6b).
        if labels.contains(ringLabel(app)) { return true }
        for _ in 0..<presses {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.5)
            stayOnThePage(app)
            let label = ringLabel(app)
            if labels.contains(label) { return true }
            seen.append(label)
        }
        print("SmartFocusTests: \(button) never reached \(labels); the ring went \(seen)")
        return false
    }

    /// The ring's label once it has stopped moving: the same for a second, read every quarter
    /// second, for at most 20 s (a held arrow's last move can still be on its way after the release).
    @MainActor
    private func settledRingLabel(_ app: XCUIApplication) -> String {
        var label = ringLabel(app)
        var since = Date()
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline && Date().timeIntervalSince(since) < 1 {
            Thread.sleep(forTimeInterval: 0.25)
            let now = ringLabel(app)
            if now != label {
                label = now
                since = Date()
            }
        }
        return label
    }

    @MainActor
    private func expectRing(
        _ app: XCUIApplication, _ label: String, _ what: String, timeout: TimeInterval = 3,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: ring)
        let result = XCTWaiter().wait(for: [match], timeout: timeout)
        XCTAssertEqual(
            result, .completed, "\(what): the ring is on '\(ringLabel(app))', not '\(label)'", file: file, line: line)
    }

    @MainActor
    private func expectRing(
        _ app: XCUIApplication, in labels: [String], _ what: String, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label IN %@", labels), object: ring)
        let result = XCTWaiter().wait(for: [match], timeout: 3)
        XCTAssertEqual(
            result, .completed, "\(what): the ring is on '\(ringLabel(app))', not one of \(labels)", file: file,
            line: line)
    }

    /// The ring sits in the screen's middle band (`LinkNavigation.safeArea`: a fifth of the height
    /// off the top and the bottom), with 20 points for the ring's own outline.
    @MainActor
    private func expectRingInMiddleBand(
        _ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let ring = app.descendants(matching: .any)["browser.linkRing"].frame
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThan(
            ring.minY, screen.height * 0.2 - 20, "\(what): the ring sits in the top band: \(ring)", file: file,
            line: line)
        XCTAssertLessThan(
            ring.maxY, screen.height * 0.8 + 20, "\(what): the ring sits in the bottom band: \(ring)", file: file,
            line: line)
    }

    private func itemNumber(_ label: String) -> Int {
        Int(label.split(separator: " ").last ?? "") ?? -1
    }

    /// The `/links` page's title, as the sidebar's tab row shows it: the last click, how many
    /// clicks, the page's scroll and its panel's. The Play/Pause cycle comes back to the page.
    @MainActor
    private func pageState(_ app: XCUIApplication) -> (clicked: String, clicks: Int, page: Int, list: Int) {
        let title = ToolbarPath.pageTitle(app)
        guard let start = title.range(of: "Links clicked=") else { return ("", -1, -1, -1) }
        var clicked = ""
        var clicks = -1
        var page = -1
        var list = -1
        for part in title[start.lowerBound...].split(separator: " ") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2 else { continue }
            switch pair[0] {
            case "clicked": clicked = pair[1]
            case "clicks": clicks = Int(pair[1]) ?? -1
            case "page": page = Int(pair[1]) ?? -1
            case "list": list = Int(pair[1]) ?? -1
            default: break
            }
        }
        return (clicked, clicks, page, list)
    }
}
