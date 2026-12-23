//
//  WindowNameTests.swift
//  BrowserUITests
//
//  A page's window is its opener's to write into until a page of its own commits, and again after
//  the opener sends it to an address of no site. The toolbar and the reading pill must not name a
//  site over what the opener wrote (docs/bugs/2026-12-22-window-names-uncommitted-address.md;
//  `ShownAddress` and `TabAddress` in BrowserCore). Each test launches on `/window-name`, whose
//  Open button sits where the pointer starts: it opens a window at the server's other name and
//  writes a false sign-in page there.
//
//  Needs the test server (`mise run ui:only` starts one; TEST_RUNNER_WB_SERVER overrides the
//  address). Simulator only.
//

import XCTest

nonisolated final class WindowNameTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// `window.open` of an https address, `stop()`, then the opener's own page: the toolbar said
    /// "localhost, Secure" over it.
    @MainActor
    func testAStoppedWindowIsNotNamedForTheAddressAskedFor() {
        let app = openWindow("kind=stop&tls=1")
        expectNoSite(app, "after stop()")
    }

    /// The same while the address never answers, and still after a press of Reload: the page
    /// chose that address, not the user.
    @MainActor
    func testAWindowWhoseAddressNeverAnswersIsNotNamedForIt() {
        let app = openWindow("kind=hang")
        expectNoSite(app, "while the address does not answer")
        XCTAssertTrue(app.buttons["toolbar.reload"].exists, "the toolbar has no Reload or Stop")
        for _ in 0..<8 where !app.buttons["toolbar.reload"].hasFocus {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(app.buttons["toolbar.reload"].hasFocus, "could not move focus to Reload")
        // Stop, then Reload.
        for step in ["Stop", "Reload"] {
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 1.5)
            expectNoSite(app, "after \(step)")
        }
    }

    /// An empty answer (204) leaves the window's first document, the opener's, on screen.
    @MainActor
    func testAWindowWhoseAddressHasNoPageIsNotNamedForIt() {
        let app = openWindow("kind=nocontent")
        expectNoSite(app, "after a 204")
    }

    /// The other site's page did load; then the opener sent the window to about:blank, which has
    /// the opener's origin, and wrote its own page there. The site's name stayed.
    @MainActor
    func testAWindowSentToABlankPageLosesTheNameOfItsSite() {
        let app = openWindow("kind=moved")
        XCTAssertTrue(kinds().contains("child"), "the other site's page never loaded: \(reports())")
        expectNoSite(app, "on about:blank")
    }

    /// The same with a page the opener made itself, at a `blob:` address.
    @MainActor
    func testAWindowSentToABlobPageLosesTheNameOfItsSite() {
        let app = openWindow("kind=blob")
        XCTAssertTrue(kinds().contains("child"), "the other site's page never loaded: \(reports())")
        expectNoSite(app, "on a blob: page", shows: "blob:")
    }

    /// The saved session keeps the address the window was for, without the title the opener wrote:
    /// after a relaunch the site's own page loads there, and only then does its name stand over it.
    @MainActor
    func testARelaunchOpensTheSitesOwnPageInTheWindowsTab() {
        let app = openWindow("kind=stop", restoreTabs: true)
        expectNoSite(app, "before the relaunch")
        // The tab saves the session two seconds after the page last changed; the background saves too.
        Thread.sleep(forTimeInterval: 3)
        XCUIRemote.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        app.terminate()
        XCTAssertNotNil(fetchReports(reset: true))
        app.launchArguments = TestLaunch.arguments + arguments(restoreTabs: true)
        app.launch()
        XCTAssertTrue(wait(for: ["child"]), "the window's address did not load after the relaunch: \(reports())")
        let title = ToolbarPath.pageTitle(app)
        XCTAssertFalse(title.contains("Written by the opener"), "the opener's title came back: \(title)")
        ToolbarPath.raise(app)
        let label = app.buttons["toolbar.address"].label
        XCTAssertTrue(label.contains("localhost"), "the site's own page is not named: \(label)")
    }

    // MARK: What a site is asked or allowed in such a window
    //
    // A trusted click, blocking, and the entry screen's own line held before the fix too. They keep the other answers to "which site is this" from
    // taking the address asked for: each window was opened for localhost and holds 127.0.0.1's page.
    // The window's alerts are checked by hand (`?then=dialogs`, docs/test-pages.md): the page waits
    // inside `alert()`, and XCUITest's look at the page's elements waits with it.

    /// The browser's own entry screen for a password field there names no site, and so gives
    /// AutoFill none: the page is at about:blank, which has no origin of its own to report.
    @MainActor
    func testAPasswordFieldInTheWindowIsNotTheOtherSites() {
        let app = openWindow("kind=stop&then=password")
        let cancel = app.buttons["pageEntry.cancel"].firstMatch
        for _ in 0..<3 where !cancel.exists {
            XCUIRemote.shared.press(.select)
            _ = cancel.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(cancel.exists, "the password field opened no entry screen")
        XCTAssertTrue(names(app, "Unknown site"), "the entry screen: \(app.debugDescription)")
        XCTAssertFalse(names(app, "localhost"), "the entry screen names the other site: \(app.debugDescription)")
    }

    /// With Trusted Clicks a press lands in the opener's page, as in any page of the opener's.
    @MainActor
    func testATrustedClickLandsInTheOpenersPage() {
        _ = openWindow("kind=stop&then=button", extra: ["-settings.trustedClicks", "YES"])
        for _ in 0..<3 where !kinds().contains("clicked") {
            XCUIRemote.shared.press(.select)
            _ = wait(for: ["clicked"], timeout: 3)
        }
        XCTAssertEqual(value("clicked", "trusted"), "true", "\(reports())")
    }

    /// Blocking is off for localhost. A page of 127.0.0.1 gets none of that by opening a window for
    /// localhost and writing its own page there.
    @MainActor
    func testAWindowBorrowsNoBlockingChoice() {
        func hex(_ text: String) -> String { "<" + text.utf8.map { String(format: "%02x", $0) }.joined() + ">" }
        _ = openWindow(
            "kind=stop&then=image",
            extra: [
                "-WBProfile", "guest", "-blocking.myFilters", hex(#"{"t":"/window-name/blocked.gif","on":true}"#),
                "-blocking.offSites", hex(#"{"hosts":["localhost"]}"#),
            ])
        XCTAssertTrue(wait(for: ["image"]), "the opener's page never asked for its image: \(reports())")
        let hits = reports().filter { $0["kind"] == "hit" && $0["from"] == "window" }
        XCTAssertTrue(hits.isEmpty, "the window's page got past My Filters: \(reports())")
    }

    /// Allowed Websites Only, with 127.0.0.1 alone on the list: a window for localhost never asks
    /// for its page, and the toolbar does not name localhost over what the opener wrote.
    @MainActor
    func testAWindowForASiteOffTheAllowedListLoadsNothing() {
        let app = openWindow(
            "kind=hang", extra: ["-settings.allowedSitesOnly", "YES", "-settings.allowedSites", "(\"127.0.0.1\")"])
        XCTAssertTrue(app.staticTexts["This Website Isn't Allowed"].waitForExistence(timeout: 5), "no refusal")
        XCTAssertFalse(kinds().contains("asked-hang"), "the page off the list was asked for: \(reports())")
        ToolbarPath.raise(app)
        XCTAssertEqual(app.buttons["toolbar.address"].label, "about:blank, Not Secure", "the toolbar over the refusal")
    }

    // MARK: Helpers

    /// Whether anything in `element` says `text`.
    @MainActor
    private func names(_ element: XCUIElement, _ text: String) -> Bool {
        element.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// The toolbar and the pill name no site, and say Not Secure, over the opener's page.
    @MainActor
    private func expectNoSite(
        _ app: XCUIApplication, _ when: String, shows: String = "about:blank", file: StaticString = #filePath,
        line: UInt = #line
    ) {
        ToolbarPath.raise(app, file: file, line: line)
        let label = app.buttons["toolbar.address"].label
        XCTAssertFalse(
            label.contains("localhost"), "the toolbar names the other site \(when): \(label)", file: file, line: line)
        XCTAssertEqual(label, "\(shows), Not Secure", "the toolbar \(when)", file: file, line: line)
        let pill = app.descendants(matching: .any)["pill"].firstMatch
        if pill.exists {
            XCTAssertFalse(
                pill.label.contains("localhost"), "the pill names the other site \(when): \(pill.label)", file: file,
                line: line)
        }
    }

    private func arguments(restoreTabs: Bool) -> [String] {
        [
            "-settings.showHints", "NO", "-settings.restoreTabs", restoreTabs ? "YES" : "NO",
            "-settings.pointerMode", "pointer", "-AppleLanguages", "(en)",
        ]
    }

    /// Launches on `/window-name?<query>` and presses Select until the opener has written into its
    /// window, which is then on screen.
    @MainActor
    private func openWindow(_ query: String, restoreTabs: Bool = false, extra: [String] = []) -> XCUIApplication {
        XCTAssertNotNil(fetchReports(reset: true), "No test server answers at \(server)")
        XCTAssertEqual(URL(string: server)?.host(), "127.0.0.1", "the window must be at the server's other name")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + arguments(restoreTabs: restoreTabs) + extra + [
                "-WBOpenURL", server + "/window-name?" + query,
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        XCTAssertTrue(wait(for: ["page"], timeout: 60), "the page never loaded: \(reports())")
        Thread.sleep(forTimeInterval: 2)
        // The first Select after a launch can go to showing the pointer.
        for _ in 0..<3 where !kinds().contains("opened") {
            XCUIRemote.shared.press(.select)
            _ = wait(for: ["opened"], timeout: 3)
        }
        XCTAssertEqual(value("opened", "returned"), "object", "window.open gave no window: \(reports())")
        XCTAssertTrue(wait(for: ["written"], timeout: 25), "the opener never wrote its page: \(reports())")
        // Without this the test would pass on a window the opener could not write into.
        XCTAssertEqual(value("written", "how"), "ok", "the opener could not write: \(reports())")
        Thread.sleep(forTimeInterval: 1)
        return app
    }

    /// Waits until every kind in `expected` has reported.
    @MainActor
    private func wait(for expected: [String], timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !Set(expected).isSubset(of: kinds()), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
        }
        return Set(expected).isSubset(of: kinds())
    }

    private func kinds() -> [String] { reports().compactMap { $0["kind"] } }

    /// The first report of `kind`'s `key`.
    private func value(_ kind: String, _ key: String) -> String? {
        reports().first { $0["kind"] == kind }?[key]
    }

    private func reports() -> [[String: String]] { fetchReports() ?? [] }

    /// `/window-name/state`: what the pages reported.
    private func fetchReports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/window-name/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "window-name state")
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
}
