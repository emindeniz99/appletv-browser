//
//  StorageProbe.swift
//  Browser
//
//  `-WBStorageProbe YES`: measures the two stores tvOS promises to keep, for the compact storage
//  (docs/storage.md). It never touches the owner's data: it writes only to two throwaway suites
//  and one throwaway Keychain service, holds off the browser's own answer to the size warning
//  (cutting the fallback tabs) meanwhile, and deletes all of it afterwards, also what a probe cut
//  short by a kill left behind. Each result is a `storage` line starting "STORAGE PROBE".
//
//  UserDefaults. Random bytes, so no compression or sharing makes the plist smaller than asked.
//  Phase A grows two suites in turn, 32 KB at a time, to 400 KB each: 800 KB in all, past the
//  512 KB warning if the whole app counts, and under the 1 MB at which tvOS ends the app either
//  way. Phase B grows one suite to 640 KB, which shows the notification fires at all (so phase A's
//  silence means something) and at which size. The 2026-11-08 probe (2 x 300 KB, then 600 KB)
//  already found the warning per suite on the TV; this one gives the step it comes at.
//
//  Keychain. Generic passwords of 64 KB, 256 KB and 1 MB, added one after another until one fails
//  or 4 MB of that size are in, each add timed; then one item read back, timed; then all deleted.
//
//  Speed. One blob of 16 KB, 64 KB, 256 KB and 400 KB in each store, 5 runs each, median and worst:
//  UserDefaults `set` and `synchronize` (then checked from a fresh `UserDefaults(suiteName:)`),
//  `data(forKey:)` from a fresh instance, `removeObject`; Keychain `SecItemAdd`, `SecItemUpdate`,
//  `SecItemCopyMatching`, `SecItemDelete`.
//
//  `-WBStorageKillProbe YES`, apart because it may end the app: two other throwaway suites of
//  600 KB each, 1.2 MB in all with each suite under 1 MB, then a heartbeat every 5 s for 60 s. A
//  run that lives through it shows the 1 MB kill counts per suite, provided the control
//  (`-WBStorageKillProbe one`, one suite of 1.2 MB) is killed. One that dies shows it counts the
//  whole app. `-WBStorageKillProbe many` writes ten suites of 448 KB (4.5 MB) to look for a cap on
//  the whole app above that. The next launch says which ended, since every launch first deletes the kill
//  probe's suites when it finds them and logs what they held and the last heartbeat
//  (`cleanUpKillProbe`).
//

import BrowserStore
import Foundation
import Security

@MainActor
enum StorageProbe {
    /// True while the probe runs: the browser then leaves the fallback tabs alone.
    private(set) static var isRunning = false

    private static let suites = ["local.appletvbrowser.probe.limit1", "local.appletvbrowser.probe.limit2"]
    private static let service = (Bundle.main.bundleIdentifier ?? "local.appletvbrowser") + ".storage-probe"
    private static let killSuites = (1...10).map { "local.appletvbrowser.probe.kill\($0)" }
    private static let step = 32 * 1024

