//
//  DarkPagesTests.swift
//  BrowserUITests
//
//  Dark Pages as the viewer sees it: colours sampled from the screen, since nothing of a page's
//  paint shows in the accessibility tree. `/dark-sample` puts large blocks at fixed places: text
//  in the page's default colour, a black box, a pale yellow picture, the same picture in a shadow
//  root and in an inline `background:` shorthand, on a page that sets no background
//  (`DarkPagesStyle`; docs/research/2026-11-16-dark-pages-alternatives.md).
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address). Simulator only.
//

import XCTest

nonisolated final class DarkPagesTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Where each block of `/dark-sample` is, as a fraction of the screen.
    private enum Spot {
        static let background = CGPoint(x: 0.5, y: 0.15)
        static let text = CGPoint(x: 0.15, y: 0.5)
        static let ink = CGPoint(x: 0.33, y: 0.5)
        static let photo = CGPoint(x: 0.51, y: 0.5)
        static let shadowPhoto = CGPoint(x: 0.69, y: 0.5)
        static let shorthandPhoto = CGPoint(x: 0.87, y: 0.5)
    }

    /// WebKit's colour filter: the page reads light on dark, and its pictures keep their colours
    /// exactly, since the filter changes CSS colours only.
    @MainActor
    func testTheColourFilterDarkensThePageAndKeepsItsPictures() {
        let screen = open("/dark-sample", ["-settings.darkPages", "on"])
        XCTAssertLessThan(screen.brightness(Spot.background), 0.25, "the page's background is not dark")
        XCTAssertGreaterThan(screen.brightness(Spot.text), 0.6, "text in the default colour is not light")
        XCTAssertGreaterThan(screen.brightness(Spot.ink), 0.6, "the black box is not light")
        for (name, spot) in [
            ("picture", Spot.photo), ("shadow root's", Spot.shadowPhoto), ("shorthand's", Spot.shorthandPhoto),
        ] {
            XCTAssertTrue(screen.isPaleYellow(spot), "the \(name) picture changed: \(screen.colour(spot))")
        }
    }

    /// Where WebKit has no colour filter the page is inverted, and its pictures turned back, also
    /// those in a shadow root and in an inline `background:` shorthand (both came out as negatives
    /// before 2026-11-16).
    @MainActor
    func testTheFallbackInversionStillDarkensThePage() {
        let screen = open("/dark-sample", ["-settings.darkPages", "on", "-WBTestNoColorFilter", "YES"])
        XCTAssertLessThan(screen.brightness(Spot.background), 0.25, "the page's background is not dark")
        XCTAssertGreaterThan(screen.brightness(Spot.text), 0.6, "text in the default colour is not light")
        XCTAssertGreaterThan(screen.brightness(Spot.ink), 0.6, "the black box is not light")
        // Inverted twice, a picture comes back close to its colours, not exactly.
        for (name, spot) in [
            ("picture", Spot.photo), ("shadow root's", Spot.shadowPhoto), ("shorthand's", Spot.shorthandPhoto),
        ] {
            let c = screen.colour(spot)
            XCTAssertTrue(screen.brightness(spot) > 0.7 && c.red > c.blue, "the \(name) picture is a negative: \(c)")
        }
    }

    /// Dark Pages Off leaves the page as the site drew it.
    @MainActor
    func testOffLeavesThePageAlone() {
        let screen = open("/dark-sample", ["-settings.darkPages", "off"])
        XCTAssertGreaterThan(screen.brightness(Spot.background), 0.9, "the page's background changed")
        XCTAssertLessThan(screen.brightness(Spot.text), 0.2, "the text changed")
        XCTAssertLessThan(screen.brightness(Spot.ink), 0.2, "the black box changed")
        XCTAssertTrue(screen.isPaleYellow(Spot.photo), "the picture changed: \(screen.colour(Spot.photo))")
    }

    /// A page with its own dark theme is left as it draws itself: filtered again it would turn
    /// light.
    @MainActor
    func testAPagesOwnDarkThemeIsLeftAlone() {
        let screen = open("/dark-sample?own=1", ["-settings.darkPages", "on"])
        XCTAssertLessThan(screen.brightness(Spot.background), 0.15, "the page's own dark background was turned")
        XCTAssertGreaterThan(screen.brightness(Spot.ink), 0.8, "the page's own light box was turned")
        XCTAssertTrue(screen.isPaleYellow(Spot.photo), "the picture changed: \(screen.colour(Spot.photo))")
    }

    /// Whether a page is dark already, judged by this WebKit on real computed colours: a light
    /// background written as `oklch()`, `lab()` or `color(display-p3 …)` is darkened, and a dark
    /// wrapper over a transparent body is the page's own theme
    /// (docs/bugs/2026-12-07-dark-pages-misreads-modern-colours.md). `/dark-syntax` puts the
    /// decision, the root's `data-wb-dark`, in the title, and how often it was changed: never on a
    /// light page and once on a dark one, also when the browser looks again after the load, since
    /// each change styles the whole page again
    /// (docs/bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md).
    @MainActor
    func testEveryColourSyntaxIsJudgedByItsColour() {
        let cases = [
            ("white", "on"), ("oklch-light", "on"), ("lab-light", "on"), ("p3-white", "on"), ("none", "on"),
            ("dark", "own"), ("oklch-dark", "own"), ("root-dark", "own"), ("layer-dark", "own"),
            ("wrapper-dark", "own"), ("inherit-dark", "own"),
        ]
        for (name, expected) in cases {
            let app = launch(page: "/dark-syntax?case=\(name)", ["-settings.darkPages", "on"])
            let title = "Dark syntax \(name) dark=\(expected) changes=\(expected == "on" ? 0 : 1) settled"
            XCTAssertTrue(
                ToolbarPath.waitForTitle(app, containing: title, timeout: 20),
                "\(name): \(ToolbarPath.pageTitle(app))")
            app.terminate()
        }
    }

    /// The colour filter's rule is a WebKit user style sheet: a page that looks through every style
    /// sheet and style element it can reach finds nothing of it, though the page is darkened.
    @MainActor
    func testThePageCannotReadTheColourFilter() throws {
        XCTAssertNotNil(reports("dark-attack", reset: true), "No test server answers at \(server)")
        _ = launch(page: "/dark-attack", ["-settings.darkPages", "on"])
        let deadline = Date().addingTimeInterval(30)
        var seen: [[String: String]] = []
        while Date() < deadline, seen.count < 2 {
            Thread.sleep(forTimeInterval: 0.5)
            seen = reports("dark-attack") ?? []
        }
        let last = try XCTUnwrap(seen.last, "the page never reported")
        XCTAssertEqual(last["attr"], "on", "Dark Pages did not darken the page: \(seen)")
        XCTAssertTrue(seen.allSatisfy { $0["rule"] == "0" }, "the page found the colour filter's rule: \(seen)")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    @discardableResult
    private func launch(page: String, _ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBAppearance", "dark", "-WBOpenURL",
                server + page,
            ]
            + extra
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Launches on `page` and gives back the screen once the page has loaded and settled.
    @MainActor
    private func open(_ page: String, _ extra: [String]) -> Screen {
        let app = launch(page: page, extra)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Dark sample"), "the page did not open")
        // The page is drawn and the toolbar gone.
        Thread.sleep(forTimeInterval: 3)
        return Screen(XCUIScreen.main.screenshot().image)
    }

    /// One screenshot, sampled at fractions of its size.
    private struct Screen {
        let image: CGImage?

        init(_ image: UIImage) { self.image = image.cgImage }

        func colour(_ at: CGPoint) -> (red: Double, green: Double, blue: Double) {
            guard let cg = image else { return (0, 0, 0) }
            var pixel = [UInt8](repeating: 0, count: 4)
            let space = CGColorSpaceCreateDeviceRGB()
            pixel.withUnsafeMutableBytes { bytes in
                guard
                    let context = CGContext(
                        data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return }
                let (width, height) = (Double(cg.width), Double(cg.height))
                context.draw(
                    cg, in: CGRect(x: -at.x * width, y: -((1 - at.y) * height - 1), width: width, height: height))
            }
            return (Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
        }

        func brightness(_ at: CGPoint) -> Double {
            let c = colour(at)
            return 0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue
        }

        /// The picture's own colour, `#ffe18c`, give or take the screenshot's rounding.
        func isPaleYellow(_ at: CGPoint) -> Bool {
            let c = colour(at)
            return abs(c.red - 1) < 0.08 && abs(c.green - 0.88) < 0.08 && abs(c.blue - 0.55) < 0.1
        }
    }

    /// `/<name>/state`: what the page reported, oldest first.
    private func reports(_ name: String, reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/\(name)/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "\(name) state")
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
