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
//  player or an alert covers it. Visit This Website Anyway (C24) adds its own tests: two presses
//  open the page, for that host only, never in a private tab, and not after a relaunch.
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
        // Playing means its time moved: a report can say playing at 0.0 s while the video starts,
        // and on a busy Mac the first one did (docs/bugs/2026-11-22-player-watchdog-page-stops-reporting.md).
        let playing = try XCTUnwrap(
            waitForWatchdog { !$0.paused && $0.t > 0 }, "the page's video does not play\n\(watchdogTimeline())")

        // The toolbar's Play Video: a held Play/Pause over playing media raises the toolbar instead.
        ToolbarPath.raise(app)
        let offer = app.buttons["toolbar.pageOffer"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "no Play Video in the toolbar")
        moveFocus(app, to: offer)
        let pressed = Date().timeIntervalSince1970
        XCUIRemote.shared.press(.select)
        expectFocus(app, notOn: Self.surface, "the native player", timeout: 10)
        let focusLeft = Date().timeIntervalSince1970 - pressed
        // The watchdog tries 300 ms after the pause and the page reports how it went at once. Soon
        // after the player takes the browser's view out of its window, WebKit suspends the page,
        // which then runs, and reports, only when something wakes it: so the test waits for the
        // page's report of its try, and judges every report the page made, by its own clock, while
        // the player was up. It used to ask for a report under 3 s old, twice, and on a busy Mac
        // the page had been suspended by then (docs/bugs/2026-11-22-player-watchdog-page-stops-reporting.md).
        let tries = playing.blocked + playing.restarts
        let tried = waitForWatchdogLog { $0.sent >= pressed && $0.blocked + $0.restarts > tries }
        let menu = Date().timeIntervalSince1970
        pressMenu(app, until: [Self.surface])
        // After the player: the page runs again, and a report it made under the player but could not
        // send until now has arrived too.
        let handedBack = waitForWatchdog { $0.t > (tried?.t ?? playing.t) + 1 && $0.sent > menu }
        let timeline = watchdogTimeline(since: pressed)
        // Pass or fail, what the page did under the player, for runs under load to be compared.
        let header = String(format: "focus left the page %.1f s after Select", focusLeft)
        print("WB-WATCHDOG-BEGIN \(header)\n\(timeline)\nWB-WATCHDOG-END")
        let underPlayer = (watchdogLog() ?? []).filter { $0.n > playing.n && $0.sent >= pressed && $0.sent < menu }
        let paused = try XCTUnwrap(
            underPlayer.firstIndex(where: \.paused), "the page reported no pause under the native player\n\(timeline)")
        let afterPause = underPlayer[paused...]
        for report in afterPause {
            XCTAssertTrue(
                report.paused && report.restarts == playing.restarts,
                "the page's video plays under the native player (watchdog restarts: \(report.restarts))\n\(timeline)")
            XCTAssertEqual(
                report.t, afterPause.first!.t, accuracy: 0.05,
                "the page's video moved under the native player\n\(timeline)")
        }
        // The watchdog tried and was refused: without its try the reports prove nothing.
        XCTAssertTrue(
            afterPause.contains { $0.blocked > playing.blocked },
            "the page reported no try of its watchdog before the player closed (WebKit suspends a page under "
                + "the player; the try comes 300 ms after the pause, before that)\n\(timeline)")
        XCTAssertNotNil(handedBack, "the page's video is not where the native player stopped\n\(timeline)")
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
        // Go Back and Show Details (Visit This Website Anyway is one screen further). Go Back has
        // the focus, so a careless Select leaves the page unopened.
        let labels = Set(alert.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty })
        XCTAssertEqual(labels, ["Go Back", "Show Details"], "Go Back and Show Details, nothing that opens the page")
        XCTAssertTrue(waitForFocus(app, on: "Go Back"), "Go Back does not have the focus")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "Go Back did not close the screen")
        XCTAssertFalse(app.alerts["Visit This Website Anyway?"].exists, "Select went past Go Back")
        expectFocus(app, notOn: Self.surface, "the start page after Go Back")
        XCTAssertNil(certificateVisit(), "the page opened without Visit This Website Anyway")
    }

    // MARK: Visit This Website Anyway (C24)

    /// A home-network device with a certificate of its own opens after Show Details and Visit
    /// This Website Anyway: the page and a request to its own origin load over https, and the
    /// toolbar calls the page not secure. After a relaunch the same address fails again: the
    /// exception was never written down.
    @MainActor
    func testVisitAnywayOpensThePageUntilTheAppCloses() throws {
        let https = try XCTUnwrap(httpsServer, "no HTTPS address for \(server)")
        let url = try XCTUnwrap(URL(string: https))
        resetState()
        let app = launch(page: nil, opening: https + "/cert-visit")
        visitAnyway(app)
        let report = try XCTUnwrap(waitForCertificateVisit(), "the page did not open after Visit This Website Anyway")
        XCTAssertEqual(report["scheme"], "https")
        XCTAssertEqual(report["host"], "\(url.host ?? ""):\(url.port ?? 0)")
        XCTAssertEqual(report["fetch"], "1", "the page's own request to its origin did not pass")
        ToolbarPath.raise(app)
        let address = app.buttons["toolbar.address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5), "no toolbar address")
        XCTAssertTrue(address.label.hasSuffix("Not Secure"), "the toolbar calls the page secure: \(address.label)")

        app.terminate()
        resetState()
        let again = launch(page: nil, opening: https + "/cert-visit")
        XCTAssertTrue(again.alerts.firstMatch.waitForExistence(timeout: 15), "the relaunched app kept the exception")
        XCTAssertNil(certificateVisit(), "the page opened after a relaunch without asking")
    }

    /// The exception holds for the one host: the same server and certificate under another name
    /// (localhost for 127.0.0.1) still fails its check and asks again.
    @MainActor
    func testVisitAnywayCoversOnlyThatHost() throws {
        let https = try XCTUnwrap(httpsServer, "no HTTPS address for \(server)")
        let url = try XCTUnwrap(URL(string: https))
        let other = "https://localhost:\(url.port ?? 0)/cert-visit"
        XCTAssertNotEqual(url.host, "localhost", "the test server must be named by another host than localhost")
        resetState()
        let app = launch(page: nil, opening: https + "/cert-visit?next=" + other)
        visitAnyway(app)
        let report = try XCTUnwrap(waitForCertificateVisit(), "the first host did not open")
        XCTAssertEqual(report["host"], "\(url.host ?? ""):\(url.port ?? 0)")
        let alert = app.alerts["This Connection Is Not Secure"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 15), "localhost opened on 127.0.0.1's exception")
        let texts = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: "\n")
        XCTAssertTrue(texts.contains("localhost"), "the second screen does not name localhost:\n\(texts)")
        XCTAssertEqual(certificateVisit()?["host"], report["host"], "localhost's page reported")
    }

    /// Clear History & Website Data ends the exception at once: the page that opened itself again
    /// every two seconds under it stops, because its next load fails the check again, even over
    /// a connection WebKit may still hold open.
    @MainActor
    func testClearHistoryAndWebsiteDataEndsTheException() throws {
        let https = try XCTUnwrap(httpsServer, "no HTTPS address for \(server)")
        resetState()
        let app = launch(page: nil, opening: https + "/cert-visit?again=1")
        visitAnyway(app)
        XCTAssertNotNil(
            waitForCertificateVisit { (Int($0["n"] ?? "") ?? 0) >= 1 },
            "the page did not open itself again under the exception")
        ToolbarPath.openSettings(app)
        let privacy = NSPredicate(format: "hasFocus == true AND (label == 'Privacy' OR label BEGINSWITH 'Privacy,')")
        XCTAssertTrue(press(.down, app, until: privacy, presses: 14), "Settings has no Privacy page")
        XCUIRemote.shared.press(.select)
        let clear = NSPredicate(
            format:
                "hasFocus == true AND (identifier == 'settings.clearAll.destructive' OR label == 'Clear History & Website Data')"
        )
        if !press(.down, app, until: clear, presses: 40) {
            print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
        }
        XCTAssertTrue(
            app.descendants(matching: .any).matching(clear).firstMatch.exists,
            "Privacy has no Clear History & Website Data")
        XCUIRemote.shared.press(.select)
        let confirm = app.alerts.firstMatch
        if !app.alerts.buttons["Clear"].firstMatch.waitForExistence(timeout: 5) {
            print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
        }
        XCTAssertTrue(app.alerts.buttons["Clear"].firstMatch.exists, "Clear History & Website Data asked nothing")
        pressAlertButton(app, "Clear")
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5), "the question stayed")
        // One load may already be on its way when the clear lands.
        Thread.sleep(forTimeInterval: 3)
        let cleared = Int(certificateVisit()?["n"] ?? "") ?? 0
        Thread.sleep(forTimeInterval: 8)
        let later = Int(certificateVisit()?["n"] ?? "") ?? 0
        XCTAssertLessThanOrEqual(
            later - cleared, 1, "the page kept opening after the exception ended (n \(cleared) to \(later))")
    }

    /// A private tab never offers Visit This Website Anyway: Go Back only.
    @MainActor
    func testPrivateTabOffersNoVisitAnyway() throws {
        let https = try XCTUnwrap(httpsServer, "no HTTPS address for \(server)")
        resetState()
        let app = launch(page: nil, opening: https + "/cert-visit", arguments: ["-WBTestPrivate", "YES"])
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 15), "no certificate error screen in the private tab")
        let labels = Set(alert.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty })
        XCTAssertEqual(labels, ["Go Back"], "a private tab offers a way to open the page anyway")
        XCTAssertTrue(waitForFocus(app, on: "Go Back"), "Go Back does not have the focus")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "Go Back did not close the screen")
        XCTAssertNil(certificateVisit(), "the private tab opened the page")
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
        // the default since stage 6c, has its own tests (SmartFocusTests).
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.pointerMode", "pointer",
            ]
            + PhoneClient.portArguments + arguments
        // TEST_RUNNER_WB_LAUNCH_ARGS adds arguments (space-separated), as in FocusTransitions:
        // `-WBScriptMediaPause YES` turns the media suspension off, and the watchdog test must fail.
        let extra = ProcessInfo.processInfo.environment["WB_LAUNCH_ARGS"] ?? ""
        app.launchArguments += extra.split(separator: " ").map(String.init)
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
            XCUIRemote.shared.press(FocusLook.focused(app)?.label == "Cancel" ? .right : .down)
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

    /// Show Details on the certificate screen, then Visit This Website Anyway on the next. Go
    /// Back has the focus on both, so each takes a move before Select.
    @MainActor
    private func visitAnyway(_ app: XCUIApplication) {
        let first = app.alerts["This Connection Is Not Secure"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15), "no certificate error screen")
        XCTAssertTrue(waitForFocus(app, on: "Go Back"), "Go Back does not have the focus")
        pressAlertButton(app, "Show Details")
        let second = app.alerts["Visit This Website Anyway?"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5), "Show Details did not lead to the confirmation")
        XCTAssertTrue(waitForFocus(app, on: "Go Back"), "Go Back does not have the focus")
        pressAlertButton(app, "Visit This Website Anyway")
    }

    /// Up to `timeout` seconds for the focused element's label to be `label`. XCUITest reports an
    /// alert's buttons twice, and only one copy says it has focus, so the label is what counts.
    @MainActor
    private func waitForFocus(_ app: XCUIApplication, on label: String, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if FocusLook.focused(app)?.label == label { return true }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        return false
    }

    /// Moves focus to the alert button labelled `label` and presses it. Two buttons sit side by
    /// side (Go Back on the left), more stack; the move follows the frames.
    @MainActor
    private func pressAlertButton(_ app: XCUIApplication, _ label: String) {
        let target = app.alerts.buttons[label].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "no \(label) in the alert")
        for _ in 0..<6 {
            guard let from = FocusLook.focused(app), from.label != label else { break }
            let dx = target.frame.midX - from.frame.midX
            let dy = target.frame.midY - from.frame.midY
            XCUIRemote.shared.press(abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up))
            Thread.sleep(forTimeInterval: 0.4)
        }
        if FocusLook.focused(app)?.label != label { print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END") }
        XCTAssertEqual(FocusLook.focused(app)?.label, label, "could not move focus to \(label)")
        XCUIRemote.shared.press(.select)
    }

    /// Presses `button` until an element matching `predicate` exists, at most `presses` times.
    @MainActor
    private func press(_ button: XCUIRemote.Button, _ app: XCUIApplication, until predicate: NSPredicate, presses: Int)
        -> Bool
    {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        for _ in 0..<presses {
            if match.exists { return true }
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.4)
        }
        return match.exists
    }

    /// What `/cert-visit` reported, or nil.
    private func certificateVisit() -> [String: String]? {
        (state()?["cert-visit"] as? [String: Any])?.compactMapValues { $0 as? String }
    }

    private func waitForCertificateVisit(
        timeout: TimeInterval = 15, _ accepts: ([String: String]) -> Bool = { _ in true }
    ) -> [String: String]? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let report = certificateVisit(), accepts(report) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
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

    /// One report of the `/watchdog` page (scripts/test-server.py).
    nonisolated private struct Watchdog {
        var paused: Bool
        var t: Double
        var restarts: Int
        var blocked: Int
        /// The report's number, counted by the page.
        var n: Int
        /// The page's clock when it sent the report, and the server's when it came, in seconds.
        var sent: Double
        var at: Double
        var visibility: String
        /// What made the page report at once (`pause`, `blocked`, `restarted`, `visibility`), or "".
        var event: String

        init(_ report: [String: Any]) {
            let field = { (name: String) in report[name] as? String ?? "" }
            paused = field("paused") == "true"
            t = Double(field("t")) ?? -1
            restarts = Int(field("restarts")) ?? 0
            blocked = Int(field("blocked")) ?? 0
            n = Int(field("n")) ?? 0
            sent = (Double(field("pt")) ?? 0) / 1000
            at = report["at"] as? Double ?? 0
            visibility = field("vis")
            event = field("ev")
        }
    }

    /// The watchdog page's latest report, if it is less than 3 s old.
    private func watchdog() -> Watchdog? {
        guard let report = state()?["watchdog"] as? [String: Any], let at = report["at"] as? Double,
            Date().timeIntervalSince1970 - at < 3
        else { return nil }
        return Watchdog(report)
    }

    private func waitForWatchdog(timeout: TimeInterval = 10, _ accepts: (Watchdog) -> Bool) -> Watchdog? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let report = watchdog(), accepts(report) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    /// The page's reports as the server got them, oldest first (its last 120).
    private func watchdogLog() -> [Watchdog]? {
        (state()?["watchdog-log"] as? [[String: Any]])?.map(Watchdog.init)
    }

    /// The first report in the page's log that `accepts` holds for, waiting up to `timeout`.
    @discardableResult
    private func waitForWatchdogLog(timeout: TimeInterval = 10, _ accepts: (Watchdog) -> Bool) -> Watchdog? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let report = watchdogLog()?.first(where: accepts) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    /// What the page reported and when, for a failure: which part stalled, the page (its reports
    /// stop, or say `hidden`), the way to the server (the gap between the page's clock and the
    /// server's grows) or the server (`/test-state` does not answer).
    private func watchdogTimeline(since start: TimeInterval? = nil) -> String {
        let asked = Date()
        let took = { String(format: "%.2f", Date().timeIntervalSince(asked)) }
        guard let log = watchdogLog() else { return "/test-state did not answer within 5 s (asked \(took()) s ago)" }
        let origin = start ?? asked.timeIntervalSince1970
        let shown = log.filter { start == nil || $0.at >= origin - 3 }.suffix(30)
        let lines = shown.map { r in
            String(
                format: "  #%d at %+.2f s, sent %.2f s before, %@ t %.1f, restarts %d, blocked %d, %@ %@", r.n,
                r.at - origin, r.at - r.sent, r.paused ? "paused" : "playing", r.t, r.restarts, r.blocked,
                r.visibility, r.event)
        }
        let last = log.last.map { String(format: "%.2f", asked.timeIntervalSince1970 - $0.at) } ?? "-"
        return "watchdog reports (times from \(start == nil ? "now" : "the Select press"); the last came \(last) s "
            + "before the test asked, /test-state answered in \(took()) s):\n" + lines.joined(separator: "\n")
    }

    // MARK: Focus (as in FocusTransitions)

    @MainActor
    private func moveFocus(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<24 {
            if target.hasFocus { return }
            guard let from = FocusLook.focused(app) else { break }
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
                if let id = FocusLook.focused(app)?.identifier, identifiers.contains(id) { return }
                Thread.sleep(forTimeInterval: 0.25)
            } while Date() < deadline
        }
        expectFocus(app, on: identifiers.first ?? "", "after Menu", timeout: 0.5)
    }

    @MainActor
    private func expectFocus(_ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5) {
        FocusLook.wait(app, what, timeout: timeout) { $0 == identifier }
    }

    @MainActor
    private func expectFocus(_ app: XCUIApplication, notOn excluded: String, _ what: String, timeout: TimeInterval = 5)
    {
        FocusLook.wait(app, what, timeout: timeout) { $0 != excluded }
    }
}