    /// First thing at every launch: what a kill probe left means the 1 MB kill ended that run.
    static func cleanUpKillProbe() {
        let found = killSuites.compactMap { UserDefaults.standard.persistentDomain(forName: $0) }
        guard found.contains(where: { !$0.isEmpty }) else { return }
        let mode = found.first?["mode"] as? String ?? "unknown"
        let started = found.first?["started"] as? Date
        let heartbeat = found.first?["heartbeat"] as? Date
        let lived = started.flatMap { start in heartbeat.map { Int($0.timeIntervalSince(start)) } }
        let kilobytes = found.map { domain in domain.values.reduce(0) { $0 + (($1 as? Data)?.count ?? 0) } / 1024 }
        for suite in killSuites { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let when =
            started == nil
            ? "while it was writing"
            : "\(lived.map { "\($0) s" } ?? "less than 5 s") after the suites were full (the last heartbeat)"
        log(
            "kill: found the kill probe's suites at launch (\(mode), "
                + "\(kilobytes.map { "\($0) KB" }.joined(separator: " + "))): the previous run ended \(when); deleted them"
        )
    }

    /// `-WBStorageKillProbe YES`: two suites of 600 KB. `-WBStorageKillProbe one`, the control: one
    /// suite of 1.2 MB, which shows the kill happens at all, so that a run of the first that lives
    /// means the kill counts per suite. `-WBStorageKillProbe many`: ten suites of 448 KB, 4.5 MB in
    /// all with each under the 512 KB warning, for a cap on the whole app above 1 MB.
    static func runKillProbeIfAsked() {
        guard let argument = UserDefaults.standard.string(forKey: "WBStorageKillProbe") else { return }
        let single = argument == "one"
        let many = argument == "many"
        guard single || many || UserDefaults.standard.bool(forKey: "WBStorageKillProbe") else { return }
        let targets = single ? [killSuites[0]] : many ? killSuites : Array(killSuites.prefix(2))
        let kilobytesEach = single ? 1_200 : many ? 448 : 600
        let mode = single ? "1 suite x 1.2 MB" : many ? "10 suites x 448 KB" : "2 suites x 600 KB"
        isRunning = true
        Task {
            var warnings = 0
            let observer = NotificationCenter.default.addObserver(
                forName: UserDefaults.sizeLimitExceededNotification, object: nil, queue: .main
            ) { _ in MainActor.assumeIsolated { warnings += 1 } }
            defer { NotificationCenter.default.removeObserver(observer) }
            let first = UserDefaults(suiteName: killSuites[0])
            first?.set(mode, forKey: "mode")
            log("kill: start, writing \(mode)")
            for index in 0..<(kilobytesEach * 1024 / step) {
                for suite in targets {
                    UserDefaults(suiteName: suite)?.set(randomData(step), forKey: "chunk\(index)")
                }
            }
            first?.set(Date(), forKey: "started")
            for suite in targets { UserDefaults(suiteName: suite)?.synchronize() }
            log("kill: \(mode) written, \(warnings) warnings")
            for second in stride(from: 5, through: 60, by: 5) {
                try? await Task.sleep(for: .seconds(5))
                first?.set(Date(), forKey: "heartbeat")
                first?.synchronize()
                log("kill: alive \(second) s after the suites were full, \(warnings) warnings")
            }
            for suite in killSuites { UserDefaults.standard.removePersistentDomain(forName: suite) }
            let verdict =
                single
                ? "the 1 MB kill did not come for one suite either: this system does not enforce it"
                : many
                    ? "no cap on the whole app up to 4.5 MB while each suite stays under 512 KB"
                    : "the 1 MB kill counts per suite (if the control `one` is killed)"
            log("kill: lived 60 s with \(mode): \(verdict); deleted them")
            await settle()
        }
    }

    /// Lets the warnings of what was just deleted arrive while the fallback tabs are still held
    /// off: they come seconds late.
    private static func settle() async {
        try? await Task.sleep(for: .seconds(5))
        isRunning = false
    }

    /// `-WBStoreBenchmark 1,8`: the compact store with a made-up profile at each scale (1x is
    /// 10,000 pages, 50 tabs, 300 video positions), its sizes and its encode, write and load times,
    /// and the SQLite store it replaced with the same data (`StoreBenchmark`), in throwaway suites
    /// and a throwaway file, all deleted after. Starts 5 s after launch and holds the main actor
    /// while it runs (seconds at 8x): the screen does not answer meanwhile.
    static func runBenchmarkIfAsked() {
        guard let argument = UserDefaults.standard.string(forKey: "WBStoreBenchmark") else { return }
        let scales = argument.split(separator: ",").compactMap { Int($0) }.filter { (1...16).contains($0) }
        guard !scales.isEmpty else { return }
        Task {
            try? await Task.sleep(for: .seconds(5))
            let shelf = StoreShelf(
                suiteNames: (0..<StoreShelf.suiteCount).map { "local.appletvbrowser.probe.bench\($0)" })
            let folder = FileManager.default.temporaryDirectory.appending(path: "store-benchmark")
            log("benchmark: start, scales \(scales.map(String.init).joined(separator: ", "))")
            for scale in scales {
                for line in StoreBenchmark.run(scale: scale, shelf: shelf, sqliteFolder: folder) {
                    log("benchmark " + line)
                }
            }
            try? FileManager.default.removeItem(at: folder)
            log("benchmark: done; its suites and file are deleted")
        }
    }

    static func runIfAsked() {
        guard UserDefaults.standard.bool(forKey: "WBStorageProbe") else { return }
        isRunning = true
        clearSuites()
        deleteKeychainItems()
        Task {
            log("start")
            await defaultsProbe()
            keychainProbe()
            speedProbe()
            log("done; the probe's suites and Keychain items are deleted")
            await settle()
        }
    }

    // MARK: UserDefaults

    private static func defaultsProbe() async {
        var warnings = 0
        let observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.sizeLimitExceededNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { warnings += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }

        // A: both suites, in turn, to 400 KB each.
        var firstA: String?
        let stepsA = 400 * 1024 / step
        for index in 0..<stepsA {
            for suite in suites {
                write(index, to: suite)
                try? await Task.sleep(for: .milliseconds(150))
                if warnings > 0, firstA == nil {
                    firstA = "with \((index + 1) * 32) KB written to each, in suite \(suite.suffix(1))"
                }
            }
        }
        try? await Task.sleep(for: .seconds(1))
        let countA = warnings
        log("defaults A (2 suites x 400 KB, 800 KB in all): \(countA) warnings, first \(firstA ?? "never")")
        clearSuites()
        try? await Task.sleep(for: .seconds(1))

        // B: one suite to 640 KB.
        warnings = 0
        var firstB: String?
        for index in 0..<(640 * 1024 / step) {
            write(index, to: suites[0])
            try? await Task.sleep(for: .milliseconds(150))
            if warnings > 0, firstB == nil { firstB = "with \((index + 1) * 32) KB written" }
        }
        try? await Task.sleep(for: .seconds(1))
        let countB = warnings
        log("defaults B (1 suite to 640 KB): \(countB) warnings, first \(firstB ?? "never")")
        clearSuites()

        let verdict: String
        switch (countA, countB) {
        case (0, 1...): verdict = "per suite"
        case (1..., _): verdict = "whole app"
        default: verdict = "unknown (no warning at all)"
        }
        log("defaults: the warning counts \(verdict)")
    }

    private static func write(_ index: Int, to suite: String) {
        guard let defaults = UserDefaults(suiteName: suite) else { return }
        defaults.set(randomData(step), forKey: "chunk\(index)")
        defaults.synchronize()
    }

    private static func clearSuites() {
        for suite in suites { UserDefaults.standard.removePersistentDomain(forName: suite) }
    }

    // MARK: Keychain

    private static func keychainProbe() {
        for (label, size) in [("64 KB", 64 * 1024), ("256 KB", 256 * 1024), ("1 MB", 1024 * 1024)] {
            deleteKeychainItems()
            var added = 0
            var addTimes: [Double] = []
            var failure = ""
            while added * size < 4 * 1024 * 1024 {
                let item: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: "\(added)",
                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                    kSecValueData as String: randomData(size),
                ]
                let start = ContinuousClock.now
                let status = SecItemAdd(item as CFDictionary, nil)
                addTimes.append(milliseconds(since: start))
                guard status == errSecSuccess else {
                    failure = ", item \(added + 1) failed with OSStatus \(status)"
                    break
                }
                added += 1
            }
            var read = "no item to read"
            if added > 0 {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: "0",
                    kSecReturnData as String: true,
                ]
                var result: CFTypeRef?
                let start = ContinuousClock.now
                let status = SecItemCopyMatching(query as CFDictionary, &result)
                let bytes = (result as? Data)?.count ?? 0
                read = "read one back in \(format(milliseconds(since: start))) ms (OSStatus \(status), \(bytes) bytes)"
            }
            let start = ContinuousClock.now
            deleteKeychainItems()
            let deleteTime = milliseconds(since: start)
            let average = addTimes.isEmpty ? 0 : addTimes.reduce(0, +) / Double(addTimes.count)
            log(
                "keychain \(label) items: \(added) added, \(added * size / 1024) KB in all\(failure); "
                    + "add \(format(average)) ms on average, \(format(addTimes.max() ?? 0)) ms at most; "
                    + "\(read); deleted all in \(format(deleteTime)) ms")
        }
    }

    // MARK: Speed

    private static func speedProbe() {
        let suite = suites[0]
        for (label, size) in [
            ("16 KB", 16 * 1024), ("64 KB", 64 * 1024), ("256 KB", 256 * 1024), ("400 KB", 400 * 1024),
        ] {
            var write: [Double] = []
            var read: [Double] = []
            var delete: [Double] = []
            var mismatches = 0
            for _ in 0..<5 {
                let blob = randomData(size)
                write.append(
                    timed {
                        UserDefaults(suiteName: suite)?.set(blob, forKey: "blob")
                        UserDefaults(suiteName: suite)?.synchronize()
                    })
                var back: Data?
                read.append(timed { back = UserDefaults(suiteName: suite)?.data(forKey: "blob") })
                if back != blob { mismatches += 1 }
                delete.append(
                    timed {
                        UserDefaults(suiteName: suite)?.removeObject(forKey: "blob")
                        UserDefaults(suiteName: suite)?.synchronize()
                    })
            }
            log(
                "speed UserDefaults \(label): write \(stats(write)), read \(stats(read)), delete \(stats(delete))"
                    + (mismatches > 0 ? ", \(mismatches) reads differed" : ""))

            var add: [Double] = []
            var update: [Double] = []
            var copy: [Double] = []
            var remove: [Double] = []
            var failures: [OSStatus] = []
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                kSecAttrAccount as String: "speed",
            ]
            for _ in 0..<5 {
                SecItemDelete(query as CFDictionary)
                var item = query
                item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                item[kSecValueData as String] = randomData(size)
                var status = errSecSuccess
                add.append(timed { status = SecItemAdd(item as CFDictionary, nil) })
                if status != errSecSuccess { failures.append(status) }
                let changes = [kSecValueData as String: randomData(size)]
                update.append(timed { status = SecItemUpdate(query as CFDictionary, changes as CFDictionary) })
                if status != errSecSuccess { failures.append(status) }
                var reading = query
                reading[kSecReturnData as String] = true
                var result: CFTypeRef?
                copy.append(timed { status = SecItemCopyMatching(reading as CFDictionary, &result) })
                if status != errSecSuccess || (result as? Data) != changes[kSecValueData as String] {
                    failures.append(status)
                }
                remove.append(timed { status = SecItemDelete(query as CFDictionary) })
                if status != errSecSuccess { failures.append(status) }
            }
            log(
                "speed Keychain \(label): add \(stats(add)), update \(stats(update)), read \(stats(copy)), "
                    + "delete \(stats(remove))"
                    + (failures.isEmpty
                        ? "" : ", failures (OSStatus) \(failures.map(String.init).joined(separator: " "))"))
        }
        clearSuites()
    }

    private static func timed(_ body: () -> Void) -> Double {
        let start = ContinuousClock.now
        body()
        return milliseconds(since: start)
    }

    /// "median / worst ms".
    private static func stats(_ times: [Double]) -> String {
        let sorted = times.sorted()
        return "\(format(sorted[sorted.count / 2])) / \(format(sorted.last ?? 0)) ms"
    }

    private static func deleteKeychainItems() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: Helpers

    private static func randomData(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        var data = Data(count: count)
        data.withUnsafeMutableBytes { buffer in
            for index in stride(from: 0, to: count - 7, by: 8) {
                buffer.storeBytes(of: generator.next() as UInt64, toByteOffset: index, as: UInt64.self)
            }
        }
        return data
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Double {
        let elapsed = ContinuousClock.now - start
        return Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
    }

    private static func format(_ value: Double) -> String { String(format: "%.1f", value) }

    private static func log(_ line: String) {
        Diagnostics.log(.storage, "STORAGE PROBE " + line)
    }
}
