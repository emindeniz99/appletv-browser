//
//  LostFavouritesTests.swift
//  BrowserUITests
//
//  A favourite is kept from the moment Share says "Added to Favorites". tvOS ends a suspended app
//  without a word, a crash ends a running one, and a UI test's relaunch kills it: none of them may
//  take a favourite the user was just told was added, as Safari writes a bookmark at once
//  (docs/bugs/2026-11-16-favourites-lost-on-a-kill.md). Each test adds favourites and kills the
//  app as soon as the toast shows, then reads them back in Bookmarks.
//
//  `ui:only` starts the class on a fresh install, so the first test's launches are the first
//  minute after an install, while the block lists convert: the load in which the README
//  screenshots lost four of six favourites. The second runs once that is over, to tell "lost on a
//  kill" from "lost under load".
//

import XCTest

nonisolated final class LostFavouritesTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The first launches after the install, the block lists converting.
    @MainActor
    func test1FavouritesAddedUnderLoadSurviveAKill() {
        let pages = ["load1", "load2", "load3"]
        for page in pages { addFavoriteThenKill(page) }
        assertFavorites(pages)
    }

    /// The same once the app is quiet: it first sits on the start page until the conversions of the
    /// install are over.
    @MainActor
    func test2FavouritesAddedQuietSurviveAKill() {
        let idle = launch(page: nil)
        Thread.sleep(forTimeInterval: 60)
        idle.terminate()
        let pages = ["quiet1", "quiet2", "quiet3"]
        for page in pages { addFavoriteThenKill(page) }
        assertFavorites(pages)
    }

    /// Opens `/hop?p=<page>`, adds it to Favorites from Share and kills the app the moment the toast
    /// says it was added.
    @MainActor
    private func addFavoriteThenKill(_ page: String) {
        let app = launch(page: server + "/hop?p=" + page)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop \(page)", timeout: 20), "\(page) did not open")
        ToolbarPath.raise(app)
        choose(app, "toolbar.share")
        choose(app, "share.addToFavorites")
        let toast = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Added to Favorites")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "no toast for \(page)")
        app.terminate()
    }

    /// Every one of `pages` is in Bookmarks after a relaunch, as a favourite.
    @MainActor
    private func assertFavorites(_ pages: [String]) {
        let app = launch(page: nil)
        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.bookmarks"])
        // The Favorites section, or the empty Bookmarks' text when every one was lost.
        let opened = app.staticTexts.matching(
            NSPredicate(format: "label == 'Favorites' OR label BEGINSWITH 'Press Play/Pause on any page'")
        ).firstMatch
        XCTAssertTrue(opened.waitForExistence(timeout: 10), "Bookmarks did not open")
        Thread.sleep(forTimeInterval: 1)
        // A tile of the Favorites section: its title and host. The sidebar's rows under the panel
        // (the tab, Recently Closed) name the pages too, so they do not count.
        let empty = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Press Play/Pause on any page'"))
            .firstMatch.exists
        let missing = pages.filter {
            empty
                || !app.buttons.matching(
                    NSPredicate(
                        format:
                            "label CONTAINS %@ AND label CONTAINS '127.0.0.1' AND NOT (identifier BEGINSWITH 'sidebar.')",
                        "Hop \($0)")
                ).firstMatch.exists
        }
        XCTAssertEqual(missing, [], "favourites lost to the kill: \(missing) of \(pages)")
        app.terminate()
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Favorites on Start Page off takes the shelf away and leaves the next one; on again, the same
    /// favourites are there, so hiding loses nothing.
    @MainActor
    func testAHiddenFavoritesShelfComesBackWithItsFavourites() {
        func start(_ arguments: [String]) -> XCUIApplication {
            let app = XCUIApplication()
            // A profile with the starter favourites, which the suggestions follow.
            app.launchArguments =
                TestLaunch.arguments + [
                    "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBLocalOnly", "YES",
                    "-WBProfile", "5a5a0d02",
                ] + arguments
            app.launchEnvironment = Monkey.appEnvironment()
            app.launch()
            return app
        }
        let hidden = start(["-settings.showFavorites", "NO"])
        XCTAssertTrue(hidden.staticTexts["Suggested Sites"].waitForExistence(timeout: 8), "no Suggested Sites shelf")
        XCTAssertFalse(hidden.staticTexts["Favorites"].exists, "the Favorites shelf shows while it is off")
        hidden.terminate()
        let shown = start([])
        XCTAssertTrue(shown.staticTexts["Favorites"].waitForExistence(timeout: 8), "Favorites did not come back")
    }

    /// A launch on `page`, or on the start page. `-library.seeded` keeps the starter favourites out,
    /// and `-settings.showSuggestedSites NO` the suggestions.
    @MainActor
    private func launch(page: String?) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-library.seeded", "YES",
                "-settings.showSuggestedSites", "NO",
            ]
        if let page { app.launchArguments += ["-WBOpenURL", page] }
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Moves focus to `identifier` with the arrows, then presses it.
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
}
