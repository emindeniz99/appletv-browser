//
//  SwitchCommandTests.swift
//  BrowserUITests
//
//  An address that reaches the TV while one profile is being left for another: it must not go into
//  the old profile, whose saved tabs and history would keep it
//  (docs/bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md). A phone hears that
//  the TV is busy; a link from outside (Top Shelf, Siri, `appletvbrowser://`) opens in the next
//  profile. The leave takes milliseconds, so `-WBTestSlowSwitch` holds it before the old tabs are
//  saved. Deleting the open profile leaves it too: `-WBTestDeleteLink` opens a link one turn of the
//  main queue after the deletion was asked for, where a phone's next message runs as well
//  (ProfileTests does the same for the Delete in Settings).
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import BrowserRemote
import XCTest

nonisolated final class SwitchCommandTests: XCTestCase {
    /// The profile that is left (made by `-WBProfile`).
    static let old = "aaaaaaa1"

    /// Switch and open arrive one right after the other, as from a phone on a slow network.
    @MainActor
    func testPhoneOpenDuringASwitchReachesNoProfile() async throws {
        let mark = "phone\(Int.random(in: 100_000...999_999))"
        let (app, phone) = try await launch(["-WBTestSlowSwitch", "2"])
        await phone.send(["t": "profile", "id": "default"])
        await phone.send(["t": "open", "text": server + "/find?mark=\(mark)", "newTab": true])
        // The TV answers an open only to refuse it; without an answer the read that follows ends the wait.
        await phone.send(["t": "lib", "op": "history", "q": mark])
        let answer = await phone.messages(through: ["notice", "lib"], timeout: 10).last
        XCTAssertEqual(answer?["code"] as? String, "busy", "the phone was not told that its page did not open")
        let next = await settled(phone, in: "default", mark: mark)
        XCTAssertEqual(next?.tabs.filter { $0.contains(mark) }, [], "the refused page opened in the next profile")
        phone.close()
        app.terminate()
        try await expectNoTrace(of: mark)
    }

    /// The same address from outside, during the hold: the next profile opens it, once.
    @MainActor
    func testLinkDuringASwitchOpensInTheNextProfile() async throws {
        let mark = "link\(Int.random(in: 100_000...999_999))"
        let (app, phone) = try await launch([
            "-WBTestSlowSwitch", "2", "-WBTestSwitchLink", server + "/find?mark=\(mark)",
        ])
        await phone.send(["t": "profile", "id": "default"])
        let next = await settled(phone, in: "default", mark: mark)
        XCTAssertEqual(
            next?.tabs.filter { $0.contains(mark) }.count, 1, "the next profile's tabs: \(next?.tabs ?? [])")
        phone.close()
        app.terminate()
        try await expectNoTrace(of: mark)
    }

    /// A phone deletes the open profile and a link comes right behind: the next profile opens it, once,
    /// and the deleted one, whose data Recently Deleted keeps, has no trace of it.
    @MainActor
    func testLinkBehindAPhonesDeleteOpensInTheNextProfile() async throws {
        let mark = "deleted\(Int.random(in: 100_000...999_999))"
        let (app, phone) = try await launch(["-WBTestDeleteLink", server + "/find?mark=\(mark)"])
        await phone.send(["t": "prof", "op": "delete", "id": Self.old])
        let next = await settled(phone, in: "default", mark: mark)
        XCTAssertEqual(
            next?.tabs.filter { $0.contains(mark) }.count, 1, "the next profile's tabs: \(next?.tabs ?? [])")
        phone.close()
        app.terminate()
        // A launch in the deleted profile lists it again under its id, over the data it kept.
        try await expectNoTrace(of: mark)
    }

    /// The same when another Apple TV deleted the open profile and iCloud says so here. It keeps
    /// nothing, so only the link can be lost.
    @MainActor
    func testLinkBehindICloudsDeleteOpensInTheNextProfile() async throws {
        let mark = "cloud\(Int.random(in: 100_000...999_999))"
        let pairing = RemotePairing.generate()
        let (app, phone) = try await launch(
            ["-WBTestDeleteLink", server + "/find?mark=\(mark)", "-WBTestICloudDelete", "YES"], pairing: pairing)
        // The app stops listening in the background; the deletion comes with its return.
        phone.close()
        XCUIRemote.shared.press(.home)
        try await Task.sleep(for: .seconds(2))
        app.activate()
        let again = try await connect(pairing)
        let next = await settled(again, in: "default", mark: mark)
        XCTAssertEqual(
            next?.tabs.filter { $0.contains(mark) }.count, 1, "the next profile's tabs: \(next?.tabs ?? [])")
        again.close()
        app.terminate()
    }

    // MARK: Helpers

    /// The old profile, open again with its saved tabs: neither they nor its history hold `mark`.
    @MainActor
    private func expectNoTrace(of mark: String, line: UInt = #line) async throws {
        let (app, phone) = try await launch([], page: nil)
        let old = await settled(phone, in: Self.old, mark: mark)
        XCTAssertEqual(
            old?.tabs.contains { $0.contains("/find") }, true,
            "the old profile's own tab did not come back, so its tabs prove nothing: \(old?.tabs ?? [])", line: line)
        XCTAssertEqual(old?.tabs.filter { $0.contains(mark) }, [], "the old profile saved the address", line: line)
        XCTAssertEqual(old?.visits, 0, "the old profile's history holds the address", line: line)
        phone.close()
        app.terminate()
    }

    /// The old profile open, on `page` when given, and a phone connected to it.
    @MainActor
    private func launch(
        _ arguments: [String], page: String? = "/find", pairing: RemotePairing = .generate()
    ) async throws -> (XCUIApplication, PhoneClient) {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "YES", "-WBProfile", Self.old,
                "-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret),
            ] + PhoneClient.portArguments + arguments
        if let page { app.launchArguments += ["-WBOpenURL", server + page] }
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let phone = try await connect(pairing)
        if page != nil {
            let open = await settled(phone, in: Self.old, mark: "/find")
            XCTAssertGreaterThan(open?.visits ?? 0, 0, "the old profile's page did not load")
        }
        return (app, phone)
    }

    @MainActor
    private func connect(_ pairing: RemotePairing) async throws -> PhoneClient {
        for _ in 0..<20 {
            if let phone = await PhoneClient.connect(pairing) { return phone }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw NoPhone()
    }

    private struct NoPhone: Error {}

    /// The addresses of profile `id`'s tabs, and how many pages of its history hold `mark`, 3 s
    /// after the phone's state first names that profile, so a page that opens late is seen; nil when
    /// 20 s pass first.
    @MainActor
    private func settled(
        _ phone: PhoneClient, in id: String, mark: String
    ) async -> (tabs: [String], visits: Int)? {
        var tabs: [String] = []
        var profile: String?
        var visits = 0
        var end = Date().addingTimeInterval(20)
        while Date() < end {
            // The state comes only when it changes; the read's answer ends each wait. While the TV
            // changes profiles it answers with a notice.
            await phone.send(["t": "lib", "op": "history", "q": mark])
            for message in await phone.messages(through: ["lib", "notice"], timeout: 8) {
                if message["t"] as? String == "lib" { visits = (message["items"] as? [Any])?.count ?? 0 }
                guard message["t"] as? String == "state" else { continue }
                let named = (message["profile"] as? [String: Any])?["id"] as? String
                if named == id, profile != id { end = Date().addingTimeInterval(3) }
                profile = named
                tabs = (message["tabs"] as? [[String: Any]] ?? []).compactMap { $0["url"] as? String }
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return profile == id ? (tabs, visits) : nil
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }
}
