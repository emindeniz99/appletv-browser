//
//  Monkey.swift
//  BrowserUITests
//
//  Sends random, weighted Siri Remote input to the app for a set time and fails on a crash or a
//  hang. The choices come from a seeded generator and never depend on what is on screen, so the
//  same seed sends the same inputs in the same order (docs/testing.md#monkey-test). Every input
//  is printed as a `WB-MONKEY <step>` line; a failure also prints the last 50 as
//  `WB-MONKEY-LAST` lines.
//
//  scripts/monkey/run.mts is the usual way in: it launches the app with the sanitizer and
//  runtime-check environment, sends phone-remote commands alongside, and watches for crash
//  reports and web content process storms. Environment (TEST_RUNNER_ prefix through xcodebuild):
//
//      WB_MONKEY_SECONDS   how long to run (default 600)
//      WB_MONKEY_SEED      the generator's seed (default: random, printed)
//      WB_MONKEY_STEPS     stop after this many inputs (for replaying up to a failure)
//      WB_MONKEY_FIRST     the first step's number (default 1): run.mts restarts the test where
//                          XCUITest interrupted it, and the seed's sequence goes on from there
//      WB_MONKEY_HANG      seconds one input may take before it counts as a hang (default 20)
//      WB_MONKEY_ATTACH    1: drive the app already running (run.mts launched it); otherwise
//                          launch it here with WB_LAUNCH_ARGS and WB_APP_ENV
//      WB_SERVER           the test server (default http://127.0.0.1:8200)
//
//  Simulator only: on an Apple TV a UI test puts the TV in Automation Mode.
//

import XCTest

