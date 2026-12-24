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
//  Three neighbours: a phone's command that waited for a screen to close while a quick switch ran and
//  ended (docs/bugs/2026-12-23-waiting-phone-command-runs-in-the-left-browser.md), and a profile
//  chosen while it is deleted for good, or after it went to Recently Deleted under its PIN pad
//  (docs/bugs/2026-12-23-profile-opens-while-it-is-deleted.md).
//
//  The same while "Who's browsing?" is up over the page, which is when the profile is about to be left
//  (docs/bugs/2026-12-24-phone-open-closes-the-profile-picker.md).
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

    /// Tab History is open, so New Tab's page waits for it to close, and the switch behind it ends
    /// first. The page then opened in the browser that was left, whose list was empty by then, and
    /// the old profile's saved tabs became that one page. No flag holds the switch here: a quick
    /// one is the point.
    @MainActor
    func testAPageThatWaitedForAScreenReachesNoProfileAfterAQuickSwitch() async throws {
        let mark = "waited\(Int.random(in: 100_000...999_999))"
        let (app, phone) = try await launch([])
        await phone.send(["t": "btn", "b": "history"])
        XCTAssertTrue(
            app.descendants(matching: .any)["tabHistory.summary"].firstMatch.waitForExistence(timeout: 8),
            "Tab History did not open")
        try await Task.sleep(for: .seconds(1))
        await phone.send(["t": "open", "text": server + "/find?mark=\(mark)", "newTab": true])
        await phone.send(["t": "profile", "id": "default"])
        let answers = await notices(phone, for: 5)
        XCTAssertTrue(
            answers.codes.contains("busy"), "the phone was not told that its page did not open: \(answers.codes)")
        let next = await settled(phone, in: "default", mark: mark, from: answers.state)
        XCTAssertEqual(next?.tabs.filter { $0.contains(mark) }, [], "the refused page opened in the next profile")
        phone.close()
        app.terminate()
        try await expectNoTrace(of: mark)
    }

    /// Another Apple TV deleted a profile that is not open, and somebody chooses it while its data
    /// goes (`-WBTestSlowDeletion` holds that open): it must not open, or what is done in it is
    /// written into files nothing ever removes.
    @MainActor
    func testAProfileBeingDeletedForGoodDoesNotOpen() async throws {
        let (first, firstPhone) = try await launch([])
        firstPhone.close()
        first.terminate()

        let pairing = RemotePairing.generate()
        let (app, phone) = try await launch(
            ["-WBTestICloudDelete", Self.old, "-WBTestSlowDeletion", "12"], page: nil, pairing: pairing,
            profile: "default")
        // The app stops listening in the background; the deletion comes with its return.
        phone.close()
        XCUIRemote.shared.press(.home)
        try await Task.sleep(for: .seconds(2))
        app.activate()
        let again = try await connect(pairing)
        await again.send(["t": "profile", "id": Self.old])
        let answers = await notices(again, for: 3)
        XCTAssertTrue(
            answers.codes.contains("profile-gone"), "the phone was not told that the profile is gone: \(answers.codes)")
        // Past the end of the deletion: still the default profile, and nothing left of the other.
        try await Task.sleep(for: .seconds(12))
        let open = await settled(again, in: "default", mark: "none", from: answers.state)
        XCTAssertNotNil(open, "the profile being deleted opened")
        let container = try XCTUnwrap(Self.appContainer(), "the app's data container was not found")
        let folder = container.appending(path: "Library/Caches/Profiles/\(Self.old)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path), "the deleted profile's folder is there")
        again.close()
        app.terminate()
    }

    /// The TV's PIN pad for a profile is up while a phone deletes that profile: it goes to Recently
    /// Deleted with its PIN, so the right PIN is still right, but the profile is not there to open.
    @MainActor
    func testARightPINOpensNoProfileDeletedUnderItsPad() async throws {
        let (first, firstPhone) = try await launch(["-WBProfilePIN", "1234", "-WBPhoneRemoteSessionUnlocked", "YES"])
        firstPhone.close()
        first.terminate()

        let (app, phone) = try await launch([], page: nil, profile: "default")
        await phone.send(["t": "prof", "op": "unlock", "id": Self.old, "pin": "1234"])
        await phone.send(["t": "profile", "id": Self.old])
        XCTAssertTrue(
            app.descendants(matching: .any)["pin.pad"].waitForExistence(timeout: 8), "the TV shows no PIN pad")
        await phone.send(["t": "prof", "op": "delete", "id": Self.old])
        let deleted = await notices(phone, for: 2)
        XCTAssertTrue(deleted.codes.contains("profile-deleted"), "the profile was not deleted: \(deleted.codes)")
        for digit in 1...4 { await phone.send(["t": "pin", "digit": digit]) }
        let answers = await notices(phone, for: 3)
        XCTAssertTrue(
            answers.codes.contains("profile-gone"), "the phone was not told that the profile is gone: \(answers.codes)")
        let open = await settled(phone, in: "default", mark: "none", from: answers.state ?? deleted.state)
        XCTAssertNotNil(open, "a profile in Recently Deleted opened")
        phone.close()
        app.terminate()
    }

    /// "Who's browsing?" is up over the old profile's page. Everything a phone sends that would close it
    /// is refused, so the Select meant for a card chooses that card. It went to a link on the page that
    /// had opened in the picker's place, in the profile being left.
    @MainActor
    func testAPhoneDoesNotCloseThePicker() async throws {
        let mark = "picker\(Int.random(in: 100_000...999_999))"
        let (app, phone) = try await launch([])
        openPicker(app)
        let page = server + "/find?mark=\(mark)"
        let commands: [[String: Any]] = [
            ["t": "open", "text": page], ["t": "open", "text": page, "newTab": true],
            ["t": "open", "share": true, "text": page, "newTab": true], ["t": "tab", "op": "new"],
            ["t": "btn", "b": "home"], ["t": "btn", "b": "history"],
            ["t": "addons", "op": "install", "id": "r1", "url": server + "/addons/phone.user.js"],
        ]
        for command in commands {
            await phone.send(command)
            let answers = await notices(phone, for: 1.5)
            XCTAssertEqual(answers.codes, ["busy"], "the phone's answer to \(command)")
            XCTAssertTrue(picker(app).exists, "\(command) closed the picker")
        }
        choose(app, "default")
        let next = await settled(phone, in: "default", mark: mark)
        XCTAssertEqual(next?.tabs.filter { $0.contains(mark) }, [], "a refused page opened in the next profile")
        phone.close()
        app.terminate()
        try await expectNoTrace(of: mark)
    }

    /// A link from outside (Top Shelf, another app) while the picker is up waits for the choice: the
    /// chosen profile opens it, or this one when Menu closes the picker. The same for Siri's.
    @MainActor
    func testALinkWaitsForThePicker() async throws {
        for (flag, choice) in [
            ("-WBTestSwitchLink", "default"), ("-WBTestSwitchLink", nil), ("-WBTestSiriOnReturn", "default"),
            ("-WBTestSiriOnReturn", nil),
        ] {
            let mark = "link\(Int.random(in: 100_000...999_999))"
            let what = "\(flag), \(choice ?? "Menu")"
            let pairing = RemotePairing.generate()
            let (app, phone) = try await launch([flag, server + "/find?mark=\(mark)"], pairing: pairing)
            openPicker(app)
            // The app stops listening in the background; the link comes with its return.
            phone.close()
            XCUIRemote.shared.press(.home)
            try await Task.sleep(for: .seconds(2))
            app.activate()
            try await Task.sleep(for: .seconds(4))
            XCTAssertTrue(picker(app).exists, "\(what): the link closed the picker")
            if let choice { choose(app, choice) } else { XCUIRemote.shared.press(.menu) }
            let again = try await connect(pairing)
            let next = await settled(again, in: choice ?? Self.old, mark: mark)
            XCTAssertEqual(
                next?.tabs.filter { $0.contains(mark) }.count, 1, "\(what): its tabs: \(next?.tabs ?? [])")
            again.close()
            app.terminate()
            if choice != nil { try await expectNoTrace(of: mark) }
        }
    }

    // MARK: Helpers

    /// "Who's browsing?" over the page, from the sidebar's profile row, focus on the open profile.
    @MainActor
    private func openPicker(_ app: XCUIApplication) {
        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.profile"])
        XCTAssertTrue(ToolbarPath.waitForFocus(on: picker(app), timeout: 8), "the picker did not open")
    }

    /// The old profile's card, which only the picker shows.
    @MainActor
    private func picker(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["profiles.card.\(Self.old)"].firstMatch
    }

    /// Chooses the card of profile `id`, left of the open one's or right of it.
    @MainActor
    private func choose(_ app: XCUIApplication, _ id: String) {
        let card = app.descendants(matching: .any)["profiles.card.\(id)"].firstMatch
        for _ in 0..<8 where !card.hasFocus {
            XCUIRemote.shared.press(card.frame.midX < picker(app).frame.midX ? .left : .right)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(card.hasFocus, "could not move focus to the card of \(id)")
        XCUIRemote.shared.press(.select)
    }

    /// The codes of the notices the phone gets in the next `seconds`, and the TV's last state among what
    /// came, for `settled`: the TV sends a state only when it changes. It reads My Filters meanwhile,
    /// which the TV answers while it changes profiles too: each answer ends a wait, and a wait that
    /// ran out would close the connection.
    @MainActor
    private func notices(_ phone: PhoneClient, for seconds: Double) async -> (codes: [String], state: [String: Any]?) {
        var codes: [String] = []
        var state: [String: Any]?
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            await phone.send(["t": "filters", "op": "get"])
            for message in await phone.messages(through: ["filters"], timeout: 8) {
                if message["t"] as? String == "state" { state = message }
                if message["t"] as? String == "notice", let code = message["code"] as? String { codes.append(code) }
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return (codes, state)
    }

    /// The app's data container in the simulator.
    private static func appContainer() -> URL? {
        let bundle = (Bundle(for: Self.self).bundleIdentifier ?? "").replacingOccurrences(of: ".uitests", with: "")
        let applications = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let folders =
            (try? FileManager.default.contentsOfDirectory(at: applications, includingPropertiesForKeys: nil)) ?? []
        return folders.first { folder in
            let metadata = folder.appending(path: ".com.apple.mobile_container_manager.metadata.plist")
            return NSDictionary(contentsOf: metadata)?["MCMMetadataIdentifier"] as? String == bundle
        }
    }

    /// The old profile, open again with its saved tabs: neither they nor its history hold `mark`.
    @MainActor
    private func expectNoTrace(of mark: String, line: UInt = #line) async throws {
        let (app, phone) = try await launch([], page: nil)
        let old = await settled(phone, in: Self.old, mark: mark)
        XCTAssertEqual(
            old?.tabs.contains { $0.hasSuffix("/find") }, true,
            "the old profile's own tab did not come back, so its tabs prove nothing: \(old?.tabs ?? [])", line: line)
        XCTAssertEqual(old?.tabs.filter { $0.contains(mark) }, [], "the old profile saved the address", line: line)
        XCTAssertEqual(old?.visits, 0, "the old profile's history holds the address", line: line)
        phone.close()
        app.terminate()
    }

    /// `profile` (the old one) open, on `page` when given, and a phone connected to it.
    @MainActor
    private func launch(
        _ arguments: [String], page: String? = "/find", pairing: RemotePairing = .generate(),
        profile: String = SwitchCommandTests.old
    ) async throws -> (XCUIApplication, PhoneClient) {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "YES", "-WBProfile", profile,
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
    /// 20 s pass first. `state` is one the test has read already.
    @MainActor
    private func settled(
        _ phone: PhoneClient, in id: String, mark: String, from state: [String: Any]? = nil
    ) async -> (tabs: [String], visits: Int)? {
        var tabs: [String] = []
        var profile: String?
        var visits = 0
        var end = Date().addingTimeInterval(20)
        func take(_ state: [String: Any]) {
            let named = (state["profile"] as? [String: Any])?["id"] as? String
            if named == id, profile != id { end = Date().addingTimeInterval(3) }
            profile = named
            tabs = (state["tabs"] as? [[String: Any]] ?? []).compactMap { $0["url"] as? String }
        }
        if let state { take(state) }
        while Date() < end {
            // The state comes only when it changes; the read's answer ends each wait. While the TV
            // changes profiles it answers with a notice.
            await phone.send(["t": "lib", "op": "history", "q": mark])
            for message in await phone.messages(through: ["lib", "notice"], timeout: 8) {
                if message["t"] as? String == "lib" { visits = (message["items"] as? [Any])?.count ?? 0 }
                if message["t"] as? String == "state" { take(message) }
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return profile == id ? (tabs, visits) : nil
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }
}
