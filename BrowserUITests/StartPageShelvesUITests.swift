//
//  StartPageShelvesUITests.swift
//  BrowserUITests
//
//  The start page's shelves with the remote alone (DESIGN.md, The start page): Move in a shelf's held
//  menu in Settings > Search changes the order the start page draws, and From Your Phone lists what a
//  phone sent, newest first, until it is removed. Focus must be somewhere after every step: a row that
//  moves, a cell that goes and a shelf that goes each took the focused view away.
//
//  A profile of its own for each test, so neither the order nor the sent pages reach another test.
//

import BrowserRemote
import XCTest

nonisolated final class StartPageShelvesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIApplication().terminate()
    }

    /// Favorites is carried under Suggested Sites and dropped with Select, which leaves its switch on;
    /// then up again and dropped with Back, which stays on the page. The start page draws the order,
    /// with focus on the first shelf's first item, after a relaunch.
    @MainActor
    func testMoveAShelfAndTheStartPageFollows() {
        let arguments = ["-WBProfile", "5a5a0f01"]
        var app = launch(arguments)
        XCTAssertLessThan(top(app, "Favorites"), top(app, "Suggested Sites"), "the order a profile starts with")
        openSearchSettings(app)
        let favorites = app.descendants(matching: .any)["settings.showFavorites"].firstMatch
        let suggested = app.descendants(matching: .any)["settings.showSuggestedSites"].firstMatch
        focus(app, "settings.showFavorites")

        chooseHeld(app, "Move")
        for _ in 0..<2 { press(.down) }
        XCTAssertGreaterThan(favorites.frame.minY, suggested.frame.minY, "Down did not carry the row")
        expectFocus(app, "settings.showFavorites")
        press(.select)
        XCTAssertEqual(favorites.value as? String, "1", "Select turned the shelf off instead of dropping it")
        press(.up)
        XCTAssertGreaterThan(favorites.frame.minY, suggested.frame.minY, "after Select, Up still carried the row")
        expectFocus(app, "settings.showSuggestedSites")

        press(.down)
        expectFocus(app, "settings.showFavorites")
        chooseHeld(app, "Move")
        press(.down)
        press(.menu)
        expectFocus(app, "settings.showFavorites")
        press(.menu)
        XCTAssertTrue(
            app.buttons["settings.page.search"].waitForExistence(timeout: 5), "Back no longer leaves the Search page")

        app.terminate()
        app = launch(arguments)
        XCTAssertLessThan(top(app, "Suggested Sites"), top(app, "Favorites"), "the start page's order is the old one")
        let first = app.descendants(matching: .any)["start.first"].firstMatch
        XCTAssertTrue(ToolbarPath.waitForFocus(on: first, timeout: 5), "focus is not on the first item")
        XCTAssertLessThan(first.frame.minY, top(app, "Favorites"), "focus did not start on the first shelf")
    }

    /// Two pages shared by a phone are on the shelf, the newest first; a search and a page opened from
    /// the phone's Library are not, and neither is one sent into a private tab. Select opens a page.
    /// Remove takes one and Remove All the rest, and the shelf with it.
    @MainActor
    func testPagesSentFromAPhoneShowAndCanBeRemoved() async throws {
        let pairing = RemotePairing.generate()
        // No other shelf, so the last page takes the start page's only focusable items with it.
        let app = launch(
            [
                "-WBProfile", "5a5a0f02", "-settings.showFavorites", "NO", "-settings.showSuggestedSites", "NO",
                "-settings.showFrequentlyVisited", "NO", "-settings.showRecentlyClosed", "NO",
                "-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret),
            ] + PhoneClient.portArguments, expectsShelf: false)
        XCTAssertFalse(app.staticTexts["From Your Phone"].exists, "the shelf shows with nothing sent")
        let phone = try await connect(pairing)
        defer { phone.close() }
        await phone.send(["t": "open", "share": true, "text": server + "/hop?p=one", "newTab": false])
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop one", timeout: 20), "the shared link")
        await phone.send(["t": "open", "text": server + "/hop?p=library", "newTab": false, "library": true])
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop library", timeout: 20), "the Library's page")
        await phone.send(["t": "open", "text": server + "/hop?p=two", "newTab": true])
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop two", timeout: 20), "the typed address")

        // Into a private tab: it opens private and is not kept.
        ToolbarPath.raise(app)
        focus(app, "toolbar.newTab")
        chooseHeld(app, "New Private Tab")
        let notice = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Private Browsing'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "no private start page")
        XCTAssertFalse(app.staticTexts["From Your Phone"].exists, "a private tab's start page lists sent pages")
        await phone.send(["t": "open", "share": true, "text": server + "/hop?p=secret"])
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop secret", timeout: 20), "the private tab's page")
        app.terminate()

        let shelf = launch([
            "-WBProfile", "5a5a0f02", "-settings.showFavorites", "NO", "-settings.showSuggestedSites", "NO",
            "-settings.showFrequentlyVisited", "NO", "-settings.showRecentlyClosed", "NO",
        ])
        XCTAssertTrue(shelf.staticTexts["From Your Phone"].waitForExistence(timeout: 5), "no From Your Phone shelf")
        XCTAssertEqual(sent(shelf), ["Hop two", "Hop one"])
        expectFocus(shelf, "start.first")

        press(.right)
        expectFocus(shelf, "start.sent")
        press(.select)
        XCTAssertTrue(ToolbarPath.waitForTitle(shelf, containing: "Hop one", timeout: 20), "Select did not open it")
        ToolbarPath.raise(shelf)
        focus(shelf, "toolbar.newTab")
        press(.select)
        XCTAssertTrue(
            shelf.staticTexts["From Your Phone"].waitForExistence(timeout: 5), "the shelf went on opening one")
        XCTAssertEqual(sent(shelf), ["Hop two", "Hop one"], "opening a page moved or removed it")

        press(.right)
        expectFocus(shelf, "start.sent")
        chooseHeld(shelf, "Remove from Start Page")
        XCTAssertEqual(sent(shelf), ["Hop two"])
        expectFocus(shelf, "start.first")
        chooseHeld(shelf, "Remove All")
        XCTAssertFalse(shelf.staticTexts["From Your Phone"].exists, "the shelf stays with nothing in it")
        // Nothing left on the page to focus: the toolbar has it, as on any start page with no shelf.
        XCTAssertTrue(
            ToolbarPath.focusedControl(shelf).waitForExistence(timeout: 5), "focus was lost with the last shelf")
    }

    /// Up from the shelves reaches the address, also pressed while the page still scrolls back to its top.
    /// With a shelf of wide tiles first, the first tile was then beside the strip that leads to the address
    /// (`BrowserViewController.shelvesToAddress`), and Up took the button straight above: Sidebar.
    @MainActor
    func testQuickUpsFromTheLastShelfReachTheAddress() {
        let profile = ["-WBProfile", "5a5a0f03"]
        // A video left after more than 5 s makes the Continue Watching shelf.
        let video = XCUIApplication()
        video.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-WBOpenURL", server + "/video"] + profile
        video.launchEnvironment = Monkey.appEnvironment()
        video.launch()
        XCTAssertTrue(video.webViews.firstMatch.waitForExistence(timeout: 15), "the video's page did not open")
        Thread.sleep(forTimeInterval: 3)
        XCUIRemote.shared.press(.playPause, forDuration: 1.2)
        Thread.sleep(forTimeInterval: 9)
        for _ in 0..<4 where FocusLook.focused(video)?.identifier != "browser.surface" {
            press(.menu)
            Thread.sleep(forTimeInterval: 2)
        }
        video.terminate()

        let app = launch(profile)
        XCTAssertTrue(app.staticTexts["Continue Watching"].exists, "no Continue Watching shelf")
        var found: [String] = []
        for round in 0..<12 {
            for _ in 0..<4 {
                XCUIRemote.shared.press(.down)
                Thread.sleep(forTimeInterval: 0.3)
            }
            for _ in 0..<5 {
                XCUIRemote.shared.press(.up)
                Thread.sleep(forTimeInterval: Double(round % 6) * 0.06)
            }
            // tvOS drops some presses that come this quickly.
            Thread.sleep(forTimeInterval: 0.8)
            if FocusLook.focused(app)?.identifier.hasPrefix("start.") == true { press(.up) }
            found.append(FocusLook.focused(app)?.identifier ?? "nothing")
        }
        XCTAssertEqual(Set(found), ["toolbar.address"], "\(found)")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(_ arguments: [String], expectsShelf: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"] + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        if expectsShelf {
            let first = app.descendants(matching: .any)["start.first"]
            XCTAssertTrue(first.waitForExistence(timeout: 10), "the start page did not show")
        } else {
            XCTAssertTrue(app.descendants(matching: .any)["toolbar.newTab"].waitForExistence(timeout: 10), "no toolbar")
        }
        Thread.sleep(forTimeInterval: 1)
        return app
    }

    @MainActor
    private func connect(_ pairing: RemotePairing) async throws -> PhoneClient {
        for _ in 0..<20 {
            if let phone = await PhoneClient.connect(pairing) { return phone }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw NoPhone()
    }

    private struct NoPhone: Error {}

    @MainActor
    private func press(_ button: XCUIRemote.Button) {
        XCUIRemote.shared.press(button, forDuration: button == .menu ? 0.15 : 0)
        Thread.sleep(forTimeInterval: 0.8)
    }

    /// Where the shelf with this title starts.
    @MainActor
    private func top(_ app: XCUIApplication, _ title: String) -> CGFloat {
        let header = app.staticTexts[title].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 5), "no \(title) shelf")
        return header.frame.minY
    }

    /// The pages on From Your Phone, by title, in reading order.
    @MainActor
    private func sent(_ app: XCUIApplication) -> [String] {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hop '")).allElementsBoundByIndex
            .filter { ["start.first", "start.sent"].contains($0.identifier) }
            .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            .map { String($0.label.prefix { $0 != "," }) }
    }

    @MainActor
    private func label(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    @MainActor
    private func openSearchSettings(_ app: XCUIApplication) {
        ToolbarPath.openSettings(app)
        focus(app, "settings.page.search")
        press(.select)
        XCTAssertTrue(
            app.descendants(matching: .any)["settings.searchEngine"].waitForExistence(timeout: 5), "no Search page")
    }

    /// Holds Select on what has focus and chooses `row` in its menu. The menu's rows are found by
    /// label and report no focus (`HeldMenuTests`), so Down counts them: the menus here are in order.
    @MainActor
    private func chooseHeld(_ app: XCUIApplication, _ row: String, file: StaticString = #filePath, line: UInt = #line) {
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        let target = label(app, row)
        XCTAssertTrue(target.waitForExistence(timeout: 5), "no \(row) in the held menu", file: file, line: line)
        Thread.sleep(forTimeInterval: 1)
        if row == "Remove All" { press(.down) }
        XCUIRemote.shared.press(.select)
        let gone = PredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: target)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "the menu stayed", file: file, line: line)
        Thread.sleep(forTimeInterval: 1)
    }

    /// Moves focus to `identifier` with the arrows.
    @MainActor
    private func focus(_ app: XCUIApplication, _ identifier: String, file: StaticString = #filePath, line: UInt = #line)
    {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        for _ in 0..<24 where !(target.exists && ToolbarPath.hasFocus(app, target)) {
            guard let from = FocusLook.focused(app) else { break }
            guard target.exists else {
                press(.down)
                continue
            }
            let a = from.frame
            let b = target.frame
            XCUIRemote.shared.press(
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left)
            Thread.sleep(forTimeInterval: 0.3)
        }
        expectFocus(app, identifier, file: file, line: line)
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, _ identifier: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if target.exists, ToolbarPath.hasFocus(app, target) { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        let found = FocusLook.focused(app).map { "\($0.identifier) \($0.label)" } ?? "nothing"
        XCTFail("focus is on \(found), not on \(identifier)", file: file, line: line)
    }
}
