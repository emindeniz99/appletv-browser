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
        XCTAssertNotNil(
            KeysPage.state(reset: true),
            "No test server answers at \(KeysPage.server); start scripts/test-server.py (docs/testing.md)")
        let next = KeysPage.server.replacingOccurrences(of: "127.0.0.1", with: "localhost") + "/small-targets"
        let escaped = next.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? next
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"]
            + ["-settings.pointerMode", "clicksOnly", "-settings.snapToLinks", "NO", "-WBTestEndPage", "8"]
            + ["-WBOpenURL", KeysPage.server + "/small-targets?next=" + escaped]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()

        XCTAssertEqual(ratios(on: "127.0.0.1", count: 1), ["2"], "the page is not sharp to begin with")
        XCTAssertEqual(ratios(on: "127.0.0.1", count: 2), ["2", "1"], "the page did not come back lighter")
        // The link covers the middle of the screen, where the pointer is. A Select before the page is
        // drawn again is lost, so it is pressed until the next site answers.
        for _ in 0..<6 where ratios(on: "localhost", count: 1, timeout: 3).isEmpty {
            XCUIRemote.shared.press(.select)
        }
        XCTAssertEqual(ratios(on: "localhost", count: 1), ["2"], "the next site's page is not sharp")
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
