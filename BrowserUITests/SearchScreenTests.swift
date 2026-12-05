//
//  SearchScreenTests.swift
//  BrowserUITests
//
//  The search screen before anything is typed (DESIGN.md, The search screen; owner, 2026-12-05):
//  no line on dictation (tvOS's own field says it), the line on the phone remote, which must say how to pair a phone when
//  none can type and to type on the phone when one can, and Recent Searches, which must show a
//  search made from a normal tab the next time the screen opens.
//
//  Each test runs in a profile of its own, with suggestions off and every load but loopback
//  refused (`-WBLocalOnly`), so nothing typed here leaves the simulator.
//

import BrowserRemote
import XCTest

nonisolated final class SearchScreenTests: XCTestCase {
    private static let profile = "5a5a0d01"

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testWithoutAPairedPhoneTheLineSaysWhereToPairOne() {
        let app = launch(["-settings.phoneRemote", "NO"])
        openSearch(app)
        // tvOS's own field already says to hold the microphone to dictate; a second line repeated it
        // (owner, 2026-12-05).
        XCTAssertFalse(
            app.descendants(matching: .any).matching(identifier: "search.dictationHint").firstMatch.exists,
            "the search screen repeats tvOS's dictation hint")
        XCTAssertEqual(
            element(app, "search.phoneHint").label,
            "To type on your phone, choose Pair a Phone in Settings > Phone Remote.")
    }

    @MainActor
    func testWithAPairedPhoneTheLineSaysToTypeThere() {
        let pairing = RemotePairing.generate()
        let app = launch(["-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)] + PhoneClient.portArguments)
        openSearch(app)
        XCTAssertEqual(element(app, "search.phoneHint").label, "Type on your phone with the phone remote.")
    }

    /// A search sent from a normal tab is the first row of Recent Searches the next time the screen
    /// opens; Clear Recent Searches is the row under the list.
    @MainActor
    func testASearchShowsUnderRecentSearchesNextTime() {
        let app = launch([])
        openSearch(app)
        let words = "wbrecent \(Int.random(in: 1000...9999))"
        typing(app).typeText(words + "\n")
        // The search's own load is refused (`-WBLocalOnly`); the screen has closed either way.
        let field = typing(app)
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: field)],
                timeout: 5) == .completed, "the search screen did not close")
        openSearch(app)
        let first = app.descendants(matching: .any).matching(identifier: "search.recentSearch").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "no Recent Searches row")
        XCTAssertTrue(first.label.contains(words), "the newest search is not first: \(first.label)")
        XCTAssertTrue(element(app, "search.clearRecentSearches").exists)
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO",
                "-WBLocalOnly", "YES", "-WBProfile", Self.profile,
            ] + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// The toolbar's address opens the search screen, over the start page as over a page.
    @MainActor
    private func openSearch(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(typing(app).waitForExistence(timeout: 5), "the search screen took no typing")
    }

    @MainActor
    private func typing(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(id) is not on the search screen")
        return element
    }
}
