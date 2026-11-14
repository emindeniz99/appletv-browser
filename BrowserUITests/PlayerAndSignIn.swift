//
//  PlayerAndSignIn.swift
//  BrowserUITests
//
//  Three bugs from the comparison with other TV browsers: a page's watchdog replaying its video
//  under the native player (docs/bugs/2026-11-08-watchdog-replay-under-player.md), HTTP sign-in and
//  certificate failures with nothing useful on screen
//  (docs/bugs/2026-11-08-http-sign-in-errors.md), and agent access answering "no window" while the
//  native player is full screen (docs/bugs/2026-11-08-agent-no-window.md). Each test reads what the
//  page did from the test server (`/test-state`), because nothing of the page shows while the
//  player or an alert covers it.
//
//  Needs the test server with its self-signed HTTPS port one above the HTTP one:
//  `/usr/bin/python3 scripts/test-server.py --port 8200` (TEST_RUNNER_WB_SERVER overrides the
//  address). Simulator only, like FocusTransitions.
//

import BrowserRemote
import XCTest

nonisolated final class PlayerAndSignIn: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Native player

    /// A page whose player plays its video again whenever it pauses (a watchdog) must not play
    /// under the native player: the page's media is suspended while the player is up, so the
    /// sound is not doubled and the Apple TV does not decode the video twice. When the player
    /// closes, the page's video is at the player's position.
    @MainActor
    func testWatchdogStaysPausedUnderTheNativePlayer() throws {
        resetState()
        let app = launch(page: "/watchdog")
        let playing = try XCTUnwrap(waitForWatchdog { $0.paused == false }, "the page's video does not play")
        XCTAssertGreaterThan(playing.t, 0)

        // The menu's Play Video: a held Play/Pause over playing media opens the menu instead.
        XCUIRemote.shared.press(.playPause)
        let slot = app.buttons["menu.context"].firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 5), "no Play Video in the menu")
        moveFocus(app, to: slot)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(slot.waitForNonExistence(timeout: 5), "the menu did not close for the player")
        expectFocus(app, notOn: Self.surface, "the native player", timeout: 10)
        // The watchdog answers a pause within 300 ms; give it time to have tried.
        Thread.sleep(forTimeInterval: 3)
        let first = try XCTUnwrap(watchdog(), "the page stopped reporting")
        Thread.sleep(forTimeInterval: 2.5)
        let second = try XCTUnwrap(watchdog(), "the page stopped reporting")
        XCTAssertTrue(
            first.paused && second.paused,
            "the page's video plays under the native player (watchdog restarts: \(second.restarts))")
        XCTAssertEqual(first.t, second.t, accuracy: 0.05, "the page's video moved under the native player")

        pressMenu(app, until: [Self.surface])
        let handedBack = waitForWatchdog { $0.t > second.t + 1 }
        XCTAssertNotNil(handedBack, "the page's video is not where the native player stopped")
    }

    /// Agent access reads the screen while the native player is full screen. The player takes the
    /// browser's view out of its window, and the screen read used `browser.view.window`, so it
    /// answered "no window" exactly when an agent needed to see the player
    /// (docs/bugs/2026-11-08-agent-no-window.md).
    @MainActor
    func testAgentReadsTheScreenUnderTheNativePlayer() async throws {
        let phone = RemotePairing.generate()
        let app = launch(
            page: "/video",
            arguments: ["-WBPhoneRemoteSecret", Base64URL.encode(phone.secret), "-WBAgentAccess", "YES"])
        XCUIRemote.shared.press(.playPause, forDuration: 1.2)
        expectFocus(app, notOn: Self.surface, "the native player", timeout: 10)
        try await Task.sleep(for: .seconds(1))
        var client: PhoneClient?
        for _ in 0..<10 where client == nil {
            client = await PhoneClient.connect(phone)
            if client == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        let connected = try XCTUnwrap(client, "the test phone could not connect")
        defer { connected.close() }
        await connected.send(["t": "ui"])
        let answer = await connected.next("ui", timeout: 10)
        let text = try XCTUnwrap(answer?["text"] as? String, "no answer to ui")
        XCTAssertFalse(text.contains("no window"), "agent access lost the window under the player:\n\(text)")
        XCTAssertTrue(text.contains("AVPlayerViewController"), "the screen list does not name the player:\n\(text)")
        pressMenu(app, until: [Self.surface])
    }

    // MARK: Sign-in and certificates

    /// A site behind HTTP Basic authentication asks for a user name and password, and the page
    /// opens with them. Before, WebKit went on without credentials and only the server's 401
    /// text showed.
    @MainActor
    func testBasicSignIn() throws {
        resetState()
        let app = launch(page: "/auth/basic", expectsPage: false)
        signIn(app, user: "wb", password: "test")
        XCTAssertTrue(waitForState("auth-basic", "wb"), "the page did not open signed in")
    }

    /// Digest the same way; a wrong password asks again and says it was not accepted.
    @MainActor
    func testDigestSignInAsksAgainAfterAWrongPassword() throws {
        resetState()
        let app = launch(page: "/auth/digest", expectsPage: false)
        signIn(app, user: "wb", password: "wrong")
        let again = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'not accepted'")).firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10), "a wrong password did not ask again")
        signIn(app, user: "wb", password: "test")
        XCTAssertTrue(waitForState("auth-digest", "wb"), "the page did not open signed in")
    }

    /// A certificate no one trusts stops the load with a screen that says what failed and names
    /// the host, and Go Back returns to where the tab was (the start page here). There is no way
    /// to open the page anyway.
    @MainActor
    func testCertificateErrorNamesTheHost() throws {
        let https = try XCTUnwrap(httpsServer, "no HTTPS address for \(server)")
        let app = launch(page: nil, opening: https + "/find")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 15), "no certificate error screen")
        let host = URL(string: https)?.host ?? ""
        let texts = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: "\n")
        XCTAssertTrue(texts.contains(host), "the screen does not name the host:\n\(texts)")
        XCTAssertTrue(texts.lowercased().contains("not trusted"), "the screen does not say what failed:\n\(texts)")
        // XCUITest counts two buttons in a tvOS alert with one action; what matters is that no
        // label offers anything but Go Back.
        let labels = Set(alert.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty })
        XCTAssertEqual(labels, ["Go Back"], "only Go Back: no way to open the page anyway")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "Go Back did not close the screen")
        expectFocus(app, notOn: Self.surface, "the start page after Go Back")
    }

    // MARK: Helpers

    static let surface = "browser.surface"

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// The test server's self-signed HTTPS port: one above its HTTP port.
    private var httpsServer: String? {
        guard let url = URL(string: server), let host = url.host, let port = url.port else { return nil }
        return "https://\(host):\(port + 1)"
    }

    @MainActor
    private func launch(
        page: String?, opening address: String? = nil, expectsPage: Bool = true, arguments: [String] = []
    ) -> XCUIApplication {
        XCTAssertNotNil(state(), "No test server answers at \(server); start scripts/test-server.py (docs/testing.md)")
        let app = XCUIApplication()
        // These tests aim with the pointer, which starts in the middle of the screen; smart focus,
        // the default since stage 6c, has its own tests (LinkModeTests).
        app.launchArguments =
            ["-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.touchSurface", "movePointer"]
            + PhoneClient.portArguments + arguments
        if let target = address ?? page.map({ server + $0 }) { app.launchArguments += ["-WBOpenURL", target] }
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        if page != nil, expectsPage {
            expectFocus(app, on: Self.surface, "the page after launch", timeout: 10)
            Thread.sleep(forTimeInterval: 1.5)
        }
        return app
    }

    /// Answers the sign-in prompt: selects the user name field and types the name, then the
    /// password, each ended with the keyboard's own Next or Done key, then presses Sign In. Menu
    /// would close the keyboard and drop what was typed (simulator, 2026-11-08). A name filled in from the last try is
    /// deleted first.
    @MainActor
    private func signIn(_ app: XCUIApplication, user: String, password: String) {
        let userField = app.textFields["signIn.user"].firstMatch
        XCTAssertTrue(userField.waitForExistence(timeout: 15), "no sign-in prompt")
        moveFocus(app, to: userField)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + user)
        pressKeyboardKey(app, "next")  // the password's keyboard
        app.typeText(password)
        pressKeyboardKey(app, "done")  // back to the prompt
        let button = app.alerts.buttons["Sign In"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "the prompt did not come back after typing")
        // Down from the fields reaches the buttons' row, Right goes from Cancel to Sign In. The
        // frame-based moveFocus kept pressing Down here.
        for _ in 0..<8 where !button.hasFocus {
            XCUIRemote.shared.press(focusedElement(app).label == "Cancel" ? .right : .down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        if !button.hasFocus { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertTrue(button.hasFocus, "could not move focus to Sign In")
        XCUIRemote.shared.press(.select)
    }

    /// Moves focus down the keyboard to its `label` key (Next, Done) and presses it. XCUITest's
    /// Return did not press them, and only sometimes moved focus there (simulator, 2026-11-08).
    @MainActor
    private func pressKeyboardKey(_ app: XCUIApplication, _ label: String) {
        let key = app.buttons[label].firstMatch
        for _ in 0..<8 where !key.hasFocus {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(key.hasFocus, "the keyboard's \(label) has no focus")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1.5)
    }

    // MARK: Test server state

    /// `/test-state` from the server: what the pages reported and who signed in.
    private func state(reset: Bool = false) -> [String: Any]? {
        guard let url = URL(string: server + "/test-state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "test state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    /// The answer, written on URLSession's queue and read after the wait.
    nonisolated private final class Box: @unchecked Sendable {
        var value: [String: Any]?
    }

    private func resetState() { _ = state(reset: true) }

    private func waitForState(_ key: String, _ value: String, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if state()?[key] as? String == value { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return false
    }

    nonisolated private struct Watchdog {
        var paused: Bool
        var t: Double
        var restarts: Int
    }

    /// The watchdog page's latest report, if it is less than 3 s old.
    private func watchdog() -> Watchdog? {
        guard let report = state()?["watchdog"] as? [String: Any],
            let at = report["at"] as? Double, Date().timeIntervalSince1970 - at < 3
        else { return nil }
        return Watchdog(
            paused: report["paused"] as? String == "true", t: Double(report["t"] as? String ?? "") ?? -1,
            restarts: Int(report["restarts"] as? String ?? "") ?? 0)
    }

    private func waitForWatchdog(timeout: TimeInterval = 10, _ accepts: (Watchdog) -> Bool) -> Watchdog? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let report = watchdog(), accepts(report) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    // MARK: Focus (as in FocusTransitions)

    @MainActor
    private func focusedElement(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    @MainActor
    private func moveFocus(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<24 {
            if target.hasFocus { return }
            let from = focusedElement(app)
            guard from.exists else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(target.identifier) \(target.label)")
    }

    /// Presses Menu, at most six times, until one of `identifiers` holds focus (the native
    /// player may first hide its controls).
    @MainActor
    private func pressMenu(_ app: XCUIApplication, until identifiers: Set<String>) {
        for _ in 0..<6 {
            XCUIRemote.shared.press(.menu)
            let deadline = Date().addingTimeInterval(3)
            repeat {
                let focused = focusedElement(app)
                if focused.exists, identifiers.contains(focused.identifier) { return }
                Thread.sleep(forTimeInterval: 0.25)
            } while Date() < deadline
        }
        expectFocus(app, on: identifiers.first ?? "", "after Menu", timeout: 0.5)
    }

    @MainActor
    private func expectFocus(_ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5) {
        waitForFocus(app, what, timeout: timeout) { $0 == identifier }
    }

    @MainActor
    private func expectFocus(_ app: XCUIApplication, notOn excluded: String, _ what: String, timeout: TimeInterval = 5)
    {
        waitForFocus(app, what, timeout: timeout) { $0 != excluded }
    }

    @MainActor
    private func waitForFocus(_ app: XCUIApplication, _ what: String, timeout: TimeInterval, accepts: (String) -> Bool)
    {
        let deadline = Date().addingTimeInterval(timeout)
        var seen = "nothing"
        repeat {
            let element = focusedElement(app)
            if element.exists {
                seen = "\(element.identifier)|\(element.label)"
                if accepts(element.identifier) { return }
            }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
        XCTFail("Focus is wrong on \(what): \(seen) holds it")
    }
}
