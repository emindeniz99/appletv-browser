//
//  ReadmeScreenshots.swift
//  BrowserUITests
//
//  Not a check: drives the app to each screen the README shows and saves a screenshot of it in
//  Dark and Light (`mise run screenshots`, scripts/screenshots/run.mts, docs/testing.md). The script
//  passes the folder (`TEST_RUNNER_WB_SHOTS`) and the demo sites' addresses, one origin each, so
//  each favourite gets its own icon (`TEST_RUNNER_WB_DEMO`, in the order of `sites`); the pages are
//  the test server's `/demo/` pages (docs/test-pages.md). The tests run in name order on one
//  install: the first fills the library (favourites, history, Save for Later, Continue Watching)
//  that the later screens show. Each screenshot is `<name>-<dark|light>.png`.
//

import XCTest

nonisolated final class ReadmeScreenshots: XCTestCase {
    /// The demo sites, in the order of the origins in `WB_DEMO`.
    static let sites = ["sky", "garden", "kitchen", "trails", "film", "weather"]
    static let appearances = ["dark", "light"]

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: The library the screens show

    /// The six demo sites as favourites (their manifest icons come with the add), three articles
    /// read and three saved for later. No film is watched: a Continue Watching shelf would come
    /// first and push the favourites down.
    @MainActor
    func test01Library() {
        // A fresh install converts its block lists in its first minute, and four of six favourites
        // added then were lost to the next launch's kill (2026-11-16). So each page's Share menu is
        // read again on a later pass, and the add repeated where it did not stay.
        var pending = Self.sites.reversed().map { home($0) }
        for _ in 0..<3 where !pending.isEmpty {
            pending = pending.filter { share($0, "share.addToFavorites", done: "share.removeFromFavorites") }
        }
        XCTAssertTrue(pending.isEmpty, "not favourites after three tries: \(pending)")
        for (site, n) in [("garden", 1), ("kitchen", 0), ("trails", 2), ("garden", 1)] {
            launch(page: article(site, n))
            Thread.sleep(forTimeInterval: 2)
        }
        var saved = [article("kitchen", 1), article("trails", 0), article("weather", 3)]
        for _ in 0..<3 where !saved.isEmpty {
            saved = saved.filter { share($0, "share.saveForLater", done: "share.removeFromSaveForLater") }
        }
        XCTAssertTrue(saved.isEmpty, "not saved for later after three tries: \(saved)")
    }

    // MARK: Screens

    /// The start page: favourites, then the shelves.
    @MainActor
    func test02StartPage() {
        for appearance in Self.appearances {
            let app = launch(page: nil, appearance: appearance)
            XCTAssertTrue(app.descendants(matching: .any)["start.first"].waitForExistence(timeout: 10), "no start page")
            settle()
            shoot("start-page", appearance)
        }
    }

    /// A page with the toolbar raised and the sidebar beside it.
    @MainActor
    func test03ToolbarAndSidebar() {
        for appearance in Self.appearances {
            let app = launch(page: home("sky"), appearance: appearance)
            ToolbarPath.openSidebar(app)
            // The sidebar's first opening shows a hint ("Hold Select to close a tab") for a few
            // seconds.
            Thread.sleep(forTimeInterval: 6)
            shoot("toolbar-sidebar", appearance)
        }
    }

    /// Smart focus: the highlight on a card's link.
    @MainActor
    func test04SmartFocus() {
        for appearance in Self.appearances {
            let app = launch(page: home("garden"), appearance: appearance)
            let ring = app.descendants(matching: .any)["browser.linkRing"]
            XCTAssertTrue(ring.waitForExistence(timeout: 5), "no highlight on the page")
            XCUIRemote.shared.press(.right)
            settle()
            shoot("smart-focus", appearance)
        }
    }

    /// The pointer over a page (Pointer Mode > Pointer).
    @MainActor
    func test05Pointer() {
        for appearance in Self.appearances {
            launch(page: home("trails"), appearance: appearance, arguments: ["-settings.touchSurface", "movePointer"])
            settle()
            shoot("pointer", appearance)
        }
    }

    /// Reader, reading aloud.
    @MainActor
    func test06ReaderReadAloud() {
        for appearance in Self.appearances {
            let app = launch(page: article("sky", 0), appearance: appearance)
            ToolbarPath.raise(app)
            choose(app, "toolbar.pageMenu")
            choose(app, "page.reader")
            XCTAssertTrue(waitForLabel(app.buttons["page.reader"], "Hide Reader"), "Show Reader did not open Reader")
            choose(app, "page.readAloud")
            // Read Aloud closes the menu onto the toolbar; Back returns to Reader.
            Thread.sleep(forTimeInterval: 1)
            if ToolbarPath.focusedControl(app).exists { XCUIRemote.shared.press(.menu) }
            Thread.sleep(forTimeInterval: 3)
            shoot("reader", appearance)
            app.terminate()
        }
    }

    /// The native player with subtitles.
    @MainActor
    func test07NativePlayer() {
        for appearance in Self.appearances {
            let app = launch(page: origin("film") + "/demo/video", appearance: appearance)
            XCUIRemote.shared.press(.playPause, forDuration: 1.2)
            // The second cue runs from 5.5 s to 10 s; Select pauses there and shows the transport bar.
            Thread.sleep(forTimeInterval: 7)
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 2)
            shoot("player", appearance)
            app.terminate()
        }
    }

    /// All Tabs, with the demo sites open in tabs, each shown once so its card has a picture.
    @MainActor
    func test08AllTabs() {
        for appearance in Self.appearances {
            let app = launch(page: home("sky"), appearance: appearance)
            for index in 1..<5 {
                ToolbarPath.raise(app)
                choose(app, "toolbar.newTab")
                XCTAssertTrue(
                    app.descendants(matching: .any)["start.first"].waitForExistence(timeout: 5), "no start page")
                // The start page opens on its first favourite; Right walks the row.
                for _ in 0..<index {
                    XCUIRemote.shared.press(.right)
                    Thread.sleep(forTimeInterval: 0.3)
                }
                XCUIRemote.shared.press(.select)
                Thread.sleep(forTimeInterval: 3)
            }
            ToolbarPath.raise(app)
            choose(app, "toolbar.allTabs")
            settle()
            shoot("all-tabs", appearance)
            app.terminate()
        }
    }

    /// Settings > General > Ad Blocking.
    @MainActor
    func test09AdBlocking() {
        for appearance in Self.appearances {
            let app = launch(page: home("weather"), appearance: appearance)
            ToolbarPath.openSettings(app)
            XCUIRemote.shared.press(.select)
            let row = NSPredicate(format: "hasFocus == true AND label BEGINSWITH 'Ad Blocking'")
            XCTAssertTrue(pressDown(app, until: row, presses: 40), "Settings > General has no Ad Blocking")
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 1.5)
            shoot("ad-blocking", appearance)
            app.terminate()
        }
    }

    /// The Save for Later list, from the sidebar.
    @MainActor
    func test10SaveForLater() {
        for appearance in Self.appearances {
            // Not the start page's shelf: Down from a one-tile Frequently Visited shelf does not
            // reach the Save for Later shelf under it, whose cells are not made until it scrolls
            // into view (tvOS 27.2 simulator, 2026-11-16).
            let app = launch(page: home("sky"), appearance: appearance)
            ToolbarPath.openSidebar(app)
            ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.savedForLater"])
            let row = app.descendants(matching: .any).matching(identifier: "saved.row").firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "no Save for Later list")
            settle()
            shoot("save-for-later", appearance)
            app.terminate()
        }
    }

    /// The link menu: Select held on a highlighted link.
    @MainActor
    func test11LinkMenu() {
        for appearance in Self.appearances {
            let app = launch(page: home("kitchen"), appearance: appearance)
            let ring = app.descendants(matching: .any)["browser.linkRing"]
            XCTAssertTrue(ring.waitForExistence(timeout: 5), "no highlight on the page")
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 1)
            XCUIRemote.shared.press(.select, forDuration: 0.7)
            XCTAssertTrue(app.buttons["Open in New Tab"].waitForExistence(timeout: 5), "no link menu")
            settle()
            shoot("link-menu", appearance)
            app.terminate()
        }
    }

    /// The profile picker, and the PIN pad of a profile with a PIN. Two sample profiles are added
    /// in Settings the first time; the second gets a PIN through `-WBProfilePIN`.
    @MainActor
    func test12Profiles() {
        let kids = addProfile("Kids")
        addProfile("Family")
        launch(page: nil, arguments: ["-WBProfile", kids, "-WBProfilePIN", "1234"]).terminate()
        for appearance in Self.appearances {
            let app = launch(page: home("sky"), appearance: appearance, arguments: ["-WBProfile", "default"])
            ToolbarPath.openSidebar(app)
            ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.profile"])
            let card = app.descendants(matching: .any)["profiles.card.default"]
            XCTAssertTrue(card.waitForExistence(timeout: 5), "no profile picker")
            settle()
            shoot("profiles", appearance)

            choose(app, "profiles.card.\(kids)")
            XCTAssertTrue(app.descendants(matching: .any)["pin.pad"].waitForExistence(timeout: 5), "no PIN pad")
            for digit in "12" {
                choose(app, "pin.key.\(digit)")
                Thread.sleep(forTimeInterval: 0.3)
            }
            settle()
            shoot("pin", appearance)
            app.terminate()
        }
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// The demo site's own origin (`WB_DEMO`), or the server's when none was given.
    private func origin(_ site: String) -> String {
        let origins = (ProcessInfo.processInfo.environment["WB_DEMO"] ?? "").split(separator: " ").map(String.init)
        guard let index = Self.sites.firstIndex(of: site), index < origins.count else { return server }
        return origins[index]
    }

    private func home(_ site: String) -> String { origin(site) + "/demo/home?site=\(site)" }

    /// Opens `page` and its Share menu. When the menu offers `done`, the page already has it, and
    /// nothing is pressed; otherwise presses `action` and returns true, so a later pass checks it
    /// stayed. Home then sends the app to the background, after the second the library waits
    /// before it writes a change (and the favourite's icon is fetched).
    @MainActor
    private func share(_ page: String, _ action: String, done: String) -> Bool {
        let app = launch(page: page)
        ToolbarPath.raise(app)
        choose(app, "toolbar.share")
        let has = app.descendants(matching: .any)[done].firstMatch
        if has.waitForExistence(timeout: 2) {
            XCUIRemote.shared.press(.menu)
            return false
        }
        choose(app, action)
        Thread.sleep(forTimeInterval: 4)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        return true
    }

    private func article(_ site: String, _ n: Int) -> String { origin(site) + "/demo/article?site=\(site)&n=\(n)" }

    /// Launches the app afresh, on `page` (nil: the start page), in `appearance`, in English with
    /// US number and date formats whatever the Mac's region (a Turkish region wrote "10.763 rules").
    /// A new profile's starter favourites stay out (`-library.seeded`), so the start page shows the
    /// demo sites.
    @MainActor
    @discardableResult
    private func launch(page: String?, appearance: String = "dark", arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-library.seeded", "YES",
                "-WBAppearance", appearance, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            ] + arguments
        if let page { app.launchArguments += ["-WBOpenURL", page] }
        app.launch()
        if page != nil {
            XCTAssertTrue(
                app.descendants(matching: .any)["browser.surface"].waitForExistence(timeout: 15), "no page: \(page!)")
            // Let the page load and lay out.
            Thread.sleep(forTimeInterval: 3)
        }
        return app
    }

    /// Lets focus animations and the page settle before a screenshot.
    private func settle() {
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Saves the screen as `<name>-<appearance>.png` in `WB_SHOTS`, and attaches it to the result.
    @MainActor
    private func shoot(_ name: String, _ appearance: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(name)-\(appearance)"
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["WB_SHOTS"] else { return }
        let url = URL(fileURLWithPath: folder).appending(path: "\(name)-\(appearance).png")
        XCTAssertNoThrow(try screenshot.pngRepresentation.write(to: url), "could not write \(url.path)")
    }

    /// Adds a profile named `name` in Settings > Profiles unless it is there, and returns its id.
    @MainActor
    @discardableResult
    private func addProfile(_ name: String) -> String {
        let app = launch(page: home("sky"), arguments: ["-WBProfile", "default"])
        ToolbarPath.openSettings(app)
        let profiles = NSPredicate(format: "hasFocus == true AND (label == 'Profiles' OR label BEGINSWITH 'Profiles,')")
        XCTAssertTrue(pressDown(app, until: profiles, presses: 14), "Settings has no Profiles page")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        let rows = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'settings.profile.' AND label CONTAINS %@", name))
        if !rows.firstMatch.waitForExistence(timeout: 2) {
            let add = NSPredicate(format: "hasFocus == true AND label == 'Add Profile'")
            XCTAssertTrue(pressDown(app, until: add, presses: 60), "Add Profile is not in Settings")
            XCUIRemote.shared.press(.select)
            let field = app.textFields["profiles.edit.name"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5), "Add Profile has no name field")
            XCUIRemote.shared.press(.select)
            app.typeText(name)
            XCUIRemote.shared.press(.menu)
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(pressDown(app, until: add, presses: 20), "Add Profile's button is not reachable")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "the new profile is not listed")
        }
        let id = rows.firstMatch.identifier.replacingOccurrences(of: "settings.profile.", with: "")
        app.terminate()
        return id
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, _ label: String) -> Bool {
        let match = NSPredicate(format: "label == %@", label)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: match, object: element)], timeout: 6)
            == .completed
    }

    @MainActor
    private func pressDown(_ app: XCUIApplication, until predicate: NSPredicate, presses: Int) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<presses {
            if match.exists { return true }
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.3)
        }
        return match.exists
    }

    /// Moves focus to the element with `identifier` and selects it.
    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen")
        for _ in 0..<24 {
            if target.hasFocus { break }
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
}
