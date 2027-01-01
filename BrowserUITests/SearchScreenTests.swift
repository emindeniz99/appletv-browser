//
//  SearchScreenTests.swift
//  BrowserUITests
//
//  The search screen before anything is typed (DESIGN.md, The search screen; owner, 2026-12-05):
//  no line on dictation (tvOS's own field says it), the line on the phone remote, which must say how to pair a phone when
//  none can type and to type on the phone when one can, and Recent Searches, which must show a
//  search made from a normal tab the next time the screen opens. Over a page: Edit Address, which
//  puts the page's address in the field, and the completion of a visited site's host, first of the
//  rows while typing (C35). An address typed in spoken form, as dictation leaves it, gets Go to
//  for the address it means (C8). A page open in another tab gets Switch to Tab.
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

    /// Typing the start of a visited site's host puts that site first, above the row that searches
    /// for or goes to the typed text, and Down from the keyboard lands on it.
    @MainActor
    func testTheStartOfAVisitedHostCompletesItFirst() throws {
        let app = launch(["-WBOpenURL", server + "/find"])
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Find on Page"), "the test page did not open")
        let host = try XCTUnwrap(URL(string: server)?.host)
        openSearch(app)
        typing(app).typeText(String(host.prefix(5)))
        let completion = element(app, "search.completion")
        XCTAssertTrue(completion.label.contains(host), "the completion is not the visited host: \(completion.label)")
        let typedText = NSPredicate(format: "label BEGINSWITH 'Go to' OR label BEGINSWITH 'Search'")
        let typedRow = app.buttons.matching(typedText).firstMatch
        XCTAssertTrue(typedRow.waitForExistence(timeout: 5), "no row for the typed text")
        XCTAssertLessThan(
            completion.frame.minY, typedRow.frame.minY, "the completion is not above the typed text's row")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(
            ToolbarPath.waitForFocus(on: completion, timeout: 5), "Down from the keyboard missed the completion")
    }

    /// C8: an address left in spoken form, as dictation writes it ("127 dot 0 dot 0 dot 1:8200/find."),
    /// gets the Go to row for the address it means, and Return opens that address rather than
    /// searching for the words. The test server's own address, so the page loads under
    /// `-WBLocalOnly`.
    @MainActor
    func testASpokenAddressGetsGoToTheCleanedAddress() throws {
        let app = launch([])
        let host = try XCTUnwrap(URL(string: server)).absoluteString.replacingOccurrences(of: "http://", with: "")
        let address = host + "/find"
        let spoken = address.replacingOccurrences(of: ".", with: " dot ") + "."
        openSearch(app)
        typing(app).typeText(spoken)
        let goTo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Go to \(address)")).firstMatch
        XCTAssertTrue(goTo.waitForExistence(timeout: 5), "no Go to row for \(address) after typing \(spoken)")
        typing(app).typeText("\n")
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Find on Page"), "Return did not open \(address)")
    }

    /// Edit Address, the first row over a page, puts the page's address in the field to change it.
    @MainActor
    func testEditAddressPutsThePagesAddressInTheField() {
        let app = launch(["-WBOpenURL", server + "/find"])
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Find on Page"), "the test page did not open")
        openSearch(app)
        let edit = element(app, "search.editAddress")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(ToolbarPath.waitForFocus(on: edit, timeout: 5), "Edit Address is not the first row")
        XCUIRemote.shared.press(.select)
        let field = app.searchFields.firstMatch
        let filled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", server + "/find"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [filled], timeout: 5), .completed, "the field holds \(field.value ?? "")")
        XCTAssertFalse(edit.exists, "the screen still shows the rows for an empty field")
        // Focus lands on the row that opens the address, and one Up reaches the keyboard to change it.
        let goTo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Go to'")).firstMatch
        XCTAssertTrue(goTo.waitForExistence(timeout: 5), "no Go to row for the address")
        XCTAssertTrue(ToolbarPath.waitForFocus(on: goTo, timeout: 5), "focus is not on the Go to row")
        XCUIRemote.shared.press(.up)
        let rowsTop = goTo.frame.minY
        let deadline = Date().addingTimeInterval(5)
        var focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        while Date() < deadline, !(focused.exists && focused.frame.midY < rowsTop) {
            Thread.sleep(forTimeInterval: 0.3)
            focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        }
        XCTAssertLessThan(focused.frame.midY, rowsTop, "Up did not reach the keyboard: \(focused.label)")
    }

    /// The test server (`mise run ui:only` starts one; WB_SERVER overrides its address).
    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    // MARK: Helpers

    /// Typing the start of a host open in another tab offers that tab, and Select goes to it: the
    /// page is on screen and no second tab holds it.
    @MainActor
    func testAPageOpenInAnotherTabIsSwitchedTo() throws {
        // The test page's tab, then a new tab on the start page, which is the current one. The first
        // has never been shown, so it has an address and no title yet, as a tab opened behind has.
        let host = try XCTUnwrap(URL(string: server)?.host)
        let app = launch(["-WBOpenURL", server + "/find", "-WBTestTabs", "2"])
        openSearch(app)
        typing(app).typeText(String(host.prefix(5)))
        let row = element(app, "search.switchToTab")
        XCTAssertTrue(row.label.contains(host), "the row does not name the site: \(row.label)")
        XCTAssertTrue(row.label.contains("Switch to Tab"), "the row does not say what it does: \(row.label)")
        for _ in 0..<6 where !ToolbarPath.waitForFocus(on: row, timeout: 1) { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(ToolbarPath.waitForFocus(on: row, timeout: 2), "focus did not reach Switch to Tab")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Find on Page"), "the tab did not come on screen")
        // From that tab the same words offer no tab: it is the one on screen, and no other holds it.
        openSearch(app)
        typing(app).typeText("find on")
        XCTAssertTrue(element(app, "search.find").exists)
        XCTAssertFalse(
            app.descendants(matching: .any)["search.switchToTab"].firstMatch.exists, "the page was opened twice")
    }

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
