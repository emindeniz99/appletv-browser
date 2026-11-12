//
//  KeepDefaults.swift
//  BrowserStore
//
//  A keep suite (docs/storage.md, The keep suite): a profile's settings, bookmarks and per-site
//  lists, or the device's profiles list and paired phones, behind the UserDefaults interface every
//  feature uses. It is a real `UserDefaults(suiteName:)`, so launch arguments, registered
//  defaults, KVO and `didChangeNotification` behave as they always did; on top of it:
//
//  - Every `Data` value is a list's JSON, sealed before it reaches the suite (a `CompactBlob`,
//    LZMA, with the key in its checksum) and opened again when it is read.
//  - Every write goes through the suite's size guard (`SuiteLedger`). `save` returns whether it
//    was written; `set` posts `writeRefused` when it was not. A refused write leaves the stored
//    value as it was.
//  - At open, a sealed value that is damaged is put back from the last good copy in Caches when
//    that copy's reads. One a newer build wrote is never replaced: it is read-only for the run and
//    reads as the copy's when there is one. Otherwise it is kept as it is and read-only for the
//    run: it reads as missing and every write to it is refused, so nothing saved automatically
//    replaces data a newer build wrote, or data that may still be read by hand.
//  - Two seconds after the last successful write, the suite's sealed values are written to the
//    last good copy, off the caller's thread.
//

import BrowserCore
import Foundation
import Synchronization

public final class KeepDefaults: UserDefaults {
    /// Posted (on the writing thread) when a write was refused; `userInfo` has `key`, `suite` and
    /// `reason`.
    public static let writeRefused = Notification.Name("KeepDefaults.writeRefused")
    /// Posted (on the writing thread) after a value was written or removed; `userInfo` has `key`
    /// and `suite`. The iCloud copy follows the keep suites through it (docs/storage.md, iCloud).
    public static let didSave = Notification.Name("KeepDefaults.didSave")
    /// The suite's cap (docs/storage.md, Files).
    public static let defaultCap = 450 * 1024

    public let suite: String
    public let ledger: SuiteLedger
    /// A plain instance of the same suite that every write goes through. UserDefaults' own setters
    /// call one another (removing a key goes through setting it to nil), and through this class's
    /// overrides they would come back here without end.
    private let writer: UserDefaults
    private let copyFile: URL?
    private let copyQueue: DispatchQueue

    private struct State {
        /// Each sealed value's JSON, as it was last read or written.
        var opened: [String: Data] = [:]
        /// Keys whose stored value did not read: read as missing, never written this run.
        var readOnly: [String: String] = [:]
        /// Read-only keys a newer build wrote that read as the last good copy's value.
        var shownFromCopy: Set<String> = []
        var copyPending = false
        /// What the open found, for the log.
        var findings: [String] = []
    }

    private let state = Mutex(State())

    /// Nil only for a name UserDefaults refuses (the app's own bundle id, the global domain).
    public init?(suite: String, cap: Int = KeepDefaults.defaultCap, copyFile: URL?) {
        self.suite = suite
        self.copyFile = copyFile
        copyQueue = DispatchQueue(label: "BrowserStore.keep-copy", qos: .utility)
        let domain = UserDefaults.standard.persistentDomain(forName: suite) ?? [:]
        ledger = SuiteLedger(cap: cap, domain: domain)
        guard let writer = UserDefaults(suiteName: suite) else { return nil }
        self.writer = writer
        super.init(suiteName: suite)
        open(domain)
    }

    /// What the open found (lists put back from the copy, lists made read-only), for the log.
    public var findings: [String] { state.withLock { $0.findings } }

    /// The keys made read-only at open, with why.
    public var readOnlyKeys: [String: String] { state.withLock { $0.readOnly } }

