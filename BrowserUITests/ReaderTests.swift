//
//  ReaderTests.swift
//  BrowserUITests
//
//  Reader and Read Aloud (docs/engine.md, Reader). The page menu offers Show Reader where
//  Readability finds an article and dims it elsewhere; Reader draws the article over the page, and
//  Back puts the page back where it was; its look follows Dark Pages and the Theme row; Read Aloud
//  reads it, and Play/Pause pauses it as it does a video in the page; Website Settings' Use Reader
//  Automatically opens the site's articles in Reader by themselves; Settings > Reading holds Read
//  Aloud's voices, speed and sample. Theme also holds Reader's typeface (C49), and a page that
//  advertises its site's feed offers Latest from This Site, the feed's items in Reader.
//
//  The article is the test server's `/reader`, whose title says where the page is scrolled
//  ("| scrolled 2460"; nothing at its top); `/reader-attack` is the same article in a page that
//  works against Reader and reports what it got to the server; `/feed-site` is a blog's front page
//  with an RSS feed (`?kind=` for Atom, another site's feed, none). Needs the test server, as
//  FocusTransitions does (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class ReaderTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Show Reader on an article, from the page scrolled to its end: the menu's rows turn into
    /// Reader's (Read Aloud, Theme in Dark's place, the page's own dimmed), and Back takes Reader
    /// away with the page where it was, not at its top, and with no reload (the page's own script
    /// still holds the place it wrote).
    @MainActor
    func testReaderShowsTheArticleAndBackReturnsToTheSamePlace() {
        let app = launch(page: "/reader")
        openPageMenu(app)
        XCTAssertEqual(app.buttons["page.reader"].label, "Show Reader")
        XCTAssertTrue(app.buttons["page.reader"].isEnabled, "an article must offer Reader")
        choose(app, "page.scrollToBottom")
        leaveToolbar(app)
        let before = ToolbarPath.pageTitle(app)
        XCTAssertTrue(before.contains("| scrolled "), "Bottom did not scroll the article: \(before)")

        openPageMenu(app)
        choose(app, "page.reader")
        XCTAssertTrue(waitForLabel(app.buttons["page.reader"], "Hide Reader"), "Show Reader did not open Reader")
        XCTAssertTrue(app.buttons["page.readAloud"].exists, "Reader has no Read Aloud")
        XCTAssertTrue(app.buttons["page.readerTheme"].exists, "Reader has no Theme")
        XCTAssertFalse(app.buttons["page.darkPages"].exists, "Dark stays in Reader, where it does nothing")
        XCTAssertFalse(app.buttons["page.find"].isEnabled, "Find would search the page under Reader")
        XCTAssertEqual(zoomLevel(app), "100%, Reader", "Zoom does not step Reader's own text size")
        XCUIRemote.shared.press(.menu)
        leaveToolbar(app)
        // Reader starts the article at its top; the page's own title says so.
        XCTAssertFalse(ToolbarPath.pageTitle(app).contains("| scrolled"), "Reader did not start at the article's top")

        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(ToolbarPath.pageTitle(app), before, "Back did not put the page back where it was")
        // The menu reopens on Reader, the row last adjusted on this page (`MenuFocusMemory`).
        openPageMenu(app, focus: "page.reader")
        XCTAssertEqual(app.buttons["page.reader"].label, "Show Reader", "Back left Reader on")
        XCTAssertTrue(app.buttons["page.darkPages"].exists, "Dark did not come back with the page")
    }

    /// A page with no article keeps the row in its place, dimmed: rows never move.
    @MainActor
    func testShowReaderIsDimmedWithoutAnArticle() {
        let app = launch(page: "/find")
        openPageMenu(app)
        let reader = app.buttons["page.reader"]
        XCTAssertTrue(reader.exists, "the Reader row left the menu")
        XCTAssertFalse(reader.isEnabled, "Show Reader was offered on a page Readability finds no article in")
    }

    /// With Dark Pages on, Reader's Automatic is Dark even with the Apple TV in Light; Sepia, chosen
    /// in Theme, turns the page Sepia at once and is the one checked after.
    @MainActor
    func testTheThemeFollowsDarkPagesAndTheThemeRow() {
        let app = launch(page: "/reader", arguments: ["-WBAppearance", "light", "-settings.darkPages", "on"])
        showReader(app)
        let dark = backgroundColour()
        XCTAssertLessThan(dark.brightness, 0.1, "Automatic is not Dark with Dark Pages on: \(dark)")

        openPageMenu(app, focus: "page.reader")
        choose(app, "page.readerTheme")
        expectFocus(app, on: "page.readerTheme.automatic", "Theme's choices, on the one in use")
        choose(app, "page.readerTheme.sepia")
        leaveToolbar(app)
        let sepia = backgroundColour()
        XCTAssertGreaterThan(sepia.brightness, 0.85, "Sepia is not light: \(sepia)")
        XCTAssertGreaterThan(sepia.red - sepia.blue, 0.03, "Sepia is not warm: \(sepia)")
        // A choice in Theme closes the menu and is not where it reopens.
        openPageMenu(app)
        XCTAssertEqual(app.buttons["page.readerTheme"].value as? String, "Sepia")
    }

    /// Serif, chosen under Theme's looks, sets the article in a serif face: the menu checks it, and
    /// the screen changes where the text is (the column's top, the title and first lines).
    @MainActor
    func testSerifChangesTheArticlesFace() {
        let app = launch(page: "/reader")
        showReader(app)
        let system = XCUIScreen.main.screenshot().pngRepresentation
        openPageMenu(app, focus: "page.reader")
        choose(app, "page.readerTheme")
        expectFocus(app, on: "page.readerTheme.automatic", "Theme's choices, on the one in use")
        XCTAssertTrue(app.buttons["page.readerFont.system"].isSelected, "System is not the one in use")
        choose(app, "page.readerFont.serif")
        leaveToolbar(app)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertNotEqual(XCUIScreen.main.screenshot().pngRepresentation, system, "Serif did not change the article")
        // The theme stays what it was: the typeface is its own choice.
        openPageMenu(app)
        XCTAssertEqual(app.buttons["page.readerTheme"].value as? String, "Automatic")
        choose(app, "page.readerTheme")
        XCTAssertTrue(app.buttons["page.readerFont.serif"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["page.readerFont.serif"].isSelected, "Serif is not checked after")
        XCTAssertFalse(app.buttons["page.readerFont.system"].isSelected, "System stays checked beside Serif")
    }

    /// A blog's front page has too little text for Reader's article, and advertises its feed: the
    /// page menu offers Latest from This Site, which shows the feed's items in Reader. Smart focus
    /// reaches the first item's link, and Select follows it, which ends Reader. An item whose link
    /// is a script is shown as text, with no link.
    @MainActor
    func testLatestFromThisSiteShowsTheFeedInReader() {
        let app = launch(page: "/feed-site")
        openPageMenu(app, focus: nil)
        let offer = app.buttons["page.offer.showFeed"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "a page with a feed does not offer it")
        XCTAssertEqual(offer.label, "Latest from This Site")
        XCTAssertEqual(offer.value as? String, "Lighthouse Notes", "the row does not name the site's feed")
        choose(app, "page.offer.showFeed")
        openPageMenu(app, focus: nil)
        XCTAssertTrue(waitForLabel(app.buttons["page.reader"], "Hide Reader"), "the feed did not open in Reader")
        XCTAssertFalse(app.buttons["page.offer.showFeed"].exists, "the feed is offered over itself")
        XCUIRemote.shared.press(.menu)
        leaveToolbar(app)

        let ring = app.descendants(matching: .any)["browser.linkRing"]
        let first = "The oldest tower"
        var seen: [String] = []
        for _ in 0..<20 where !(ring.exists && ring.label == first) {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
            seen.append(ring.exists ? ring.label : "")
        }
        XCTAssertEqual(ring.exists ? ring.label : "", first, "Down never put the ring on the first item: \(seen)")
        XCTAssertFalse(seen.contains("A link that runs a script"), "the script's link was drawn as a link: \(seen)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "(2)"), "Select did not follow the item's link")
    }

    /// An Atom feed reads as RSS does; a feed on another site, and a page with none, offer nothing:
    /// the browser never fetches from a site the viewer did not open.
    @MainActor
    func testOnlyTheSitesOwnFeedIsOffered() {
        var app = launch(page: "/feed-site?kind=atom")
        openPageMenu(app, focus: nil)
        XCTAssertTrue(
            app.buttons["page.offer.showFeed"].waitForExistence(timeout: 5), "an Atom feed is not offered")
        choose(app, "page.offer.showFeed")
        openPageMenu(app, focus: nil)
        XCTAssertTrue(waitForLabel(app.buttons["page.reader"], "Hide Reader"), "the Atom feed did not open in Reader")
        app.terminate()

        for kind in ["other", "none"] {
            app = launch(page: "/feed-site?kind=\(kind)")
            openPageMenu(app, focus: nil)
            Thread.sleep(forTimeInterval: 2)
            XCTAssertFalse(app.buttons["page.offer.showFeed"].exists, "?kind=\(kind) offered a feed")
            app.terminate()
        }
    }

    /// Read Aloud starts from the menu; Play/Pause pauses it, as it does a video in the page, and two
    /// quick presses raise the toolbar with the reading as it was.
    @MainActor
    func testReadAloudStartsAndPlayPausePausesIt() {
        let app = launch(page: "/reader")
        showReader(app)
        openPageMenu(app, focus: "page.reader")
        choose(app, "page.readAloud")
        expectFocus(app, on: "toolbar.pageMenu", "the toolbar after Read Aloud")
        choose(app, "toolbar.pageMenu")
        XCTAssertTrue(
            waitForLabel(app.buttons["page.readAloud"], "Pause Reading"), "Read Aloud did not start reading")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "toolbar.pageMenu", "the toolbar after the page menu")
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "browser.surface", "the page after the toolbar")

        // One press pauses; the toolbar stays away.
        XCUIRemote.shared.press(.playPause)
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertFalse(ToolbarPath.focusedControl(app).exists, "Play/Pause raised the toolbar instead of pausing")
        // Two quick presses: the toolbar, the reading still paused.
        XCUIRemote.shared.press(.playPause)
        XCUIRemote.shared.press(.playPause)
        let address = app.descendants(matching: .any)["toolbar.address"].firstMatch
        XCTAssertTrue(ToolbarPath.waitForFocus(on: address, timeout: 5), "two presses did not raise the toolbar")
        choose(app, "toolbar.pageMenu")
        XCTAssertTrue(
            waitForLabel(app.buttons["page.readAloud"], "Resume Reading"), "Play/Pause did not pause the reading")
        choose(app, "page.readAloud")
        choose(app, "toolbar.pageMenu")
        XCTAssertTrue(waitForLabel(app.buttons["page.readAloud"], "Pause Reading"), "Resume Reading did not resume")
        // Hide Reader ends the reading.
        choose(app, "page.reader")
        XCTAssertTrue(waitForLabel(app.buttons["page.reader"], "Show Reader"), "Hide Reader did not close Reader")
        XCTAssertFalse(app.buttons["page.readAloud"].exists, "Read Aloud outlived Reader")
    }

    /// Website Settings' Use Reader Automatically (Default Off): turned on, the article on screen
    /// opens in Reader, and so does the site's article after a reload.
    @MainActor
    func testUseReaderAutomatically() {
        let app = launch(page: "/reader")
        openPageMenu(app)
        choose(app, "page.siteSettings")
        let row = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Use Reader Automatically'")
        XCTAssertTrue(pressDown(app, until: row), "Use Reader Automatically is not in Website Settings")
        let off = NSPredicate(format: "hasFocus == true AND label == 'Use Reader Automatically, Default (Off)'")
        XCTAssertTrue(app.descendants(matching: .any).matching(off).firstMatch.exists, "it is not off by default")
        XCUIRemote.shared.press(.right)
        let on = NSPredicate(format: "hasFocus == true AND label == 'Use Reader Automatically, On'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(on).firstMatch.waitForExistence(timeout: 3),
            "Right did not turn it on")
        XCUIRemote.shared.press(.menu)
        openPageMenu(app, focus: nil)
        XCTAssertTrue(waitForLabel(app.buttons["page.reader"], "Hide Reader"), "the article did not open in Reader")
        XCUIRemote.shared.press(.menu)
        choose(app, "toolbar.reload")
        Thread.sleep(forTimeInterval: 4)
        openPageMenu(app, focus: nil)
        XCTAssertTrue(waitForLabel(app.buttons["page.reader"], "Hide Reader"), "the reloaded article is not in Reader")
    }

    /// Settings > Reading > Read Aloud: Speed steps from Normal, Play Sample is offered where the
    /// Apple TV has a voice for its language, and Voices lists a row per language, the Apple TV's
    /// own first, each at Best Available until a voice is chosen; the choice shows on the Voices row.
    @MainActor
    func testReadAloudSettings() {
        let app = launch(page: "/reader")
        ToolbarPath.openSettings(app)
        // Settings' rows sit in a list panel, where focus is moved by pressing, not by frames.
        XCTAssertTrue(pressDown(app, until: focusedRow("Reading")), "Settings has no Reading page")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(pressDown(app, until: focusedRow("Voices")), "Reading has no Read Aloud Voices")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(focused(app, label: "Speed, Normal"), "Speed does not follow Voices at Normal")
        XCUIRemote.shared.press(.right)
        // The factor is written in the region's decimals: "1.1×", or "1,1×" in a Turkish region.
        let faster = NSPredicate(format: "hasFocus == true AND label MATCHES %@", "Speed, 1[.,]1×")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(faster).firstMatch.waitForExistence(timeout: 5),
            "Right did not step Speed up to 1.1×")
        XCUIRemote.shared.press(.left)
        XCTAssertTrue(focused(app, label: "Speed, Normal"), "Left did not step Speed back")
        // The simulator has English voices (Samantha first), so the sample is offered.
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(focused(app, label: "Play Sample"), "Play Sample does not follow Speed")
        XCTAssertTrue(app.buttons["settings.readAloudSample"].isEnabled, "Play Sample is dimmed with a voice")

        XCUIRemote.shared.press(.up)
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(focusedRow("Voices")).firstMatch.waitForExistence(timeout: 3),
            "Up twice from Play Sample is not Voices")
        XCUIRemote.shared.press(.select)
        let english = NSPredicate(format: "hasFocus == true AND label == 'English, Best Available'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(english).firstMatch.waitForExistence(timeout: 5),
            "Voices does not open on English at Best Available")
        XCTAssertTrue(
            app.descendants(matching: .any)["readAloudVoice.tr"].firstMatch.exists, "Voices has no Turkish row")
        // English's voices are of several regions, so each names its region; Daniel is first by name.
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(focused(app, label: "English, Daniel, United Kingdom"), "Right did not choose a voice")
        XCUIRemote.shared.press(.menu)
        let voices = NSPredicate(format: "hasFocus == true AND label == 'Voices, Daniel'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(voices).firstMatch.waitForExistence(timeout: 5),
            "the Voices row does not name the chosen voice")
    }

    /// The article's link stays in reach in Reader's closed shadow root: Down puts smart focus's
    /// ring on it (the pointer world reaches closed roots on tvOS 27; the client world, through
    /// `__wbReader`, on a WebKit without it), and Select follows it, which ends Reader.
    @MainActor
    func testSmartFocusReachesTheArticlesLink() {
        let app = launch(page: "/reader")
        showReader(app)
        let ring = app.descendants(matching: .any)["browser.linkRing"]
        let link = "the second part of this article"
        var seen: [String] = []
        for _ in 0..<30 where !(ring.exists && ring.label == link) {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
            seen.append(ring.exists ? ring.label : "")
        }
        XCTAssertEqual(ring.exists ? ring.label : "", link, "Down never put the ring on the article's link: \(seen)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "(2)"), "Select did not follow the article's link")
    }

    /// The page shares the DOM with Reader's view, and must still not reach it
    /// (docs/bugs/2026-11-16-reader-open-shadow-root.md). `/reader-attack` defines a custom element
    /// named after Reader's and wraps `attachShadow` before Reader opens, then tries every way it
    /// has to the view's shadow root, reads its style sheet (the accent, the text size, Larger
    /// Text), puts a paragraph and a password field at the article's top, restyles the view and
    /// moves it into its hidden body. Read Aloud then reads: the page's paragraph would be its
    /// first block, and the page sees the mark land on it. None of it may work. The page can still
    /// draw its own element over the view (it reports `cover`), which only a surface of Reader's
    /// own would stop: the bug file says why that is not done.
    @MainActor
    func testThePageCannotReadOrRewriteReader() throws {
        XCTAssertNotNil(reports("reader-attack", reset: true), "No test server answers at \(server)")
        let app = launch(page: "/reader-attack")
        showReader(app)
        let attack = try XCTUnwrap(
            waitForReport("reader-attack") { $0["phase"] == "attack" },
            "the page never saw Reader's view: \(reports("reader-attack") ?? [])")
        // Read Aloud reads what the view holds; it starts at the article's first block.
        openPageMenu(app, focus: "page.reader")
        choose(app, "page.readAloud")
        expectFocus(app, on: "toolbar.pageMenu", "the toolbar after Read Aloud")
        choose(app, "toolbar.pageMenu")
        XCTAssertTrue(
            waitForLabel(app.buttons["page.readAloud"], "Pause Reading"), "Read Aloud did not start reading")
        Thread.sleep(forTimeInterval: 2)
        let all = reports("reader-attack") ?? []
        print("reader-attack reports: \(all)")

        XCTAssertEqual(attack["open"], "0", "the page has Reader's shadow root as host.shadowRoot: \(attack)")
        XCTAssertEqual(attack["internals"], "0", "the page has the root through its custom element: \(attack)")
        XCTAssertEqual(attack["captured"], "0", "the page's attachShadow saw Reader's root: \(attack)")
        XCTAssertEqual(attack["css"], "0", "the page read Reader's style sheet: \(attack)")
        XCTAssertEqual(attack["injected"], "0", "the page wrote into the article: \(attack)")
        XCTAssertEqual(attack["restyled"], "0", "the page hid or shrank the article: \(attack)")
        XCTAssertFalse(all.contains { $0["phase"] == "spoken" }, "Read Aloud read the page's paragraph: \(all)")
        let moved = waitForReport("reader-attack") { $0["phase"] == "moved" }
        XCTAssertEqual(moved?["moved"], "0", "the view stayed where the page moved it, out of sight: \(all)")
    }

    // MARK: Helpers

    /// Waits up to 30 s for a report of `name` `matching`.
    private func waitForReport(_ name: String, _ matching: ([String: String]) -> Bool) -> [String: String]? {
        let deadline = Date().addingTimeInterval(30)
        repeat {
            if let report = reports(name)?.first(where: matching) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    /// `/<name>/state`: what the page reported, oldest first.
    private func reports(_ name: String, reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/\(name)/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "\(name) state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: String]] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    /// The answer, written on URLSession's queue and read after the wait.
    nonisolated private final class Box: @unchecked Sendable {
        var value: [[String: String]]?
    }

    /// A focused row whose label is `title` or starts with it (the label carries the value after a comma).
    private func focusedRow(_ title: String) -> NSPredicate {
        NSPredicate(format: "hasFocus == true AND (label == %@ OR label BEGINSWITH %@)", title, title + ",")
    }

    /// Up to five seconds for the element with focus to be labelled `label`.
    @MainActor
    private func focused(_ app: XCUIApplication, label: String) -> Bool {
        let match = NSPredicate(format: "hasFocus == true AND label == %@", label)
        if app.descendants(matching: .any).matching(match).firstMatch.waitForExistence(timeout: 5) { return true }
        let now = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        print("focus is on \"\(now.exists ? now.label : "nothing")\", not \"\(label)\"")
        return false
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(page: String, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"]
            + PhoneClient.portArguments + arguments
            + ["-WBOpenURL", server + page]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        expectFocus(app, on: "browser.surface", "the page after launch", timeout: 10)
        // Readability looks once the page has loaded.
        Thread.sleep(forTimeInterval: 2.5)
        return app
    }

    /// Show Reader from the page menu, then back to the page.
    @MainActor
    private func showReader(_ app: XCUIApplication) {
        openPageMenu(app)
        choose(app, "page.reader")
        XCTAssertTrue(waitForLabel(app.buttons["page.reader"], "Hide Reader"), "Show Reader did not open Reader")
        XCUIRemote.shared.press(.menu)
        leaveToolbar(app)
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// The page menu, with focus on `focus` (nil: anywhere in it).
    @MainActor
    private func openPageMenu(_ app: XCUIApplication, focus: String? = "page.zoomIn") {
        ToolbarPath.raise(app)
        choose(app, "toolbar.pageMenu")
        if let focus {
            expectFocus(app, on: focus, "the page menu")
        } else {
            XCTAssertTrue(app.buttons["page.reader"].waitForExistence(timeout: 5), "the page menu did not open")
        }
    }

    @MainActor
    private func zoomLevel(_ app: XCUIApplication) -> String {
        let level = app.descendants(matching: .any)["page.zoomReset"].firstMatch
        guard level.waitForExistence(timeout: 3) else { return "" }
        return level.value as? String ?? ""
    }

    /// Back to the page when a screen closed onto the toolbar.
    @MainActor
    private func leaveToolbar(_ app: XCUIApplication) {
        if ToolbarPath.focusedControl(app).waitForExistence(timeout: 1) {
            XCUIRemote.shared.press(.menu)
            expectFocus(app, on: "browser.surface", "the page after Back in the toolbar")
        }
    }

    /// The colour of the page beside the article's column (the left gutter, mid-height), from 0 to 1.
    @MainActor
    private func backgroundColour() -> (red: Double, green: Double, blue: Double, brightness: Double) {
        let image = XCUIScreen.main.screenshot().image
        guard let cg = image.cgImage else { return (0, 0, 0, 0) }
        let scale = Double(cg.width) / 1920
        var pixel = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        pixel.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            context.draw(
                cg,
                in: CGRect(
                    x: -120 * scale, y: -(Double(cg.height) - 700 * scale - 1), width: Double(cg.width),
                    height: Double(cg.height)))
        }
        let (r, g, b) = (Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
        return (r, g, b, 0.2126 * r + 0.7152 * g + 0.0722 * b)
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, _ label: String) -> Bool {
        let match = NSPredicate(format: "label == %@", label)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: match, object: element)], timeout: 6)
            == .completed
    }

    /// Presses Down, at most 24 times, until an element matching `predicate` has focus.
    @MainActor
    private func pressDown(_ app: XCUIApplication, until predicate: NSPredicate) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<24 {
            if match.exists { return true }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return match.exists
    }

    /// Moves focus to the element with `identifier` and selects it.
    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 3), "\(identifier) is not on screen")
        for _ in 0..<24 {
            if target.hasFocus { break }
            let from = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
            guard from.exists else { break }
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

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: target)
        if XCTWaiter().wait(for: [focused], timeout: timeout) != .completed {
            print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
            XCTFail("focus is not on \(identifier): \(what)", file: file, line: line)
        }
    }
}
