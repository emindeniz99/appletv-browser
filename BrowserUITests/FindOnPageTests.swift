//
//  FindOnPageTests.swift
//  BrowserUITests
//
//  Find on Page closing: however and whenever the bar goes, WebKit's overlay goes with it. A search
//  of a large page can still wait for its answer then, and the answer used to put the overlay back
//  over a page with no find bar (docs/bugs/2026-12-23-find-closed-during-a-search-dims-the-page.md).
//  `/find-busy` keeps its main thread busy for as long as the test asks, so the search waits. No
//  element tells of the overlay, so these read the page's brightness from the screen.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import BrowserRemote
import XCTest

nonisolated final class FindOnPageTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testABarClosedDuringASearchLeavesThePageAsItWas() {
        let app = launch()
        XCTAssertGreaterThan(brightness("before"), 235, "the page is not white where the test looks")
        // Find on This Page in the search screen opens the bar and searches at once, with no keyboard
        // over the bar. From here on only presses and the server: XCUI reads nothing of the app while
        // its page is busy, and waits.
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.select)
        let typing = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        XCTAssertTrue(typing.waitForExistence(timeout: 5), "the search screen did not open")
        typing.typeText("lighthouse")
        let row = app.descendants(matching: .any)["search.find"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no Find on This Page")
        for _ in 0..<12 where !row.hasFocus {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(row.hasFocus, "could not move focus to Find on This Page")
        ask("go?for=9")
        XCTAssertTrue(waitForReport("busy"), "the page did not get busy")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 3)
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1)
        // The search is still waiting: else this proves nothing.
        XCTAssertFalse(reports().contains("free"), "the page got free before the bar closed")
        XCTAssertTrue(waitForReport("free"), "the page did not get free")
        XCTAssertTrue(app.textFields.firstMatch.waitForNonExistence(timeout: 3), "Menu did not close the find bar")
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertGreaterThan(brightness("after the late answer"), 235, "the page is dimmed with no find bar")

        // The same search with the bar open does dim the page, and Menu takes that off.
        openFind(app)
        search(app)
        XCTAssertLessThan(brightness("found"), 235, "the overlay does not dim the page, so no overlay was tested")
        close(app)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertGreaterThan(brightness("closed"), 235, "Menu left the overlay")
    }

    /// The phone's Back closes the bar from outside it.
    @MainActor
    func testThePhonesBackTakesTheOverlayOff() async throws {
        let pairing = RemotePairing.generate()
        let app = launch(["-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)])
        openFind(app)
        search(app)
        XCTAssertLessThan(brightness("found"), 235, "the overlay does not dim the page")
        var connected: PhoneClient?
        for _ in 0..<20 where connected == nil {
            connected = await PhoneClient.connect(pairing)
            if connected == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        let phone = try XCTUnwrap(connected, "no phone could connect")
        await phone.send(["t": "btn", "b": "back"])
        XCTAssertTrue(app.textFields.firstMatch.waitForNonExistence(timeout: 5), "the phone's Back left the bar open")
        phone.close()
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertGreaterThan(brightness("after the phone's Back"), 235, "the overlay stayed")
        XCTAssertFalse(app.descendants(matching: .any)["find.match"].firstMatch.exists, "the ring stayed")
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // The last test's page would otherwise report once more after the reset.
        app.terminate()
        ask("state?reset=1")
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.darkPages", "off",
                "-AppleLanguages", "(en)", "-WBOpenURL", KeysPage.server + "/find-busy",
            ] + PhoneClient.portArguments + extra
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        XCTAssertTrue(waitForReport("ready"), "the page did not open; is the test server up (docs/testing.md)?")
        Thread.sleep(forTimeInterval: 1)
        return app
    }

    /// The find bar with its keyboard, from the page menu.
    @MainActor
    private func openFind(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        choose(app, "toolbar.pageMenu")
        choose(app, "page.find")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Find on Page has no field")
        XCTAssertTrue(ToolbarPath.waitForFocus(on: field, timeout: 5), "the find bar did not focus its field")
        // Select opens the keyboard; a Select that came while the bar was still settling is lost.
        for _ in 0..<3 where !app.keyboards.firstMatch.exists {
            XCUIRemote.shared.press(.select)
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        }
    }

    /// Finds the page's two words, with nothing left over the page but the bar.
    @MainActor
    private func search(_ app: XCUIApplication) {
        app.typeText("lighthouse\n")
        XCTAssertTrue(app.staticTexts["1 of 2"].waitForExistence(timeout: 10), "the words were not found")
        // The keyboard covers the whole screen, and can stay after the search: Menu closes it.
        if app.keyboards.firstMatch.exists {
            XCUIRemote.shared.press(.menu)
            _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)
        }
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Menu until the bar is gone: the first press may only close the keyboard.
    @MainActor
    private func close(_ app: XCUIApplication) {
        let field = app.textFields.firstMatch
        for _ in 0..<3 where field.exists {
            XCUIRemote.shared.press(.menu)
            _ = field.waitForNonExistence(timeout: 1.5)
        }
        XCTAssertFalse(field.exists, "Menu did not close the find bar")
    }

    /// Moves focus to the element named `identifier` and presses Select on it.
    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen")
        for _ in 0..<24 where !target.hasFocus {
            guard let from = FocusLook.focused(app)?.frame else { break }
            let to = target.frame
            let button: XCUIRemote.Button =
                to.minY >= from.maxY - 4 ? .down : to.maxY <= from.minY + 4 ? .up : to.midX > from.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(identifier)")
        XCUIRemote.shared.press(.select)
    }

    /// How bright the page is in its empty lower middle, clear of the toolbar, the text and the find
    /// bar: 255 for its white, less under the overlay.
    @MainActor
    private func brightness(_ name: String) -> UInt8 {
        let image = XCUIScreen.main.screenshot().image
        let shot = XCTAttachment(image: image)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        return ScreenLook.brightest(in: CGRect(x: 900, y: 560, width: 120, height: 120), of: image)
    }

    @discardableResult
    private func ask(_ path: String) -> Data? {
        guard let url = URL(string: KeysPage.server + "/find-busy/" + path) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// What the page reported, oldest first.
    private func reports() -> [String] {
        let list = ask("state").flatMap { try? JSONDecoder().decode([[String: String]].self, from: $0) } ?? []
        return list.compactMap { $0["state"] }
    }

    private func waitForReport(_ state: String, timeout: TimeInterval = 20) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if reports().contains(state) { return true }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        return false
    }
}