    private func open(_ domain: [String: Any]) {
        var copy: [String: Any]?
        var opened: [String: Data] = [:]
        var readOnly: [String: String] = [:]
        var shownFromCopy: Set<String> = []
        var findings: [String] = []
        for (key, value) in domain {
            guard let blob = value as? Data else { continue }
            do throws(CompactBlob.Failure) {
                opened[key] = try CompactBlob.decode(blob, key: key)
            } catch {
                if copy == nil { copy = copyFile.flatMap(Self.readCopy) ?? [:] }
                let good = copy?[key] as? Data
                let goodPayload = good.flatMap { try? CompactBlob.decode($0, key: key) }
                if error.mayBeNewer {
                    // Never replaced: the newer build reads it again when it comes back.
                    readOnly[key] = "written by a newer build"
                    if let goodPayload {
                        opened[key] = goodPayload
                        shownFromCopy.insert(key)
                    }
                    findings.append(
                        "Keep \(key) was written by a newer build (\(error)); kept as it is and read-only for this run"
                            + (goodPayload == nil ? "" : ", shown from the last good copy"))
                } else if let good, let payload = goodPayload,
                    ledger.reserve(key, bytes: SuiteSize.entry(key: key, value: good))
                {
                    writer.set(good, forKey: key)
                    opened[key] = payload
                    findings.append("Keep \(key) was damaged (\(error)); put back from the last good copy")
                } else {
                    readOnly[key] = "damaged"
                    findings.append("Keep \(key) is damaged (\(error)); kept as it is and read-only for this run")
                }
            }
        }
        state.withLock {
            $0.opened = opened
            $0.readOnly = readOnly
            $0.shownFromCopy = shownFromCopy
            $0.findings = findings
        }
    }

    // MARK: Reading

    public override func object(forKey defaultName: String) -> Any? {
        let value = super.object(forKey: defaultName)
        guard let blob = value as? Data, CompactBlob.isBlob(blob) else { return value }
        return state.withLock { state -> Data? in
            guard state.readOnly[defaultName] == nil || state.shownFromCopy.contains(defaultName) else { return nil }
            if let opened = state.opened[defaultName] { return opened }
            // Written by another instance of the suite (a test): open it now.
            let payload = try? CompactBlob.decode(blob, key: defaultName)
            state.opened[defaultName] = payload
            return payload
        }
    }

    public override func data(forKey defaultName: String) -> Data? { object(forKey: defaultName) as? Data }

    public override func url(forKey defaultName: String) -> URL? {
        switch object(forKey: defaultName) {
        case let url as URL: url
        case let text as String: URL(string: text)
        default: nil
        }
    }

    /// The stored value of `key` alone, never a registered default or a launch argument, a list
    /// opened: what a backup reads.
    public func ownValue(forKey key: String) -> Any? {
        guard let value = UserDefaults.standard.persistentDomain(forName: suite)?[key] else { return nil }
        guard value is Data else { return value }
        return state.withLock { $0.readOnly[key] == nil ? $0.opened[key] : nil }
    }

    /// Every stored value of the suite `name`, lists opened, without making a `KeepDefaults` for
    /// it: another profile's block list choices. A value that does not read is left out.
    public static func storedValues(inSuite name: String) -> [String: Any] {
        var values: [String: Any] = [:]
        for (key, value) in UserDefaults.standard.persistentDomain(forName: name) ?? [:] {
            if let blob = value as? Data {
                if let payload = try? CompactBlob.decode(blob, key: key) { values[key] = payload }
            } else {
                values[key] = value
            }
        }
        return values
    }

    // MARK: Writing

    /// Writes `value` (nil removes it) unless the suite would pass its cap or the key is read-only.
    /// Returns whether it was written; a refused write changes nothing.
    @discardableResult
    public func save(_ value: Any?, forKey key: String) -> Bool {
        if let why = state.withLock({ $0.readOnly[key] }) {
            return refuse(key, "its stored value is \(why) and read-only this run")
        }
        guard let value else {
            guard super.object(forKey: key) != nil || ledger.bytes(forKey: key) != nil else { return true }
            _ = ledger.reserve(key, bytes: nil)
            state.withLock { _ = $0.opened.removeValue(forKey: key) }
            writer.removeObject(forKey: key)
            copySoon()
            saved(key)
            return true
        }
        var stored = value
        if let json = value as? Data {
            if state.withLock({ $0.opened[key] == json }), ledger.bytes(forKey: key) != nil { return true }
            stored = CompactBlob.encode(json, codec: .lzma, key: key)
        }
        guard ledger.reserve(key, bytes: SuiteSize.entry(key: key, value: stored)) else {
            return refuse(key, "the suite would pass its \(ledger.cap / 1024) KB (now \(ledger.total / 1024) KB)")
        }
        if let json = value as? Data { state.withLock { $0.opened[key] = json } }
        writer.set(stored, forKey: key)
        copySoon()
        saved(key)
        return true
    }

