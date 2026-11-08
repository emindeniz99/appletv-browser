//
//  DefaultsLimitProbe.swift
//  Browser
//
//  `-WBDefaultsLimitProbe YES`: measures whether tvOS counts the UserDefaults size limit per
//  suite or for the whole app, the question that decides the profiles' defaults layout
//  (docs/design/profiles.md, UserDefaults). It never touches the owner's data: it writes only to
//  two throwaway suites, while the browser's own answer to the warning (cutting the fallback
//  tabs) is held off, and deletes both suites afterwards. At most 600 KB is written at a time,
//  well under the 1 MB at which tvOS ends the app, whatever it counts.
//
//  Phase A: 300 KB in each of two suites. A warning means the whole app counts.
//  Phase B: 600 KB in one suite. A warning here shows the notification fires at all, so that
//  phase A's silence means something. Each result is a `storage` line starting "DEFAULTS PROBE".
//

import Foundation

@MainActor
enum DefaultsLimitProbe {
    /// True while the probe runs: the browser then leaves the fallback tabs alone.
    private(set) static var isRunning = false

    private static let suites = ["local.appletvbrowser.probe.limit1", "local.appletvbrowser.probe.limit2"]

    static func runIfAsked() {
        guard UserDefaults.standard.bool(forKey: "WBDefaultsLimitProbe") else { return }
        isRunning = true
        Task {
            let phaseA = await warnings {
                write(300, to: suites[0])
                write(300, to: suites[1])
            }
            clear()
            let phaseB = await warnings { write(600, to: suites[0]) }
            clear()
            let verdict: String
            switch (phaseA, phaseB) {
            case (0, 1...): verdict = "per suite"
            case (1..., _): verdict = "whole app"
            default: verdict = "unknown (no warning at all)"
            }
            log("A (2 x 300 KB): \(phaseA) warnings; B (1 x 600 KB): \(phaseB) warnings; the limit counts \(verdict)")
            isRunning = false
        }
    }

    /// The warnings `body` causes, counted over the two seconds after it.
    private static func warnings(_ body: () -> Void) async -> Int {
        var count = 0
        let observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.sizeLimitExceededNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { count += 1 } }
        body()
        try? await Task.sleep(for: .seconds(2))
        NotificationCenter.default.removeObserver(observer)
        return count
    }

    private static func write(_ kilobytes: Int, to suite: String) {
        guard let defaults = UserDefaults(suiteName: suite) else { return }
        // Random bytes, so no compression or sharing makes the plist smaller than asked.
        let chunk = Data((0..<(10 * 1024)).map { _ in UInt8.random(in: 0...255) })
        for index in 0..<(kilobytes / 10) { defaults.set(chunk, forKey: "chunk\(index)") }
        defaults.synchronize()
    }

    private static func clear() {
        for suite in suites { UserDefaults.standard.removePersistentDomain(forName: suite) }
    }

    private static func log(_ line: String) {
        Diagnostics.log(.storage, "DEFAULTS PROBE " + line)
    }
}
