//
//  MagnifierUITests.swift
//  BrowserUITests
//
//  The page menu's Magnifier (C6): a lens beside the pointer shows the page at 2×, the pointer
//  moves at half speed, and Select clicks what the lens's middle shows. The `/small-targets` page
//  (docs/test-pages.md, 53) has a row of 14-point buttons 27 points apart across the screen's
//  middle, where the pointer starts, and reports which one a click hit. Click Only's arrows move
//  the pointer by a fixed step (18 points), so three steps reach the next button at half speed and
//  the one after it at full speed. How the lens reads from the sofa is a TV check
//  (docs/device-checklist.md).
//

import XCTest

nonisolated final class MagnifierUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// With the lens on, three arrow steps land on the small button next to the start, not the one
    /// after it, and Select clicks it. The lens sits above that button, not over it. Back closes
    /// the lens and nothing else, and the pointer is back at full speed.
    @MainActor
    func testTheLensHalvesTheStepAndSelectClicksTheTargetAtItsMiddle() {
        let app = launch(arguments: ["-settings.pointerMode", "clicksOnly"])
        // The pointer starts on t0: the step counts below are from there.
        XCUIRemote.shared.press(.select)
        expectHit("t0", count: 1, "the pointer did not start on the middle button")

        turnMagnifier(app)
        let lens = app.descendants(matching: .any)[Self.lens]
        XCTAssertTrue(lens.waitForExistence(timeout: 5), "the page menu's Magnifier showed no lens")
        step(.right, times: 3)
        XCUIRemote.shared.press(.select)
        expectHit("t1", count: 2, "three half-speed steps did not reach the next button")

        // t1's middle is 27 points right of the screen's middle; the lens shows 75 points above
        // and below it and keeps 24 more away.
        let frame = lens.frame
        let target = CGPoint(x: 960 + 27, y: 540)
        XCTAssertFalse(frame.contains(target), "the lens covers the target: \(frame)")
        XCTAssertLessThanOrEqual(frame.maxY, target.y - 75 - 24 + 1, "the lens is not above the target: \(frame)")
        XCTAssertEqual(frame.midX, target.x, accuracy: 1, "the lens is not centred on the pointer: \(frame)")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitForGone(lens), "Back left the lens on")
        FocusLook.wait(app, "the page after Back closed the lens", timeout: 5) { $0 == Self.surface }
        step(.right, times: 3)
        XCUIRemote.shared.press(.select)
        expectHit("t3", count: 3, "after the lens the pointer did not move at full speed again")
    }

    /// In smart focus the page has no pointer for the lens to follow: Magnifier switches this page
    /// to the pointer and shows the lens. The page menu's row is then on, and turns it off.
    @MainActor
    func testFromSmartFocusTheLensBringsThePointerAndThePageMenuTurnsItOff() {
        let app = launch(arguments: ["-settings.pointerMode", "smartFocus"])
        let surface = app.descendants(matching: .any)[Self.surface]
        turnMagnifier(app)
        let lens = app.descendants(matching: .any)[Self.lens]
        XCTAssertTrue(lens.waitForExistence(timeout: 5), "Magnifier showed no lens in smart focus")
        XCTAssertTrue(
            surface.label.contains("Pointer mode"), "the page did not switch to the pointer: \(surface.label)")

        turnMagnifier(app, expectOn: true)
        XCTAssertTrue(waitForGone(lens), "the page menu's Magnifier did not turn the lens off")
    }

    // MARK: Helpers

    private static let surface = "browser.surface"
    private static let lens = "browser.magnifier"

    @MainActor
    private func launch(arguments: [String]) -> XCUIApplication {
        XCTAssertNotNil(
            KeysPage.state(reset: true),
            "No test server answers at \(KeysPage.server); start scripts/test-server.py (docs/testing.md)")
        let app = XCUIApplication()
        // At the 175% default page zoom, as a viewer has it.
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"]
            + ["-settings.snapToLinks", "NO"]
            + ["-WBOpenURL", KeysPage.server + "/small-targets"] + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        FocusLook.wait(app, "the page after launch", timeout: 10) { $0 == Self.surface }
        XCTAssertNotNil(waitForHit { $0["hit"] != nil }, "the small targets page did not load")
        XCTAssertTrue(waitForDrawnPage(), "the small targets page never showed on screen")
        return app
    }

    /// Waits until the page is on screen. Its script reports as it is parsed, before WebKit has
    /// drawn the page: until then the web view's scroll view keeps the empty view's scale (1), so
    /// a Select maps the pointer to the page at that scale, 960 where the drawn page has t0 at 548
    /// (2026-12-18: three runs in three missed, the gap reaching a second while the app converted
    /// block lists; docs/bugs/2026-12-18-first-page-parsed-at-100.md). WebKit sets the scale and
    /// shows the page in one step, so t2's red on screen means a Select now lands where the page
    /// shows. The buttons are sized in screen points, so t2's middle is 54 points right of the
    /// screen's middle at any zoom, clear of the pointer on t0.
    private func waitForDrawnPage() -> Bool {
        let deadline = Date().addingTimeInterval(10)
        repeat {
            let shot = XCUIScreen.main.screenshot().image
            if let image = shot.cgImage {
                let scale = CGFloat(image.width) / 1920
                let (r, g, b) = Self.color(of: image, at: CGPoint(x: (960 + 54) * scale, y: 540 * scale))
                if r > 150, g < 100, b < 100 { return true }
            }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        return false
    }

    /// One pixel of `image`, 0 to 255 each.
    private static func color(of image: CGImage, at point: CGPoint) -> (Int, Int, Int) {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard
            let context = CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return (0, 0, 0) }
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        // The context's origin is at the bottom left: the pixel at `point` lands on its one pixel.
        context.draw(image, in: CGRect(x: -point.x, y: point.y - height + 1, width: width, height: height))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }

    /// The page menu's Magnifier. `expectOn`: the row says the lens is on before the press.
    @MainActor
    private func turnMagnifier(_ app: XCUIApplication, expectOn: Bool = false) {
        ToolbarPath.raise(app)
        choose(app, "toolbar.pageMenu")
        let row = app.descendants(matching: .any)["page.magnifier"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the page menu has no Magnifier")
        XCTAssertEqual(row.isSelected, expectOn, "Magnifier's row does not say whether the lens is on")
        choose(app, "page.magnifier")
        FocusLook.wait(app, "the page after Magnifier", timeout: 5) { $0 == Self.surface }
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

    /// Single presses, apart, so none arrives as a hold that glides on.
    @MainActor
    private func step(_ button: XCUIRemote.Button, times: Int) {
        for _ in 0..<times {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.4)
        }
    }

    private func expectHit(_ id: String, count: Int, _ message: String) {
        let seen = waitForHit { Int($0["n"] ?? "") == count }
        XCTAssertEqual(seen?["hit"], id, "\(message): \(seen ?? hitState())")
    }

    private func hitState() -> [String: String] {
        (KeysPage.state()?["small-targets"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
    }

    private func waitForHit(timeout: TimeInterval = 10, _ accepts: ([String: String]) -> Bool) -> [String: String]? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let current = hitState()
            if accepts(current) { return current }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        return nil
    }

    @MainActor
    private func waitForGone(_ element: XCUIElement) -> Bool {
        XCTWaiter().wait(
            for: [PredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)],
            timeout: 5) == .completed
    }
}