    private func saved(_ key: String) {
        NotificationCenter.default.post(name: Self.didSave, object: self, userInfo: ["key": key, "suite": suite])
    }

    /// A feature found the stored list under `key` unreadable (a newer list format, JSON of
    /// another shape): it reads as missing and no write replaces it this run.
    public func markUnreadable(_ key: String, why: String) {
        guard super.object(forKey: key) != nil else { return }
        state.withLock {
            $0.readOnly[key] = why
            $0.findings.append("Keep \(key) is \(why); kept as it is and read-only for this run")
        }
    }

    private func refuse(_ key: String, _ reason: String) -> Bool {
        NotificationCenter.default.post(
            name: Self.writeRefused, object: self, userInfo: ["key": key, "suite": suite, "reason": reason])
        return false
    }

    public override func set(_ value: Any?, forKey defaultName: String) { save(value, forKey: defaultName) }
    public override func removeObject(forKey defaultName: String) { save(nil, forKey: defaultName) }
    public override func set(_ value: Int, forKey defaultName: String) { save(value, forKey: defaultName) }
    public override func set(_ value: Double, forKey defaultName: String) { save(value, forKey: defaultName) }
    public override func set(_ value: Float, forKey defaultName: String) { save(value, forKey: defaultName) }
    public override func set(_ value: Bool, forKey defaultName: String) { save(value, forKey: defaultName) }
    public override func set(_ url: URL?, forKey defaultName: String) { save(url?.absoluteString, forKey: defaultName) }

    // MARK: Last good copy

    /// Writes the copy two seconds after the last write.
    private func copySoon() {
        guard copyFile != nil,
            state.withLock({ state in
                defer { state.copyPending = true }
                return !state.copyPending
            })
        else { return }
        copyQueue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.writeCopy() }
    }

    /// Writes the copy now and waits (tests, the app going to the background).
    public func flushCopy() { copyQueue.sync { writeCopy() } }

    private func writeCopy() {
        state.withLock { $0.copyPending = false }
        guard let copyFile else { return }
        // Only values that pass their check: a copy is what a damaged value is put back from.
        let domain = UserDefaults.standard.persistentDomain(forName: suite) ?? [:]
        var good: [String: Any] = [:]
        for (key, value) in domain {
            guard let blob = value as? Data else { continue }
            if (try? CompactBlob.decode(blob, key: key)) != nil { good[key] = blob }
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: good, format: .binary, options: 0)
        else { return }
        try? FileManager.default.createDirectory(
            at: copyFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: copyFile, options: .atomic)
    }

    private static func readCopy(_ file: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    /// Removes the suite and its copy (a profile deleted).
    public func removeAll() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        ledger.reset()
        state.withLock { $0 = State() }
        if let copyFile { try? FileManager.default.removeItem(at: copyFile) }
    }
}

extension UserDefaults {
    /// Writes `value` and says whether it was kept: a keep suite may refuse it (its cap, a
    /// read-only list); any other defaults always keep it.
    @discardableResult
    public func trySet(_ value: Any?, forKey key: String) -> Bool {
        if let keep = self as? KeepDefaults { return keep.save(value, forKey: key) }
        set(value, forKey: key)
        return true
    }

    /// The list stored under `key`, decoded by `decode`; nil when there is none. When a stored
    /// list does not decode, a keep suite makes it read-only for the run, so the empty list the
    /// caller starts with is never written over it.
    public func storedList<Value>(forKey key: String, decode: (Data) -> Value?) -> Value? {
        guard let data = data(forKey: key) else { return nil }
        guard let value = decode(data) else {
            (self as? KeepDefaults)?.markUnreadable(key, why: "not readable by this build")
            return nil
        }
        return value
    }
}
