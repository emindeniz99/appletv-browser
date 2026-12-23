//
//  ProfileCoverTests.swift
//  BrowserUITests
//
//  While a profile is left, its page must not show (docs/bugs/2026-12-23-locked-page-shows-during-a-switch.md):
//  the leave closes the picker first and the tabs last, and between them WebKit reads the session
//  storage and the cookies. `-WBTestSlowSwitch` holds it there. The page is a green nothing else on
//  screen has, so a screenshot tells. In an extension of `ProfileTests`, for its profiles and helpers.
//

import XCTest

extension ProfileTests {
    /// Behind the locked picker, without its PIN, somebody chooses Guest.
    @MainActor
    func testALockedPageStaysHiddenWhileAnotherProfileOpens() {
        // A launch first: the first launch after an install deletes the Keychain items of profiles.
        launch(profile: Self.beta).terminate()
        addTeardownBlock { @MainActor in
            self.launch(profile: Self.beta, arguments: ["-WBProfilePIN", "none"]).terminate()
        }
        let app = launch(
            profile: Self.beta, page: Self.greenPage,
            arguments: ["-WBProfileLockSeconds", "2", "-WBProfilePIN", "1234", "-WBTestSlowSwitch", "2.5"])
        XCTAssertTrue(waitForGreen(), "the green page did not show, so the test proves nothing")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        expectFocus(app, on: "profiles.card.\(Self.beta)", "the locked picker, on the profile's own card", timeout: 10)
        choose(app, "profiles.card.guest")
        expectNoGreenUntilGuest(app)
        app.terminate()
    }

    /// The same from the picker over an unlocked page, which came back under the open sidebar: whoever
    /// chose is the next person already.
    @MainActor
    func testTheOldPageDoesNotComeBackWhileAnotherProfileOpens() {
        let app = launch(profile: Self.alpha, page: Self.greenPage, arguments: ["-WBTestSlowSwitch", "2.5"])
        XCTAssertTrue(waitForGreen(), "the green page did not show, so the test proves nothing")
        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.profile"])
        expectFocus(app, on: "profiles.card.\(Self.alpha)", "the picker, on the open profile")
        choose(app, "profiles.card.guest")
        expectNoGreenUntilGuest(app)
        // The cover took neither focus nor Menu with it.
        ToolbarPath.openSidebar(app)
        app.terminate()
    }

    private static var greenPage: String { "/theme-color?bg=%2300ff00&c=%2300ff00" }

    @MainActor
    private func waitForGreen() -> Bool {
        let deadline = Date().addingTimeInterval(60)
        repeat {
            if Self.hasGreen(XCUIScreen.main.screenshot().image) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return false
    }

    /// Looks at the screen from the choice on until Guest's start page has focus. The hold is 2.5 s, so
    /// several looks fall into it.
    @MainActor
    private func expectNoGreenUntilGuest(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let start = Date()
        var looks = 0
        while Date().timeIntervalSince(start) < 2.2 {
            let screenshot = XCUIScreen.main.screenshot()
            looks += 1
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = "\(String(format: "%.1f", Date().timeIntervalSince(start))) s after the choice"
            attachment.lifetime = .keepAlways
            add(attachment)
            // A share, since a profile's picture in the picker's last frame may be green.
            XCTAssertLessThan(
                Self.greenShare(screenshot.image), 0.1, "the page of the profile being left shows", file: file,
                line: line)
        }
        XCTAssertGreaterThan(looks, 1, "the screen was not looked at during the switch", file: file, line: line)
        expectFocus(app, on: "start.first", "Guest's start page", timeout: 15, file: file, line: line)
    }
}
