//
//  StoreShelf.swift
//  BrowserStore
//
//  Where a profile's store keeps its blobs: `suiteCount` UserDefaults suites of its own, each held
//  under `suiteCapacity` of blobs. tvOS warns at 512 KB and ends the app at 1 MB per suite (the
//  simulator, 2026-11-10: two suites of 600 KB lived, one of 1.2 MB was ended; docs/storage.md), so
//  spreading the blobs over several suites lets one profile's store pass what a single suite holds.
//  `StoreBudget` decides how much the store may take in all; if the TV shows the 1 MB counts for
//  the whole app, its `appWide` rule holds every suite of the app under one total.
//

import Foundation
import Synchronization

public final class StoreShelf: Sendable {
    /// Suites per profile store.
    public static let suiteCount = 4
    /// Blob bytes a suite takes before the next blob goes to another: under the 512 KB warning,
    /// with room for the plist's own overhead.
    public static let suiteCapacity = 450 * 1024
    /// A single blob larger than a suite's capacity still goes into an empty suite up to this;
    /// past it, it is not written at all (the budget trims before that).
    public static let blobLimit = 800 * 1024

    public let suiteNames: [String]

    private struct State {
        /// Blob name to the suite that holds it.
        var placement: [String: Int] = [:]
        /// Blob name to its stored bytes, key included.
        var sizes: [String: Int] = [:]
    }

    private let state = Mutex(State())

    public init(suiteNames: [String]) {
        self.suiteNames = suiteNames
    }

    /// The bytes the store takes in all its suites.
    public var storedBytes: Int { state.withLock { $0.sizes.values.reduce(0, +) } }

    /// Blob name to stored bytes.
    public var sizes: [String: Int] { state.withLock { $0.sizes } }

    /// Every blob of every suite. A key in two suites (a write cut short between its add and its
    /// removal) keeps the later suite's.
    func loadAll() -> [String: Data] {
        var blobs: [String: Data] = [:]
        var fresh = State()
        for (index, suite) in suiteNames.enumerated() {
            let domain = UserDefaults.standard.persistentDomain(forName: suite) ?? [:]
            for (key, value) in domain {
                guard let data = value as? Data else { continue }
                if let earlier = fresh.placement[key] {
                    UserDefaults(suiteName: suiteNames[earlier])?.removeObject(forKey: key)
                }
                blobs[key] = data
                fresh.placement[key] = index
                fresh.sizes[key] = Self.storedSize(key, data)
            }
        }
        state.withLock { $0 = fresh }
        return blobs
    }

    /// Every blob of every suite, without taking them as this shelf's: for reading a store another
    /// part of the app may have open.
    func loadAllReadOnly() -> [String: Data] {
        var blobs: [String: Data] = [:]
        for suite in suiteNames {
            for (key, value) in UserDefaults.standard.persistentDomain(forName: suite) ?? [:] {
                if let data = value as? Data { blobs[key] = data }
            }
        }
        return blobs
    }

    /// Writes `blob` under `name`, or removes it when nil. It stays in its suite while that suite
    /// has room, else goes to the first that has; false when no suite has room (nothing changed).
    @discardableResult
    func write(_ name: String, _ blob: Data?) -> Bool {
        let target: (old: Int?, new: Int?)? = state.withLock { state in
            let old = state.placement[name]
            guard let blob else {
                state.placement[name] = nil
                state.sizes[name] = nil
                return (old, nil)
            }
            let size = Self.storedSize(name, blob)
            var used = Array(repeating: 0, count: suiteNames.count)
            for (key, suite) in state.placement where key != name { used[suite] += state.sizes[key] ?? 0 }
            let order = (old.map { [$0] } ?? []) + suiteNames.indices.filter { $0 != old }
            let fits =
                order.first { used[$0] + size <= Self.suiteCapacity }
                ?? order.first { used[$0] == 0 && size <= Self.blobLimit }
            guard let fits else { return nil }
            state.placement[name] = fits
            state.sizes[name] = size
            return (old, fits)
        }
        guard let target else { return false }
        if let new = target.new { UserDefaults(suiteName: suiteNames[new])?.set(blob, forKey: name) }
        if let old = target.old, old != target.new {
            UserDefaults(suiteName: suiteNames[old])?.removeObject(forKey: name)
        }
        return true
    }

    /// Removes every suite (Clear History of a store being deleted, a profile deleted).
    public func removeAll() {
        for suite in suiteNames { UserDefaults.standard.removePersistentDomain(forName: suite) }
        state.withLock { $0 = State() }
    }

    /// A blob's bytes in a binary plist: the data, its key, and a few bytes of offsets and markers.
    static func storedSize(_ key: String, _ data: Data) -> Int { data.count + key.utf8.count + 16 }

    /// The bytes a suite takes as a binary plist, the way the size limit is understood to count it.
    public static func measuredBytes(ofSuite name: String) -> Int {
        guard let domain = UserDefaults.standard.persistentDomain(forName: name), !domain.isEmpty else { return 0 }
        return (try? PropertyListSerialization.data(fromPropertyList: domain, format: .binary, options: 0).count) ?? 0
    }
}

/// How much a profile's store may keep.
public struct StoreBudget: Sendable {
    public enum Rule: Sendable, Equatable {
        /// tvOS counts its limits per suite (the simulator, 2026-11-10): the store may fill its
        /// own suites.
        case perSuite
        /// tvOS counts the 1 MB for the whole app: every suite of the app, the store's of every
        /// profile included, stays under `appWideTotal`, and the stores share what the rest leave
        /// in proportion to what each holds.
        case appWide
    }

    public static let appWideTotal = 900 * 1024

    public var rule: Rule
    /// For `appWide`: the bytes of every suite of the app except this store's (`rest`), and of that
    /// the other profiles' stores (`otherStores`), measured as they are stored.
    public var measureOthers: @Sendable () -> (rest: Int, otherStores: Int)

    public init(rule: Rule, measureOthers: @escaping @Sendable () -> (rest: Int, otherStores: Int) = { (0, 0) }) {
        self.rule = rule
        self.measureOthers = measureOthers
    }

    public static let perSuite = StoreBudget(rule: .perSuite)

    /// What the store may keep when it would hold `own` bytes.
    public func allowance(own: Int) -> Int {
        switch rule {
        case .perSuite:
            return StoreShelf.suiteCount * StoreShelf.suiteCapacity
        case .appWide:
            let others = measureOthers()
            let fixed = max(0, others.rest - others.otherStores)
            let room = max(0, Self.appWideTotal - fixed)
            guard own + others.otherStores > room else { return room - others.otherStores }
            // Over: each store gets the room in proportion to what it holds.
            return Int(Double(room) * Double(own) / Double(max(1, own + others.otherStores)))
        }
    }
}
