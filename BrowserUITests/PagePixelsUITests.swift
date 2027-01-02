//
//  PagePixelsUITests.swift
//  BrowserUITests
//
//  A page whose process ended comes back drawn with one pixel a point instead of two, so that it holds
//  less, and the next site is sharp again (docs/engine.md, BrowserWebView). `-WBTestEndPage` ends the
//  process, since a simulator has no memory limit. `/small-targets` reports `devicePixelRatio` and its
//  host each time it is parsed; 127.0.0.1 and localhost are two sites to the app.
//

import XCTest

nonisolated final class PagePixelsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAPageThatEndedComesBackWithFewerPixelsUntilTheNextSite() {
        launch(endingAfter: 8, next: "/small-targets")

        XCTAssertEqual(ratios(on: "127.0.0.1", count: 1), ["2"], "the page is not sharp to begin with")
        XCTAssertEqual(ratios(on: "127.0.0.1", count: 2), ["2", "1"], "the page did not come back lighter")
        // The link covers the middle of the screen, where the pointer is. A Select before the page is
        // drawn again is lost, so it is pressed until the next site answers.
        for _ in 0..<6 where ratios(on: "localhost", count: 1, timeout: 3).isEmpty {
            XCUIRemote.shared.press(.select)
        }
        XCTAssertEqual(ratios(on: "localhost", count: 1), ["2"], "the next site's page is not sharp")
    }

    /// The process of an app that is away is ended for something else's memory, not for the page's: the
    /// page comes back as it was (docs/bugs/2027-01-02-page-comes-back-softer-from-the-background.md).
    /// The flag's timer stands still with the app, so the ending may come just as the app returns,
    /// which is when the app hears of one on the TV too.
    @MainActor
    func testAPageThatEndedWhileTheAppWasAwayComesBackSharp() {
        let app = launch(endingAfter: 12, next: nil)
        XCTAssertEqual(ratios(on: "127.0.0.1", count: 1), ["2"], "the page is not sharp to begin with")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 14)
        app.activate()
        XCTAssertEqual(ratios(on: "127.0.0.1", count: 2), ["2", "2"], "the page came back lighter, or not at all")
    }

    /// The old page's process ends while the page the viewer chose is on its way: the choice opens. WebKit
    /// drops its load, and the old page came back in its place
    /// (docs/bugs/2027-01-02-chosen-page-dropped-when-the-old-one-ends.md).
    @MainActor
    func testTheChosenPageOpensWhenTheOldOneEnds() {
        launch(endingAfter: 14, next: "/small-targets?wait=20")
        XCTAssertEqual(ratios(on: "127.0.0.1", count: 1), ["2"], "the page is not there")
        Thread.sleep(forTimeInterval: 1)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(ratios(on: "localhost", count: 1, timeout: 45), ["2"], "the chosen page did not open")
        XCTAssertEqual(ratios(on: "127.0.0.1", count: 1), ["2"], "the old page loaded again")
    }

    /// Opens `/small-targets`, whose process ends `seconds` after its web view was made; `next` is where
    /// the link in the middle of it goes on the other site.
    @MainActor
    @discardableResult
    private func launch(endingAfter seconds: Int, next: String?) -> XCUIApplication {
        XCTAssertNotNil(
            KeysPage.state(reset: true),
            "No test server answers at \(KeysPage.server); start scripts/test-server.py (docs/testing.md)")
        var page = "/small-targets"
        if let next {
            let address = KeysPage.server.replacingOccurrences(of: "127.0.0.1", with: "localhost") + next
            page += "?next=" + (address.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? address)
        }
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"]
            + ["-settings.pointerMode", "clicksOnly", "-settings.snapToLinks", "NO", "-WBTestEndPage", "\(seconds)"]
            + ["-WBOpenURL", KeysPage.server + page]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// The `devicePixelRatio` each page on `host` read as it was parsed, once there are `count` of them.
    private func ratios(on host: String, count: Int, timeout: TimeInterval = 20) -> [String] {
        let deadline = Date().addingTimeInterval(timeout)
        var found: [String] = []
        repeat {
            let log = KeysPage.state()?["small-targets-log"] as? [[String: Any]] ?? []
            found = log.filter { ($0["h"] as? String)?.hasPrefix(host + ":") == true && $0["ev"] == nil }
                .compactMap { $0["d"] as? String }
            if found.count >= count { break }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        return found
    }
}
