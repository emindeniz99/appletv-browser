//
//  CrossSiteZoomTests.swift
//  BrowserUITests
//
//  A navigation in a web view that already shows a page, to a site zoomed otherwise than that
//  page, parses the next page at its own site's zoom (docs/engine.md, Page zoom). Many sites
//  choose their layout once, from `innerWidth` or a media query read in a script, as they start,
//  so the width a page's script reads while it is parsed is the one it keeps. Until 2026-12-18
//  the tab set the zoom at the commit, after the web process had begun the next document, and
//  such a page read the old page's width
//  (docs/bugs/2026-12-18-cross-site-navigation-parsed-at-old-zoom.md).
//
//  Two sites on one test server: 127.0.0.1 has no zoom of its own, so it opens at Default Page
//  Zoom, 175%, 1,097 CSS pixels wide; localhost has 300% in This Site, 640 pixels. `/small-targets`
//  reports to `/test-state`'s list `small-targets-log` the width its script reads as it is parsed
//  and on each pageshow and resize, with its host.
//

import XCTest

nonisolated final class CrossSiteZoomTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Every report, for the run's log: which width each page read, and when.
    override func tearDown() {
        print("WB-ZOOM-LOG \(log())")
    }

    private static let plainWidth = "1097"
    private static let zoomedWidth = "640"

    /// A link from the site at 175% to the site at 300%. Read 1097 with the zoom set at the commit.
    @MainActor
    func testALinkToAnotherSiteIsParsedAtItsZoom() {
        _ = launch(page: plain + "/small-targets?next=" + Self.escaped(zoomed + "/small-targets"))
        XCTAssertEqual(firstWidth(on: plainHost, after: 0), Self.plainWidth, "the first page: \(log())")
        clickTheLink()
        XCTAssertEqual(
            firstWidth(on: zoomedHost, after: 0), Self.zoomedWidth,
            "a link to a site at 300% was parsed at another width: \(log())")
    }

    /// Back in a restored tab loads the page again, in a web view made at the zoom of the page it
    /// restored: Back from the site at 300% to the one at 175%. Read 640 with the zoom set at the
    /// commit.
    @MainActor
    func testBackInARestoredTabIsParsedAtItsSitesZoom() {
        let first = launch(
            page: plain + "/small-targets?next=" + Self.escaped(zoomed + "/small-targets"), restore: true)
        XCTAssertEqual(firstWidth(on: plainHost, after: 0), Self.plainWidth, "the first page: \(log())")
        clickTheLink()
        XCTAssertNotNil(firstWidth(on: zoomedHost, after: 0), "the link did not open: \(log())")
        // The tab saves the session two seconds after the page last changed (`TabManager.scheduleSave`);
        // Home before that once restored the first page. Then to the background and ended.
        Thread.sleep(forTimeInterval: 4)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        first.terminate()

        let relaunched = log().count
        _ = launch(page: nil, restore: true)
        XCTAssertEqual(
            firstWidth(on: zoomedHost, after: relaunched), Self.zoomedWidth, "the restored page: \(log())")
        let mark = log().count
        XCUIRemote.shared.press(.menu)
        XCTAssertEqual(
            firstWidth(on: plainHost, after: mark), Self.plainWidth,
            "Back to the site at 175% was parsed at another width: \(log())")
    }

    /// An address typed in the toolbar, on the site at 300%. Read 1097 with the zoom set at the
    /// commit.
    @MainActor
    func testATypedAddressIsParsedAtItsSitesZoom() {
        let app = launch(page: plain + "/small-targets")
        XCTAssertEqual(firstWidth(on: plainHost, after: 0), Self.plainWidth, "the first page: \(log())")
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.select)
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true"))
            .firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the address opened no field to type in")
        field.typeText(zoomed + "/small-targets\n")
        XCTAssertEqual(
            firstWidth(on: zoomedHost, after: 0), Self.zoomedWidth,
            "a typed address on a site at 300% was parsed at another width: \(log())")
    }

    /// A link whose address answers 302 to the site at 300%: the load changes site before it
    /// commits. Read 1097 with the zoom set at the commit.
    @MainActor
    func testARedirectToAnotherSiteIsParsedAtItsZoom() {
        let redirect = plain + "/small-targets/redirect?to=" + Self.escaped(zoomed + "/small-targets")
        _ = launch(page: plain + "/small-targets?next=" + Self.escaped(redirect))
        XCTAssertEqual(firstWidth(on: plainHost, after: 0), Self.plainWidth, "the first page: \(log())")
        clickTheLink()
        XCTAssertEqual(
            firstWidth(on: zoomedHost, after: 0), Self.zoomedWidth,
            "a redirect to a site at 300% was parsed at another width: \(log())")
    }

    /// Back and Forward between the two sites come from WebKit's back-forward cache: the page is
    /// not parsed again, and has no answer of its own, so it takes its zoom at the commit. Its
    /// pageshow can still read the other site's width until then (13 ms in the simulator, 650 ms on
    /// a loaded Mac, nothing drawn at that width; the bug file says why), so this checks where each
    /// page ends: at its own site's width.
    @MainActor
    func testBackAndForwardFromTheCacheEndAtEachSitesZoom() {
        let app = launch(page: plain + "/small-targets?next=" + Self.escaped(zoomed + "/small-targets"))
        XCTAssertEqual(firstWidth(on: plainHost, after: 0), Self.plainWidth, "the first page: \(log())")
        clickTheLink()
        XCTAssertNotNil(firstWidth(on: zoomedHost, after: 0), "the link did not open: \(log())")

        var mark = log().count
        XCUIRemote.shared.press(.menu)
        XCTAssertEqual(
            settledWidth(on: plainHost, after: mark), Self.plainWidth,
            "Back to the site at 175% stayed at another width: \(log())")

        mark = log().count
        ToolbarPath.raise(app)
        choose(app, "toolbar.forward")
        XCTAssertEqual(
            settledWidth(on: zoomedHost, after: mark), Self.zoomedWidth,
            "Forward to the site at 300% stayed at another width: \(log())")
    }

    // MARK: Helpers

    private static let surface = "browser.surface"

    private var plain: String { KeysPage.server }
    /// The same server under its other name: another site to the app.
    private var zoomed: String { KeysPage.server.replacingOccurrences(of: "127.0.0.1", with: "localhost") }
    private var plainHost: String { URL(string: plain)?.host() ?? "" }
    private var zoomedHost: String { URL(string: zoomed)?.host() ?? "" }

    /// Opens `page`, or with nil the restored session; `restore` turns On Launch: Restore Tabs on.
    @MainActor
    private func launch(page: String?, restore: Bool = false) -> XCUIApplication {
        XCTAssertNotNil(
            KeysPage.state(reset: page != nil),
            "No test server answers at \(KeysPage.server); start scripts/test-server.py (docs/testing.md)")
        // This Site's zoom for localhost, 300%, as the stored list (`SiteZooms`) holds it. Default
        // Page Zoom stays at its default, 175%.
        let zooms = #"{"entries":[{"host":"localhost","zoom":3}]}"#
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", restore ? "YES" : "NO"]
            + ["-settings.pointerMode", "clicksOnly", "-settings.snapToLinks", "NO"]
            + ["-settings.siteZoomList", Self.plistData(zooms)]
            + (page.map { ["-WBOpenURL", $0] } ?? [])
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        FocusLook.wait(app, "the page after launch", timeout: 10) { $0 == Self.surface }
        return app
    }

    /// Select on the page's link, which covers the middle of the screen where the pointer is, once
    /// it is drawn: before the first frame a Select maps the pointer at the empty view's scale
    /// (docs/bugs/2026-12-18-first-page-parsed-at-100.md, The missed click).
    @MainActor
    private func clickTheLink() {
        let deadline = Date().addingTimeInterval(10)
        var drawn = false
        repeat {
            if let image = XCUIScreen.main.screenshot().image.cgImage {
                let scale = CGFloat(image.width) / 1920
                // The link's grey, 100 points below the pointer, clear of the buttons in the middle.
                let (r, g, b) = Self.color(of: image, at: CGPoint(x: 960 * scale, y: 640 * scale))
                drawn = (200...235).contains(r) && (200...235).contains(g) && (200...235).contains(b)
            }
            if !drawn { Thread.sleep(forTimeInterval: 0.2) }
        } while !drawn && Date() < deadline
        XCTAssertTrue(drawn, "the page's link never showed on screen")
        XCUIRemote.shared.press(.select)
    }

    /// The width a page on `host` read first, as it was parsed or shown, in the reports after
    /// the first `after`; nil when none came.
    private func firstWidth(on host: String, after: Int, timeout: TimeInterval = 15) -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let first = log().dropFirst(after).first {
                $0["h"]?.hasPrefix(host + ":") == true && ($0["ev"] == nil || $0["ev"] == "pageshow")
            }
            if let width = first?["w"] { return width }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        return nil
    }

    /// The width a page on `host` reads once it has come back (a pageshow after the first
    /// `after` reports) and stopped changing: its last report a second after the latest.
    private func settledWidth(on host: String, after: Int, timeout: TimeInterval = 15) -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        var last: [String: String]?
        repeat {
            let reports = log().dropFirst(after).filter {
                $0["h"]?.hasPrefix(host + ":") == true && $0["ev"] != "pagehide"
            }
            if reports.contains(where: { $0["ev"] == "pageshow" }) {
                if let latest = reports.last, latest == last { return latest["w"] }
                last = reports.last
                Thread.sleep(forTimeInterval: 1)
            } else {
                Thread.sleep(forTimeInterval: 0.3)
            }
        } while Date() < deadline
        return last?["w"]
    }

    private func log() -> [[String: String]] {
        (KeysPage.state()?["small-targets-log"] as? [[String: Any]] ?? []).map {
            $0.compactMapValues { "\($0)" }
        }
    }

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

    private static func escaped(_ address: String) -> String {
        address.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? address
    }

    /// `text`'s bytes as an old-style property list's data, the form a launch argument gives
    /// UserDefaults a Data value in.
    private static func plistData(_ text: String) -> String {
        "<" + Data(text.utf8).map { String(format: "%02x", $0) }.joined() + ">"
    }

    /// One pixel of `image`, 0 to 255 each.
    private static func color(of image: CGImage, at point: CGPoint) -> (Int, Int, Int) {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard
            let context = CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return (0, 0, 0) }
        let height = CGFloat(image.height)
        // The context's origin is at the bottom left: the pixel at `point` lands on its one pixel.
        context.draw(
            image, in: CGRect(x: -point.x, y: point.y - height + 1, width: CGFloat(image.width), height: height))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }
}
