//
//  StoreShelf.swift
//  BrowserStore
//
//  Where the copy of a profile's add-on code keeps its blobs (`FileVault`): several UserDefaults
//  suites of its own, each held under `suiteCapacity` by the size guard (`SuiteSize`). tvOS warns
//  at 512 KB and ends the app at 1 MB per suite (the simulator, 2026-11-10: two suites of 600 KB
//  lived, one of 1.2 MB was ended; docs/storage.md), so spreading the blobs over several suites
//  lets the copy hold more than one suite does.
//

import Foundation
import Synchronization

public final class StoreShelf: Sendable {
    /// What a suite may take, as `SuiteSize` projects it, before the next blob goes to another.
    public static let suiteCapacity = 450 * 1024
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
            for index in used.indices { used[index] += SuiteSize.perFile }
            let order = (old.map { [$0] } ?? []) + suiteNames.indices.filter { $0 != old }
            guard let fits = order.first(where: { used[$0] + size <= Self.suiteCapacity }) else { return nil }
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

    /// A blob's bytes in a binary plist, as the size guard counts them.
    static func storedSize(_ key: String, _ data: Data) -> Int { SuiteSize.entry(key: key, dataBytes: data.count) }
}
