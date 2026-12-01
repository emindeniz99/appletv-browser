//
//  ClosedPagesTests.swift
//  BrowserUITests
//
//  A page whose tab closes, and every page of a profile left for another, goes quiet at once and
//  leaves no web view behind (docs/bugs/2026-12-01-profile-switch-old-audio.md). The owner heard
//  the old profile's sound for a moment after a switch: the switch closed the picker before it
//  waited for its saves, the picker's suspension lifted, and the removed web views played on
//  until something let go of them. A private tab's page included, so the next person heard the
//  previous person's audio.
//
//  The page (`/audio?report=<id>`) reports each play and pause event and its position every
//  quarter second to the test server's `/test-state`, so a test sees any sound after the moment
//  it should have stopped. The app's diagnostics log says how many of the closed pages' web views
//  are still in memory two seconds later.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import BrowserRemote
import XCTest

nonisolated final class ClosedPagesTests: XCTestCase {
    /// The test profile a switch goes to (ProfileTests' alpha, made by `-WBProfile`).
    static let alpha = "aaaaaaa1"
    static let surface = "browser.surface"
    /// A report up to this long after the command may have been on its way before it.
    static let grace = 0.75

    override func setUp() {
        // The sound and the log are separate findings; a run reports both.
        continueAfterFailure = true
    }

    /// The picker over a page suspends its media; once a card is chosen the page must stay silent.
    /// On main at b3c1e97c the switch closed the picker before its saves, the next frame lifted the
    /// picker's suspension, and the old page played. The page asks to play only once the picker is
    /// up (`start`): a Play/Pause press over playing page media goes to the media, not to the
    /// toolbar, so the sidebar could not be reached while it played.
    @MainActor
    func testPickerSwitchSilencesTheOldProfile() throws {
        // Makes sure the alpha profile exists, and the app's container with it.
        launch(profile: Self.alpha).terminate()
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        clearLog(in: container)
        let id = "picker\(Int.random(in: 1000...9999))"
        let app = launch(profile: "default", page: "/audio?report=\(id)&start=20")
        guard expectAudio(id, "ready", "the page's load") != nil else { return }

        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.profile"])
        FocusLook.wait(app, "the picker", timeout: 5) { $0 == "profiles.card.default" }
        // Under the picker the page's play() is held: its last report is `try`, and no sound follows.
        guard let quiet = expectHeld(id, "the page under the picker") else { return }

        // The resume can last less than a second, too short for the page's report to leave it
        // before the page goes; the app's own log records WebKit's state ("Page media playing …
        // (WebKit: playing)") as it changes.
        let before = logText(in: container).count
        choose(app, "profiles.card.\(Self.alpha)")
        FocusLook.wait(app, "the alpha profile's first screen", timeout: 15) {
            ["start.first", Self.surface].contains($0)
        }
        XCTAssertTrue(waitForLog(in: container, containing: "Switched to profile"), "no switch in the log")
        Thread.sleep(forTimeInterval: 4)
        let last = audioReport()
        XCTAssertEqual(
            last?["at"] as? Double, quiet, "the old profile's page made sound after the switch: \(last ?? [:])")
        let after = logText(in: container).dropFirst(before).split(separator: "\n")
        let played = after.filter { $0.contains("Page media playing") }
        XCTAssertTrue(played.isEmpty, "WebKit played the old profile's page after the card was chosen: \(played)")
        expectReleased(in: container, "Old profile's tabs: ")
        app.terminate()
    }

    /// A switch from the phone: no screen covers the page, and the page plays until the switch. It
    /// must stop at once, a private tab's too (`-WBTestPrivate`: the page opens in a private tab).
    @MainActor
    func testPhoneSwitchSilencesTheOldProfile() async throws {
        launch(profile: Self.alpha).terminate()
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        clearLog(in: container)
        let id = "phone\(Int.random(in: 1000...9999))"
        let pairing = RemotePairing.generate()
        let app = launch(
            profile: "default", page: "/audio?autoplay=1&report=\(id)",
            arguments: ["-WBTestPrivate", "YES", "-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)])
        guard expectAudio(id, "playing", "the private page's sound before the switch") != nil,
            let phone = await connect(pairing)
        else { return }

        let sent = Date().timeIntervalSince1970
        await phone.send(["t": "profile", "id": Self.alpha])
        XCTAssertTrue(waitForLog(in: container, containing: "Switched to profile"), "no switch in the log")
        try await Task.sleep(for: .seconds(4))
        let at = audioReport()?["at"] as? Double ?? 0
        XCTAssertLessThan(
            at, sent + Self.grace,
            "the old profile's private page made sound \(String(format: "%.2f", at - sent)) s after the switch")
        expectReleased(in: container, "Old profile's tabs: ")
        phone.close()
        app.terminate()
    }

    /// Closing a tab whose page plays: the sound stops at once, and the web view goes. The phone's
    /// Close takes the same path as the TV's (`TabManager.close`).
    @MainActor
    func testClosingAPlayingTabSilencesIt() async throws {
        let id = "close\(Int.random(in: 1000...9999))"
        let pairing = RemotePairing.generate()
        let app = launch(
            profile: "default", page: "/audio?autoplay=1&report=\(id)",
            arguments: ["-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)])
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        clearLog(in: container)
        guard expectAudio(id, "playing", "the page's sound before the close") != nil,
            let phone = await connect(pairing)
        else { return }
        guard let tab = await shownTab(phone) else {
            XCTFail("the phone's state names no shown tab")
            return
        }

        let sent = Date().timeIntervalSince1970
        await phone.send(["t": "tab", "op": "close", "id": tab])
        try await Task.sleep(for: .seconds(4))
        let at = audioReport()?["at"] as? Double ?? 0
        XCTAssertLessThan(
            at, sent + Self.grace,
            "the closed tab's page made sound \(String(format: "%.2f", at - sent)) s after the close")
        expectReleased(in: container, "Closed 1 tab: ")
        phone.close()
        app.terminate()
    }

    // MARK: Helpers

    var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    @discardableResult
    func launch(profile: String, page: String? = nil, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            ["-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBProfile", profile]
            + PhoneClient.portArguments + arguments
        if let page { app.launchArguments += ["-WBOpenURL", server + page] }
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// The page's latest report (`/test-state`'s `audio`): `id`, the event `e` (play, pause,
    /// playing), the position `t` and the server's time `at`.
    @MainActor
    func audioReport() -> [String: Any]? {
        guard let url = URL(string: server + "/test-state") else { return nil }
        let done = XCTestExpectation(description: "test state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value?["audio"] as? [String: Any]
    }

    /// Up to 15 s for a report of `event` from the page `id`; its time, or nil after a failure.
    @MainActor
    func expectAudio(_ id: String, _ event: String, _ what: String, line: UInt = #line) -> Double? {
        let deadline = Date().addingTimeInterval(15)
        repeat {
            if let report = audioReport(), report["id"] as? String == id, report["e"] as? String == event,
                let at = report["at"] as? Double
            {
                return at
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        XCTFail("no \(event) report: \(what) (last: \(audioReport() ?? [:]))", line: line)
        return nil
    }

    /// Up to 25 s for the page's held play(): its `try` report, then no sound for 2 s. Its time, or
    /// nil after a failure (the page played: the picker came up too late or did not suspend it).
    @MainActor
    func expectHeld(_ id: String, _ what: String, line: UInt = #line) -> Double? {
        let deadline = Date().addingTimeInterval(25)
        repeat {
            if let report = audioReport(), report["id"] as? String == id, report["e"] as? String != "ready" {
                guard report["e"] as? String == "try", let at = report["at"] as? Double else { break }
                Thread.sleep(forTimeInterval: 2)
                if audioReport()?["at"] as? Double == at { return at }
                break
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        XCTFail("the page made sound or never tried to: \(what) (last: \(audioReport() ?? [:]))", line: line)
        return nil
    }

    /// The phone, once the app's remote answers its secret.
    @MainActor
    func connect(_ pairing: RemotePairing) async -> PhoneClient? {
        for _ in 0..<20 {
            if let phone = await PhoneClient.connect(pairing) { return phone }
            try? await Task.sleep(for: .milliseconds(500))
        }
        XCTFail("the phone could not connect")
        return nil
    }

    /// The shown tab's id, from the phone's next state.
    @MainActor
    func shownTab(_ phone: PhoneClient) async -> String? {
        for _ in 0..<5 {
            guard let state = await phone.next("state", timeout: 3) else { continue }
            let tabs = state["tabs"] as? [[String: Any]] ?? []
            if let shown = tabs.first(where: { $0["active"] as? Bool == true }) { return shown["id"] as? String }
        }
        return nil
    }

    /// The log line that starts with `prefix` says none of the closed pages' web views is still in
    /// memory ("… 0 of 2 web views still in memory …").
    @MainActor
    func expectReleased(in container: URL, _ prefix: String, line: UInt = #line) {
        guard waitForLog(in: container, containing: prefix) else {
            XCTFail("no \"\(prefix)\" line in the diagnostics log", line: line)
            return
        }
        let found = logText(in: container).split(separator: "\n").last { $0.contains(prefix) } ?? ""
        XCTAssertTrue(found.contains(prefix + "0 of "), "a closed page's web view is still in memory: \(found)", line: line)
    }

    @MainActor
    func choose(_ app: XCUIApplication, _ identifier: String) {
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

    // MARK: The app's container and log, as TabPreviewTests reads them

    private func appContainer() -> URL? {
        let bundle = (Bundle(for: Self.self).bundleIdentifier ?? "").replacingOccurrences(of: ".uitests", with: "")
        let applications = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let folders =
            (try? FileManager.default.contentsOfDirectory(at: applications, includingPropertiesForKeys: nil)) ?? []
        return folders.first { folder in
            let metadata = folder.appending(path: ".com.apple.mobile_container_manager.metadata.plist")
            let plist = NSDictionary(contentsOf: metadata)
            return plist?["MCMMetadataIdentifier"] as? String == bundle
        }
    }

    private func logFiles(in container: URL) -> [URL] {
        let folder = container.appending(path: "Library/Caches/Diagnostics")
        return [folder.appending(path: "wb.1.log"), folder.appending(path: "wb.log")]
    }

    private func clearLog(in container: URL) {
        for file in logFiles(in: container) { try? FileManager.default.removeItem(at: file) }
    }

    private func logText(in container: URL) -> String {
        logFiles(in: container).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
    }

    @MainActor
    private func waitForLog(in container: URL, containing text: String) -> Bool {
        let deadline = Date().addingTimeInterval(10)
        repeat {
            if logText(in: container).contains(text) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        print("WB-LOG-BEGIN\n\(logText(in: container))\nWB-LOG-END")
        return false
    }

    /// The answer, written on URLSession's queue and read after the wait.
    nonisolated private final class Box: @unchecked Sendable {
        var value: [String: Any]?
    }
}
