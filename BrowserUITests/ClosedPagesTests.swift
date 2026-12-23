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
//  What a profile leaves behind once it is left or locked: the files of the app's container
//  Guest's session wrote (`mayChange` lists what it may write), WebKit's shader cache
//  and what the next profile's page can time of it (`/shader-cache?mark=`), and what the
//  simulator's Now Playing still shows, which the test server reads from mediaremoted's log
//  (`--now-playing-sim`, as `mise run ui:only` starts it).
//
//  The start page from Home covers the page without closing it: the page goes quiet there and
//  keeps its document until Back (`/audio?go=<s>`, docs/bugs/2026-12-07-start-page-over-live-page.md).
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import BrowserRemote
import XCTest

nonisolated final class ClosedPagesTests: XCTestCase {
    /// The test profile a switch goes to (ProfileTests' alpha, made by `-WBProfile`).
    static let alpha = "aaaaaaa1"
    /// A test profile with a PIN, for the lock (made by `-WBProfile` and `-WBProfilePIN`).
    static let locked = "c1c1c1c1"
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
        XCTAssertTrue(
            waitForLog(in: container, after: before, containing: "Switched to profile"), "no switch in the log")
        Thread.sleep(forTimeInterval: 4)
        let last = audioReport()
        XCTAssertEqual(
            last?["at"] as? Double, quiet, "the old profile's page made sound after the switch: \(last ?? [:])")
        let after = logText(in: container).dropFirst(before).split(separator: "\n")
        let played = after.filter { $0.contains("Page media playing") }
        XCTAssertTrue(played.isEmpty, "WebKit played the old profile's page after the card was chosen: \(played)")
        expectReleased(in: container, after: before, "Old profile's tabs: ")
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

        let logBefore = logText(in: container).count
        let sent = Date().timeIntervalSince1970
        await phone.send(["t": "profile", "id": Self.alpha])
        XCTAssertTrue(
            waitForLog(in: container, after: logBefore, containing: "Switched to profile"), "no switch in the log")
        try await Task.sleep(for: .seconds(4))
        let at = audioReport()?["at"] as? Double ?? 0
        XCTAssertLessThan(
            at, sent + Self.grace,
            "the old profile's private page made sound \(String(format: "%.2f", at - sent)) s after the switch")
        expectReleased(in: container, after: logBefore, "Old profile's tabs: ")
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

        let logBefore = logText(in: container).count
        let sent = Date().timeIntervalSince1970
        await phone.send(["t": "tab", "op": "close", "id": tab])
        try await Task.sleep(for: .seconds(4))
        let at = audioReport()?["at"] as? Double ?? 0
        XCTAssertLessThan(
            at, sent + Self.grace,
            "the closed tab's page made sound \(String(format: "%.2f", at - sent)) s after the close")
        expectReleased(in: container, after: logBefore, "Closed 1 tab: ")
        phone.close()
        app.terminate()
    }

    // MARK: What a profile leaves behind

    /// Guest compiles a WebGL program and downloads a PDF, then the phone switches to the default
    /// profile and at once asks it for the same program: nothing Guest did may stay in the app's
    /// container, no web view of the next profile may be made before the old GPU process has
    /// ended, and the next profile's page must not find Guest's program in WebKit's shader cache.
    /// On main at 00282b28 the GPU
    /// process, which every profile shares, kept Guest's program: on disk in
    /// `Library/Caches/com.apple.WebKit.GPU`, the mark in its files, and in memory, so the same
    /// program compiled in 28 ms in the default profile against 1614 ms the first time. A page
    /// that times its compiles can tell what the previous person's pages compiled, and a site can
    /// link a Guest visit to the owner's profile (docs/bugs/2026-12-01-profile-switch-old-audio.md).
    @MainActor
    func testGuestLeavesNothingBehindAfterASwitch() async throws {
        // Looked up once the app has run: alone after a fresh install, the test found an old
        // container before the first launch, and with it an empty log and no tmp/PDFs. Then the
        // window opens only once the suites are still: cfprefsd writes a suite's file a while
        // after the app changed it, and in a class run the default profile's keep suite of the
        // test before was written during Guest's session (2026-12-04).
        launch(profile: "guest").terminate()
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        waitForStillPreferences(in: container)
        let started = Date()
        let mark = "guest\(Int.random(in: 100_000...999_999))"
        let pairing = RemotePairing.generate()
        let app = launch(
            profile: "guest", page: "/shader-cache?mark=\(mark)",
            arguments: ["-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)])
        guard let cold = expectShader(mark, count: 1, "Guest's first compile"),
            let phone = await connect(pairing)
        else { return }
        // The probe sees a cache: the same program again, in the same profile, comes from it.
        await phone.send(["t": "open", "text": server + "/shader-cache?mark=\(mark)"])
        guard let again = expectShader(mark, count: 2, "Guest's second compile") else { return }
        XCTAssertLessThan(again, cold / 5, "the shader cache did not serve a program compiled a moment ago")

        // A PDF still on its way at the switch: its file is in tmp/PDFs/ while it downloads.
        await phone.send(["t": "open", "text": server + "/pdf?only=slow.pdf", "newTab": true])
        try await Task.sleep(for: .seconds(4))
        await phone.send(["t": "c"])
        let downloading = waitFor(seconds: 15) { !self.files(in: container.appending(path: "tmp/PDFs")).isEmpty }
        XCTAssertTrue(downloading, "the slow PDF never reached tmp/PDFs: the download did not start")

        let switched = Date()
        let logBefore = logText(in: container).count
        await phone.send(["t": "profile", "id": "default"])
        XCTAssertTrue(
            waitForLog(in: container, after: logBefore, containing: "Switched to profile"), "no switch in the log")
        // At once, while the old GPU process may still be ending: the default profile asks for the
        // same program. Its page must wait for the end (the new browser's engine gate), so the
        // program compiles in a new process with an empty cache. Made sooner, it would be warm and
        // `WebKitRuntime.makeWebView` would log the web view as made too early.
        await phone.send(["t": "open", "text": server + "/shader-cache?mark=\(mark)"])
        if let next = expectShader(mark, count: 3, "the default profile's compile") {
            XCTAssertGreaterThan(
                next, cold / 5,
                "the default profile compiled Guest's program in \(next) ms, against \(cold) ms the first time: "
                    + "it came from Guest's shader cache")
        }
        let log = String(logText(in: container).dropFirst(logBefore))
        // The leave must have found the GPU process and seen it end (or give up at 5 s). On
        // 2026-12-04 it asked a pool no page ran in, read no process and logged "ended 0 ms".
        XCTAssertTrue(
            log.contains("WebKit's GPU process ended") || log.contains("WebKit's GPU process still ran"),
            "the switch did not wait for WebKit's GPU process:\n\(log)")
        let faults = log.split(separator: "\n").filter {
            $0.contains("was made before WebKit's GPU process") || $0.contains("named WebKit's GPU process")
        }
        XCTAssertEqual(faults, [], "the leave did not find the old GPU process, or a web view came before its end")

        // What Guest's session wrote and is still there: the default profile writes its own after
        // the switch (site icons for its start page, its page's compiled programs). The temporary
        // folder must hold nothing at all, and WebKit's GPU folder nothing written before the switch.
        let wrote = files(in: container, changedSince: started, before: switched).filter { !Self.mayChange($0) }
        let root = container.standardizedFileURL.path + "/"
        let gpu = files(in: container, changedSince: .distantPast, before: switched)
            .filter { $0.hasPrefix("Library/Caches/com.apple.WebKit.GPU/") }
        let kept = tmpFiles(in: container)
            .map { $0.standardizedFileURL.path.replacingOccurrences(of: root, with: "") }
        XCTAssertEqual(Set(wrote + gpu + kept).sorted(), [], "Guest left these in the app's container after the switch")
        phone.close()
        app.terminate()
    }

    /// The same probe after Guest's page played audio, as on the TV on 2026-12-22: there WebKit's
    /// GPU process still ran 5 s after the switch, and the next profile compiled Guest's program in
    /// 4 ms against 108 ms (docs/bugs/2026-12-22-gpu-process-outlives-switch-after-media.md).
    @MainActor
    func testGuestMediaLeavesNoShaderCache() async throws {
        try await expectColdCompileAfterMedia(stopGPUProcess: false)
    }

    /// WebKit's GPU process ends by itself after the web content processes only when it has seen
    /// them go before WebKit tells it to prepare for suspension; one late connection, and it stays.
    /// The simulator is always in time, so this test stops the process (SIGSTOP) before the switch:
    /// it cannot end by itself, and the leave must end it. It cannot clear its Now Playing either,
    /// which must go with it.
    @MainActor
    func testGPUProcessThatStaysIsEndedAtASwitch() async throws {
        try await expectColdCompileAfterMedia(stopGPUProcess: true)
        try skipWithoutNowPlaying()
        expectNowPlayingClear("after its GPU process was ended")
    }

    @MainActor
    private func expectColdCompileAfterMedia(stopGPUProcess: Bool) async throws {
        launch(profile: "guest").terminate()
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        let mark = "media\(Int.random(in: 100_000...999_999))"
        let pairing = RemotePairing.generate()
        let app = launch(
            profile: "guest", page: "/shader-cache?mark=\(mark)",
            arguments: ["-WBMuteMedia", "YES", "-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)])
        guard let cold = expectShader(mark, count: 1, "Guest's first compile"),
            let phone = await connect(pairing)
        else { return }
        await phone.send(["t": "open", "text": server + "/audio?autoplay=1&session=1&report=\(mark)"])
        guard expectAudio(mark, "playing", "Guest's page before the switch") != nil else { return }
        try await Task.sleep(for: .seconds(4))

        let stopped = stopGPUProcess ? Self.gpuProcesses() : []
        if stopGPUProcess { XCTAssertEqual(stopped.count, 1, "not one GPU process in this simulator: \(stopped)") }
        for pid in stopped { XCTAssertEqual(kill(pid, SIGSTOP), 0, "the GPU process could not be stopped") }
        let logBefore = logText(in: container).count
        await phone.send(["t": "profile", "id": "default"])
        // The leave waits at most 5 s for the process.
        let ended = waitFor(seconds: 15) {
            self.logText(in: container).dropFirst(logBefore).contains("WebKit's GPU process ended")
        }
        for pid in stopped { kill(pid, SIGCONT) }
        XCTAssertTrue(
            ended, "the GPU process outlived the switch:\n\(logText(in: container).dropFirst(logBefore))")
        await phone.send(["t": "open", "text": server + "/shader-cache?mark=\(mark)"])
        if let next = expectShader(mark, count: 2, "the default profile's compile") {
            XCTAssertGreaterThan(
                next, cold / 5, "the default profile compiled Guest's program in \(next) ms, against \(cold) ms")
        }
        phone.close()
        app.terminate()
    }

    /// The GPU processes of this simulator (its `launchd_sim` is this process's parent too), so no
    /// other simulator's is touched. The app has WebKit's only one.
    nonisolated private static func gpuProcesses() -> [Int32] {
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0 else { return [] }
        var all = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 50)
        size = all.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&name, 3, &all, &size, nil, 0) == 0 else { return [] }
        return all.prefix(size / MemoryLayout<kinfo_proc>.stride).filter { process in
            process.kp_eproc.e_ppid == getppid() && path(of: process.kp_proc.p_pid).contains("WebKit.GPU")
        }.map(\.kp_proc.p_pid)
    }

    /// The path of process `pid`'s executable: `KERN_PROCARGS2` gives the argument count, then it.
    nonisolated private static func path(of pid: Int32) -> String {
        var name = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 4 else { return "" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return "" }
        return String(decoding: bytes[4..<size].prefix { $0 != 0 }, as: UTF8.self)
    }

    /// While a page plays with Media Session metadata, Now Playing shows it to the TV's Control
    /// Center and every iPhone remote in the house. Guest's is published without a title or artist
    /// (WebKit's check for a non-persistent store), and once the phone switches profiles nothing of
    /// Guest's page may stay published. Measured before this test on 2026-12-03: cleared within a
    /// second. Needs the test server to read the simulator's Now Playing (`--now-playing-sim`, as
    /// `mise run ui:only` starts it).
    @MainActor
    func testNowPlayingIsClearAfterASwitch() async throws {
        try skipWithoutNowPlaying()
        let id = "np\(Int.random(in: 1000...9999))"
        let since = Date().timeIntervalSince1970
        let pairing = RemotePairing.generate()
        let app = launch(
            profile: "guest", page: "/audio?autoplay=1&session=1&report=\(id)",
            arguments: ["-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)])
        // Looked up once the app runs: run alone after a fresh install, the test found an old
        // container before the first launch, and with it an empty log and no tmp/PDFs.
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        guard expectAudio(id, "playing", "Guest's page before the switch") != nil,
            let phone = await connect(pairing)
        else { return }
        XCTAssertFalse(
            nowPlaying(atLeast: 1).isEmpty, "WebKit published nothing for the playing page: the check sees no player")
        // This launch's items only: the server keeps what earlier tests published.
        let titles = nowPlayingEvents().filter { $0["at"] as? Double ?? 0 >= since }
            .flatMap { [$0["title"] as? String ?? "", $0["artist"] as? String ?? ""] }
        XCTAssertFalse(
            titles.contains("Secret Song") || titles.contains("Secret Artist"),
            "Guest's Media Session title reached Now Playing: \(Set(titles))")

        let logBefore = logText(in: container).count
        await phone.send(["t": "profile", "id": "default"])
        XCTAssertTrue(
            waitForLog(in: container, after: logBefore, containing: "Switched to profile"), "no switch in the log")
        expectNowPlayingClear("after the switch")
        phone.close()
        app.terminate()
    }

    /// A profile with a PIN locks while its page plays: the page goes quiet behind the picker, and
    /// whoever stands at the TV must not see its title in Control Center or on an iPhone. With Hide
    /// What's Playing off the title is the page's own ("Secret Song"). The lock is checked when the
    /// app comes back after Lock After (`-WBProfileLockSeconds 1`). The temporary folder holds
    /// nothing of the page.
    @MainActor
    func testNowPlayingIsClearAfterALock() async throws {
        try skipWithoutNowPlaying()
        let id = "lock\(Int.random(in: 1000...9999))"
        let app = launch(
            profile: Self.locked, page: "/audio?autoplay=1&session=1&report=\(id)",
            arguments: ["-WBProfilePIN", "1234", "-WBProfileLockSeconds", "1", "-settings.hideNowPlaying", "NO"])
        // Looked up once the app runs: run alone after a fresh install, the test found an old
        // container before the first launch, and with it an empty log and no tmp/PDFs.
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        guard expectAudio(id, "playing", "the profile's page before the lock") != nil else { return }
        let titled = waitFor(seconds: 10) {
            self.nowPlaying().contains { $0["title"] as? String == "Secret Song" }
        }
        XCTAssertTrue(
            titled, "Now Playing never showed the page's title: the check cannot tell a cleared title from none")

        let logBefore = logText(in: container).count
        XCUIRemote.shared.press(.home)
        try await Task.sleep(for: .seconds(4))
        app.activate()
        XCTAssertTrue(
            waitForLog(in: container, after: logBefore, containing: "locked after"), "the profile did not lock")
        expectNowPlayingClear("after the lock")
        XCTAssertEqual(
            tmpFiles(in: container).map(\.lastPathComponent), [], "the temporary folder holds files after the lock")
        app.terminate()
    }

    // MARK: The start page from Home

    /// Home, with no home page set, shows the start page over the tab and keeps the page under it
    /// for Back. The page must go quiet and stay where it is: before 2026-12-08 its sound played on
    /// under the start page, and a load the page started by itself (here 20 s after its load, as a
    /// meta refresh or a player's next item would) took the start page away
    /// (docs/bugs/2026-12-07-start-page-over-live-page.md). Back brings the page back, playing.
    @MainActor
    func testStartPageFromHomeHoldsThePageUnderIt() async throws {
        let id = "home\(Int.random(in: 1000...9999))"
        let pairing = RemotePairing.generate()
        let app = launch(
            profile: "default", page: "/audio?autoplay=1&report=\(id)&go=20",
            arguments: ["-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret)])
        guard expectAudio(id, "playing", "the page's sound before Home") != nil,
            let phone = await connect(pairing)
        else { return }

        let sent = Date().timeIntervalSince1970
        await phone.send(["t": "btn", "b": "home"])
        FocusLook.wait(app, "the start page after Home", timeout: 10) { $0.hasPrefix("start.") }
        try await Task.sleep(for: .seconds(3))
        let quiet = audioReport() ?? [:]
        XCTAssertNotEqual(quiet["e"] as? String, "go", "the page left before the sound was checked: \(quiet)")
        XCTAssertLessThan(
            quiet["at"] as? Double ?? .infinity, sent + Self.grace,
            "the page under the start page played on: \(quiet)")

        // The page's own load: it reports `go`, then the load it starts would report `ready`.
        // It comes 20 s after the page loaded, however soon Home was pressed.
        guard expectAudio(id, "go", "the page's own load under the start page", within: 30) != nil else { return }
        try await Task.sleep(for: .seconds(4))
        XCTAssertEqual(
            audioReport()?["e"] as? String, "go",
            "the page's own load went ahead under the start page: \(audioReport() ?? [:])")
        FocusLook.wait(app, "the start page after the page's load", timeout: 3) { $0.hasPrefix("start.") }

        await phone.send(["t": "btn", "b": "back"])
        XCTAssertNotNil(expectAudio(id, "playing", "the page back from the start page"))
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
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBProfile", profile]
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
        testState()["audio"] as? [String: Any]
    }

    /// What the pages reported to the test server, and what it saw of Now Playing.
    @MainActor
    func testState() -> [String: Any] {
        guard let url = URL(string: server + "/test-state") else { return [:] }
        let done = XCTestExpectation(description: "test state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value ?? [:]
    }

    /// Up to `seconds` for a report of `event` from the page `id`; its time, or nil after a failure.
    @MainActor
    func expectAudio(
        _ id: String, _ event: String, _ what: String, within seconds: TimeInterval = 15, line: UInt = #line
    ) -> Double? {
        let deadline = Date().addingTimeInterval(seconds)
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
    func expectReleased(in container: URL, after mark: Int, _ prefix: String, line: UInt = #line) {
        guard waitForLog(in: container, after: mark, containing: prefix) else {
            XCTFail("no \"\(prefix)\" line in the diagnostics log", line: line)
            return
        }
        let found =
            logText(in: container).dropFirst(mark).split(separator: "\n").last { $0.contains(prefix) } ?? ""
        XCTAssertTrue(
            found.contains(prefix + "0 of "), "a closed page's web view is still in memory: \(found)", line: line)
    }

    /// Up to `seconds` for `check` to hold, asked every half second.
    @MainActor
    func waitFor(seconds: Double, _ check: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if check() { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return check()
    }

    /// Up to 30 s for the `count`th report of `/shader-cache?mark=` (a compile, a draw and a pixel
    /// read back); its total in milliseconds, or nil after a failure.
    @MainActor
    func expectShader(_ mark: String, count: Int, _ what: String, line: UInt = #line) -> Double? {
        let deadline = Date().addingTimeInterval(30)
        var reports: [[String: Any]] = []
        repeat {
            reports = (testState()["shader-cache"] as? [[String: Any]] ?? []).filter { $0["mark"] as? String == mark }
            if reports.count >= count { break }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        guard reports.count >= count, let total = (reports[count - 1]["total"] as? String).flatMap(Double.init) else {
            XCTFail("no compile report: \(what) (reports: \(reports))", line: line)
            return nil
        }
        return total
    }

    /// The regular files under `folder`, at any depth.
    nonisolated func files(in folder: URL) -> [URL] {
        let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
        return (walk?.allObjects as? [URL] ?? []).filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
        }
    }

    /// The files of the app's container last written between `start` and `end`, as paths inside it.
    nonisolated func files(in container: URL, changedSince start: Date, before end: Date) -> [String] {
        let root = container.standardizedFileURL.path + "/"
        return files(in: container).compactMap { file in
            guard
                let changed = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate, changed >= start, changed < end
            else { return nil }
            return file.standardizedFileURL.path.replacingOccurrences(of: root, with: "")
        }
        .sorted()
    }

    /// The files in the app's `tmp/` but WebKit's content rule list compiler's: it writes
    /// `SerializedNFA…` while it compiles the block lists for a profile, the first time in a fresh
    /// install; they hold the lists' rules, nothing of a page, and it deletes them (seen in both
    /// the switch and the lock test, 2026-12-04).
    nonisolated func tmpFiles(in container: URL) -> [URL] {
        files(in: container.appending(path: "tmp")).filter { !$0.lastPathComponent.hasPrefix("SerializedNFA") }
    }

    /// Up to 15 s until no file of `Library/Preferences` was written in the last 3 s.
    @MainActor
    func waitForStillPreferences(in container: URL) {
        let folder = container.appending(path: "Library/Preferences")
        _ = waitFor(seconds: 15) {
            let newest =
                self.files(in: folder).compactMap {
                    (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                }.max() ?? .distantPast
            return Date().timeIntervalSince(newest) > 3
        }
    }

    /// What Guest's session may write without keeping anything of Guest's pages: the device's and
    /// the standard suite and the device suite's last good copy, the diagnostics log (which writes
    /// a private tab as "(private tab)"), the block lists and the PDF reader's rule list (which
    /// name no page), the app's own Metal cache for its interface, and the system's picture of the
    /// app (which `PrivacyCover` blacks out over a private tab; not read here). Everything else is
    /// a leftover: any profile's suites, cookies or folder, site icons, `tmp/`, and WebKit's GPU
    /// and network folders.
    nonisolated static func mayChange(_ path: String) -> Bool {
        let bundle = (Bundle(for: ClosedPagesTests.self).bundleIdentifier ?? "").replacingOccurrences(
            of: ".uitests", with: "")
        let allowed = [
            "Library/Preferences/\(bundle).plist", "Library/Preferences/\(bundle).device.plist",
            "Library/Caches/Device/", "Library/Caches/Diagnostics/",
            "Library/Caches/Blocklists/", "Library/Caches/ContentRuleLists/", "Library/Caches/PDFViewerRules/",
            "Library/Caches/\(bundle)/", "Library/SplashBoard/",
        ]
        return allowed.contains { path.hasPrefix($0) }
    }

    /// The test server watches the simulator's Now Playing only when started for it.
    @MainActor
    func skipWithoutNowPlaying() throws {
        guard testState()["now-playing"] != nil else {
            throw XCTSkip(
                "The test server does not read this simulator's Now Playing: start it with --now-playing-sim "
                    + "<udid>, as mise run ui:only does")
        }
    }

    /// The app's players that hold an item or may be the now playing app (WebKit's for page media,
    /// the app's own for the native player), waiting up to 10 s for at least `count` of them.
    @MainActor
    func nowPlaying(atLeast count: Int = 0) -> [[String: Any]] {
        let deadline = Date().addingTimeInterval(count > 0 ? 10 : 0)
        var published: [[String: Any]] = []
        repeat {
            let players = (testState()["now-playing"] as? [String: Any])?["players"] as? [String: [String: Any]] ?? [:]
            published = players.map { $0.value.merging(["player": $0.key as Any]) { old, _ in old } }
                .filter { $0["item"] as? Bool == true || $0["can"] as? Bool == true }
            if published.count >= count { break }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return published
    }

    /// Every change the server saw: each item with its title and artist, each clear.
    @MainActor
    func nowPlayingEvents() -> [[String: Any]] {
        (testState()["now-playing"] as? [String: Any])?["events"] as? [[String: Any]] ?? []
    }

    /// Within 5 s no player of the app holds an item or may be the now playing app.
    @MainActor
    func expectNowPlayingClear(_ when: String, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(5)
        var published = nowPlaying()
        while !published.isEmpty, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
            published = nowPlaying()
        }
        XCTAssertEqual(
            published.map { "\($0["player"] ?? ""): \($0["title"] ?? "") / \($0["artist"] ?? "")" }, [],
            "Now Playing still shows the old page \(when)", line: line)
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

    /// Whether `text` was logged after `mark`, the log's length (`logText(in:).count`) the caller read
    /// before it did what should log it. The log outlives a launch and a test: on 2026-12-23 a wait
    /// for "Switched to profile" found the test before's line, and the phone's next command went to
    /// the profile still being left.
    @MainActor
    private func waitForLog(in container: URL, after mark: Int, containing text: String) -> Bool {
        let deadline = Date().addingTimeInterval(10)
        repeat {
            if logText(in: container).dropFirst(mark).contains(text) { return true }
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