nonisolated final class Monkey: XCTestCase {
    /// SplitMix64: small, fast, and the same sequence on every machine for a seed.
    private struct Generator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    }

    private enum Input: CaseIterable {
        case up, down, left, right, select, menu, play, doublePlay, holdPlay, holdSelect, typeAddress, wait

        /// Out of 100. Arrows and Select dominate, as with a person; Menu is kept low because at
        /// the app's root it sends the app to the home screen (counted, then reactivated).
        var weight: Int {
            switch self {
            case .up, .down: 11
            case .left, .right: 10
            case .select: 16
            case .menu: 9
            case .play: 9
            case .doublePlay: 4
            case .holdPlay: 3
            case .holdSelect: 3
            case .typeAddress: 6
            case .wait: 8
            }
        }
    }

    /// Local test pages only (scripts/test-server.py). `/trackers` and `/embeds` load other
    /// sites and are left out; the app also runs with `-WBLocalOnly YES`.
    static let pages = [
        "/find", "/video", "/frame-video", "/blob-video", "/video?autoplay=1", "/audio?autoplay=1", "/heavy",
        "/popups", "/popups?hijack=1", "/dialogs", "/dialogs?kind=confirm", "/forms", "/forms?focus=A", "/signin",
        "/drag", "/dblclick", "/frames", "/late-button", "/storage", "/userscripts", "/extension", "/article",
        "/narrow", "/next?to=/find", "/cookie-banner", "/tracking-links", "/multi-video", "/lazy-video",
        "/fullscreen", "/stream", "/hls/", "/codecs", "/userscripts/sample.user.js", "/extension/sample.crx",
    ]

    private var recent: [String] = []

    override func setUp() {
        // Crashes and hangs end the test themselves (XCTFail, then return); this keeps an expected
        // failure (a typing race, below) from stopping the run.
        continueAfterFailure = true
    }

    override func tearDown() {
        // hasSucceeded is not final yet in tearDown; the failure count is.
        if (testRun?.totalFailureCount ?? 0) > 0 {
            for line in recent { print("WB-MONKEY-LAST \(line)") }
        }
    }

    @MainActor
    func testMonkey() throws {
        let environment = ProcessInfo.processInfo.environment
        let seconds = Double(environment["WB_MONKEY_SECONDS"] ?? "") ?? 600
        let seed = UInt64(environment["WB_MONKEY_SEED"] ?? "") ?? UInt64.random(in: 1...999_999)
        let maxSteps = Int(environment["WB_MONKEY_STEPS"] ?? "") ?? .max
        let first = max(1, Int(environment["WB_MONKEY_FIRST"] ?? "") ?? 1)
        let hangLimit = Double(environment["WB_MONKEY_HANG"] ?? "") ?? 20
        let server = environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
        print("WB-MONKEY-SEED \(seed) seconds \(seconds)")

        let app = XCUIApplication(bundleIdentifier: AppBundle.id)
        if environment["WB_MONKEY_ATTACH"] == "1" {
            app.activate()
        } else {
            app.launchArguments =
                TestLaunch.arguments + [
                    "-settings.showHints", "NO", "-settings.restoreTabs", "NO",
                    "-WBLocalOnly", "YES", "-WBOpenURL", server + "/find",
                ]
            app.launchArguments += (environment["WB_LAUNCH_ARGS"] ?? "").split(separator: " ").map(String.init)
            app.launchEnvironment = Self.appEnvironment()
            app.launch()
        }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20), "the app is not in front")

        var generator = Generator(state: seed)
        // Each step draws three numbers (input, page, pause); skip the steps already sent.
        for _ in 0..<(3 * (first - 1)) { _ = generator.next() }
        let total = Input.allCases.reduce(0) { $0 + $1.weight }
        let remote = XCUIRemote.shared
        let start = Date()
        var step = first - 1
        var backgrounds = 0
        while Date().timeIntervalSince(start) < seconds, step < maxSteps {
            step += 1
            // Every draw happens whatever the screen shows, so a seed replays the same inputs.
            var roll = generator.below(total)
            var input = Input.wait
            for candidate in Input.allCases {
                roll -= candidate.weight
                if roll < 0 {
                    input = candidate
                    break
                }
            }
            let page = Self.pages[generator.below(Self.pages.count)]
            let pause = 0.15 + Double(generator.below(600)) / 1000
            let note = input == .typeAddress ? "typeAddress \(page)" : "\(input)"
            record("\(step) +\(Int(Date().timeIntervalSince(start)))s \(note)")

            let began = Date()
            switch input {
            case .up: remote.press(.up)
            case .down: remote.press(.down)
            case .left: remote.press(.left)
            case .right: remote.press(.right)
            case .select: remote.press(.select)
            case .menu: remote.press(.menu)
            case .play: remote.press(.playPause)
            case .doublePlay:
                remote.press(.playPause)
                remote.press(.playPause)
            case .holdPlay: remote.press(.playPause, forDuration: 0.8)
            case .holdSelect: remote.press(.select, forDuration: 0.7)
            case .typeAddress:
                if typeAddress(server + page, in: app) { record("\(step) typed") }
            case .wait: Thread.sleep(forTimeInterval: pause * 3)
            }
            Thread.sleep(forTimeInterval: pause)

            // A crash ends the process: fail here, run.mts adds the crash report.
            switch app.state {
            case .runningForeground: break
            case .notRunning, .unknown:
                XCTFail("the app is not running after step \(step) (\(note)): a crash")
                return
            default:
                // Menu at the root (or a press that left the app) put it in the background.
                backgrounds += 1
                record("\(step) background; reactivating (\(backgrounds))")
                app.activate()
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20), "the app did not come back")
            }
            // A query needs the app's main thread to answer, so a long one means it is stuck. The
            // press before it is no measure: XCUITest waits up to 60 s for the app to go idle after
            // each event, and with the phone side loading pages it often never does (seed 1002,
            // 2026-11-07: a reactivation waited the full 60 s while the app answered the phone).
            let asked = Date()
            _ = app.descendants(matching: .any)["browser.surface"].exists
            let answered = Date().timeIntervalSince(asked)
            if answered > hangLimit {
                XCTFail("step \(step) (\(note)): the app took \(Int(answered)) s to answer a query (hang)")
                return
            }
            let took = Date().timeIntervalSince(began) - pause
            if took > hangLimit { record("\(step) slow: \(Int(took)) s, query \(Int(answered * 1000)) ms") }
        }
        print("WB-MONKEY-DONE steps \(step) backgrounds \(backgrounds) seconds \(Int(Date().timeIntervalSince(start)))")
    }

    /// Raises the toolbar, chooses the address and types `url` with a return, when the
    /// screen allows it; on any other screen the presses land wherever focus is, like a person's.
    @MainActor
    private func typeAddress(_ url: String, in app: XCUIApplication) -> Bool {
        XCUIRemote.shared.press(.playPause)
        // Only queries that cannot fail: reading a property of an element that a phone command has
        // just removed fails the test (seed 1001: the menu closed between the check and hasFocus).
        let address = NSPredicate(format: "identifier == 'toolbar.address' AND hasFocus == true")
        guard app.descendants(matching: .any).matching(address).firstMatch.waitForExistence(timeout: 2) else {
            return false
        }
        XCUIRemote.shared.press(.select)
        // typeText fails the test when no field has keyboard focus, so only type into one. A phone
        // command can still move focus between the check and the typing (seed 1001, 2026-11-07):
        // that failure is the harness's, so it is expected and does not fail the run.
        let typing = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true"))
            .firstMatch
        guard typing.waitForExistence(timeout: 2) else { return false }
        XCTExpectFailure("focus left the field while typing", options: .nonStrict()) {
            typing.typeText(url + "\n")
        }
        return true
    }

    /// TEST_RUNNER_WB_APP_ENV as a launch environment: `NAME=value` pairs, space-separated (the
    /// sanitizer and runtime-check variables scripts/sanitizers.sh passes).
    static func appEnvironment() -> [String: String] {
        var environment: [String: String] = [:]
        for pair in (ProcessInfo.processInfo.environment["WB_APP_ENV"] ?? "").split(separator: " ") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { environment[parts[0]] = parts[1] }
        }
        return environment
    }

    private func record(_ line: String) {
        print("WB-MONKEY \(line)")
        recent.append(line)
        if recent.count > 50 { recent.removeFirst() }
    }
}
