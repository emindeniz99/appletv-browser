//
//  RearrangeTests.swift
//  BrowserUITests
//
//  Move on the start page's Favorites and in Bookmarks (DESIGN.md, Edit in place), as the Apple TV
//  Home Screen rearranges apps: the arrows carry the lifted tile one cell, Select or Back drops it
//  where it is, and the new order is the stored one, so it is still there after a relaunch. Left
//  from the start page's leading edge opens the sidebar, except while a tile is carried, when Left
//  carries it.
//
//  XCUIRemote's long press does not open a held menu (FocusTransitions, 2026-11-07), so
//  `-WBTestMove favorites|bookmarks` lifts the grid's first tile when it shows, as Move in its menu
//  would, and `-WBTestBookmarks 4` gives Bookmarks' own section four tiles. The tests run in a
//  profile of their own, whose order earlier runs may have changed: each test reads the order it
//  starts from. XCUIRemote cannot swipe; the swipe takes the same path as the press here (a focus
//  move with a direction, `TileCarryHost`), which only the TV can show.
//

import XCTest

nonisolated final class RearrangeTests: XCTestCase {
    /// A profile only these tests use, so their moves never reorder another test's favourites.
    static let profile = "5a5a0e01"
    /// The favourites a new profile starts with (`LibraryStore.starterFavorites`, from
    /// `SuggestedSites`): eight, so two rows of six.
    static let starterTitles = [
        "YouTube", "Google", "Wikipedia", "Internet Archive", "Radio Garden", "Windy", "Flightradar24", "Lichess TV",
    ]
    static let columns = 6

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIApplication().terminate()
    }

    /// Right then Down carries the first favourite to the second row; Select drops it, after which
    /// Right moves focus and not the tile; the order is the same after a relaunch.
    @MainActor
    func testMoveAFavoriteAndKeepItAfterARelaunch() {
        let app = launch(["-WBTestMove", "favorites"])
        let before = favorites(app)
        XCTAssertGreaterThan(before.count, Self.columns, "the test needs two rows of favourites: \(before)")
        var expected = before
        expected.swapAt(0, 1)
        press(.right)
        XCTAssertEqual(favorites(app), expected, "Right did not carry the tile one cell")
        let down = min(1 + Self.columns, before.count - 1)
        expected.insert(expected.remove(at: 1), at: down)
        press(.down)
        XCTAssertEqual(favorites(app), expected, "Down did not carry the tile into the second row")
        press(.select)
        press(.right)
        XCTAssertEqual(favorites(app), expected, "after Select dropped it, Right still carried the tile")
        // The save follows a second after the last change.
        Thread.sleep(forTimeInterval: 2)
        app.terminate()
        let again = launch([])
        XCTAssertEqual(favorites(again), expected, "the new order did not survive a relaunch")
    }

    /// While a favourite is carried, Left carries it and never opens the sidebar, and nothing moves
    /// at the grid's edge. Back drops it where it is now, as the Home Screen does. With nothing
    /// carried, Left from the first column opens the sidebar.
    @MainActor
    func testBackDropsWhereItIsAndLeftOpensTheSidebarOnlyWithNothingCarried() {
        let app = launch(["-WBTestMove", "favorites"])
        let before = favorites(app)
        let sidebar = app.buttons["sidebar.newTab"]
        press(.left)
        XCTAssertFalse(sidebar.waitForExistence(timeout: 1.5), "Left at the edge opened the sidebar during a move")
        XCTAssertEqual(favorites(app), before, "Left at the first column moved something")
        press(.right)
        press(.left)
        XCTAssertFalse(sidebar.exists, "Left during a move opened the sidebar")
        XCTAssertEqual(favorites(app), before, "Left did not carry the tile back")
        press(.right)
        var expected = before
        expected.swapAt(0, 1)
        press(.menu)
        XCTAssertFalse(sidebar.exists)
        XCTAssertEqual(favorites(app), expected, "Back did not leave the tile where it was carried")
        // Dropped: Left now moves focus to the first tile, then opens the sidebar.
        press(.left)
        XCTAssertEqual(favorites(app), expected, "after Back dropped it, Left still carried the tile")
        press(.left)
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5), "Left from the first column did not open the sidebar")
        // Put the order back, so a later run starts as this one did.
        Thread.sleep(forTimeInterval: 2)
    }

    /// In Bookmarks, a bookmark that is not a favourite moves among its own section, and the order
    /// is the same after a relaunch. The favourites stay as they were.
    @MainActor
    func testMoveABookmarkAndKeepItAfterARelaunch() {
        let app = launch(["-WBTestMove", "bookmarks", "-WBTestBookmarks", "4"])
        let favoritesBefore = favorites(app)
        openBookmarks(app)
        let before = bookmarks(app)
        XCTAssertEqual(before.count, 4, "Bookmarks' own section does not show the four test bookmarks: \(before)")
        // The first tile of the section is lifted; Right twice carries it two places.
        var expected = before
        expected.insert(expected.remove(at: 0), at: 2)
        press(.right)
        press(.right)
        XCTAssertEqual(bookmarks(app), expected, "Right did not carry the bookmark")
        press(.menu)
        Thread.sleep(forTimeInterval: 2)
        app.terminate()
        let again = launch(["-WBTestBookmarks", "4"])
        XCTAssertEqual(favorites(again), favoritesBefore, "moving a bookmark reordered the favourites")
        openBookmarks(again)
        XCTAssertEqual(bookmarks(again), expected, "the new order did not survive a relaunch")
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBProfile", Self.profile,
            ]
            + PhoneClient.portArguments + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let first = app.descendants(matching: .any)["start.first"]
        XCTAssertTrue(first.waitForExistence(timeout: 10), "the start page did not show")
        Thread.sleep(forTimeInterval: 1)
        return app
    }

    @MainActor
    private func press(_ button: XCUIRemote.Button) {
        XCUIRemote.shared.press(button, forDuration: button == .menu ? 0.15 : 0)
        Thread.sleep(forTimeInterval: 0.8)
    }

    /// The start page's favourites, by title, in reading order.
    @MainActor
    private func favorites(_ app: XCUIApplication) -> [String] {
        tiles(app) { label in Self.starterTitles.first { label.hasPrefix($0 + ",") } }
    }

    /// Bookmarks' own section, by title, in reading order.
    @MainActor
    private func bookmarks(_ app: XCUIApplication) -> [String] {
        tiles(app) { label in
            guard label.hasPrefix("Bookmark ") else { return nil }
            return label.split(separator: ",").first.map(String.init)
        }
    }

    /// Tiles whose label `title` names, in reading order: rows by their middle, a few points apart
    /// while they jiggle, then left to right.
    @MainActor
    private func tiles(_ app: XCUIApplication, _ title: (String) -> String?) -> [String] {
        let found = app.buttons.allElementsBoundByIndex.compactMap { button -> (String, CGRect)? in
            guard let snapshot = try? button.snapshot(), let name = title(snapshot.label) else { return nil }
            return (name, snapshot.frame)
        }
        return found.sorted { a, b in
            let rowA = (a.1.midY / 100).rounded()
            let rowB = (b.1.midY / 100).rounded()
            return rowA == rowB ? a.1.midX < b.1.midX : rowA < rowB
        }.map(\.0)
    }

    /// The Play/Pause cycle to the sidebar, then Down to its Bookmarks row and Select.
    @MainActor
    private func openBookmarks(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.playPause)
        let row = app.buttons["sidebar.bookmarks"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Play/Pause opened no sidebar")
        for _ in 0..<8 {
            let cell = app.cells.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            if cell.exists, cell.frame.contains(CGPoint(x: row.frame.midX, y: row.frame.midY)) { break }
            press(.down)
        }
        press(.select)
        let header = app.staticTexts["Bookmarks"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 5), "Bookmarks did not open")
        Thread.sleep(forTimeInterval: 1)
    }
}
