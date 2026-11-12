//
//  SuiteSize.swift
//  BrowserStore
//
//  The one size guard every write to the app's suites goes through (docs/storage.md, The size
//  guard). tvOS warns at 512 KB and, in the simulator, ended the app at a 1,049,351-byte plist,
//  counted per suite and documented nowhere, so each suite has a cap of about half that and a
//  write that would pass it is refused. The cap is a guardrail with about twice the margin of
//  what was measured, not a promise about a later tvOS.
//

import Foundation
import Synchronization

/// What a suite takes as a binary plist, counted from its keys and values without making one.
/// The projection is never below what `PropertyListSerialization` gives for the same domain
/// (`SuiteSizeTests`), so a write it lets through cannot pass the cap.
public enum SuiteSize {
    /// Per key: the key's and the value's object markers and lengths, their two entries in the
    /// offset table and their two references in the dictionary, each at its widest.
    public static let perEntry = 32
    /// The plist's header, its trailer and the top dictionary's own object.
    public static let perFile = 64

    /// A value's bytes: its length for data, the UTF-8 length for an ASCII string and twice the
    /// UTF-16 length for any other (how a binary plist stores them), 9 for a number or a date, and
    /// for anything else the size of its own binary plist.
    public static func bytes(of value: Any) -> Int {
        switch value {
        case let data as Data: return data.count
        case let string as String: return bytes(of: string)
        case is NSNumber, is Date: return 9
        default:
            // An array or a dictionary: its own plist, header and trailer included, over-counts.
            guard let data = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
            else { return Int(Int32.max) }
            return data.count
        }
    }

    public static func bytes(of string: String) -> Int {
        string.utf8.allSatisfy { $0 < 0x80 } ? string.utf8.count : 2 * string.utf16.count
    }

    /// The bytes one key and its value add to a suite.
    public static func entry(key: String, value: Any) -> Int { bytes(of: key) + bytes(of: value) + perEntry }

    /// The bytes one key and a data value of `dataBytes` add to a suite.
    public static func entry(key: String, dataBytes: Int) -> Int { bytes(of: key) + dataBytes + perEntry }

    /// What a whole domain takes.
    public static func projected(_ domain: [String: Any]) -> Int {
        domain.reduce(perFile) { $0 + entry(key: $1.key, value: $1.value) }
    }
}

/// The projected size of one suite, kept up to date as it is written, and the check against its
/// cap. Thread-safe: the churn suite is written from the store's writer queue.
public final class SuiteLedger: Sendable {
    public let cap: Int
    private let sizes: Mutex<[String: Int]>

    public init(cap: Int, domain: [String: Any]) {
        self.cap = cap
        var sizes: [String: Int] = [:]
        for (key, value) in domain { sizes[key] = SuiteSize.entry(key: key, value: value) }
        self.sizes = Mutex(sizes)
    }

    /// The suite's projected size.
    public var total: Int { sizes.withLock { $0.values.reduce(SuiteSize.perFile, +) } }

    /// The bytes `key` takes now, or nil.
    public func bytes(forKey key: String) -> Int? { sizes.withLock { $0[key] } }

    /// Takes `bytes` for `key` (nil: the key goes) when the suite stays within its cap, or when the
    /// change does not make it larger (a suite an older build left past its cap can still shrink).
    /// False changes nothing.
    public func reserve(_ key: String, bytes: Int?) -> Bool {
        sizes.withLock { sizes in
            let before = sizes.values.reduce(SuiteSize.perFile, +)
            let after = before - (sizes[key] ?? 0) + (bytes ?? 0)
            guard after <= cap || after <= before else { return false }
            sizes[key] = bytes
            return true
        }
    }

    /// Forgets every key (the suite was removed).
    public func reset() { sizes.withLock { $0.removeAll() } }
}

/// One suite the store writes blobs into (the churn and add-on data suites), every write through
/// its ledger.
public final class StoreSuite: Sendable {
    public let name: String
    public let ledger: SuiteLedger

    /// Nil only for a name UserDefaults refuses (the app's own bundle id, the global domain).
    public init?(name: String, cap: Int) {
        guard UserDefaults(suiteName: name) != nil else { return nil }
        self.name = name
        ledger = SuiteLedger(cap: cap, domain: UserDefaults.standard.persistentDomain(forName: name) ?? [:])
    }

    /// Every value of the suite as stored.
    public func domain() -> [String: Any] { UserDefaults.standard.persistentDomain(forName: name) ?? [:] }

    /// Writes `blob` under `key`, or removes it for nil. False when the suite would pass its cap;
    /// the stored value then stays.
    @discardableResult
    public func write(_ blob: Data?, forKey key: String) -> Bool {
        guard ledger.reserve(key, bytes: blob.map { SuiteSize.entry(key: key, dataBytes: $0.count) }) else {
            return false
        }
        // UserDefaults is not Sendable; an instance per write is what StoreShelf does too.
        let defaults = UserDefaults(suiteName: name)
        if let blob { defaults?.set(blob, forKey: key) } else { defaults?.removeObject(forKey: key) }
        return true
    }

    /// Removes the whole suite.
    public func removeAll() {
        UserDefaults.standard.removePersistentDomain(forName: name)
        ledger.reset()
    }

    /// The bytes a suite takes as a binary plist, as the size limit is understood to count it.
    public static func measuredBytes(ofSuite name: String) -> Int {
        guard let domain = UserDefaults.standard.persistentDomain(forName: name), !domain.isEmpty else { return 0 }
        return (try? PropertyListSerialization.data(fromPropertyList: domain, format: .binary, options: 0).count) ?? 0
    }
}
