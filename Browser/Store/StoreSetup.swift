//
//  StoreSetup.swift
//  Browser
//
//  Opens the profile's store (BrowserStore in the BrowserCore package) once per profile opening,
//  and writes what its load found to the diagnostics log: per kind of blob, its rows, size and
//  decode time, and any blob it skipped. What lives where is in docs/storage.md.
//

import BrowserCore
import BrowserStore
import Foundation

extension BrowserStore {
    /// The active profile's store (`ProfileContext`).
    static var shared: BrowserStore { ProfileContext.current.store }

    /// The store of a profile, in its store suites (`ProfileStorage.storeShelf`); Guest's lives
    /// in memory only.
    static func opened(for storage: ProfileStorage) -> BrowserStore {
        guard let shelf = storage.storeShelf else { return BrowserStore.inMemory() }
        let start = ContinuousClock.now
        let store = BrowserStore.shared(shelf: shelf, budget: StoreBudgetRule.current)
        let opened = ContinuousClock.now - start
        store.onError = { Diagnostics.log(.storage, $0) }
        store.whenHistoryLoaded { [weak store] in
            guard let store else { return }
            let total = ContinuousClock.now - start
            let sizes = "\((store.storedBytes + 1023) / 1024) KB in \(store.storedSizes.count) blobs"
            switch store.opening {
            case .opened:
                Diagnostics.log(
                    .storage,
                    "Store opened in \(opened.milliseconds) ms, history in \(total.milliseconds) ms; \(sizes): \(store.loadReport)"
                )
            case .created:
                Diagnostics.log(.storage, "Store empty; created")
            case .repaired(let skipped):
                Diagnostics.log(
                    .storage,
                    "Store skipped \(skipped.count) damaged blobs: \(skipped.joined(separator: ", ")); \(sizes): \(store.loadReport)"
                )
            }
        }
        return store
    }
}

/// Which `StoreBudget` rule the stores follow. Per suite, as the tvOS 27.2 simulator counts both
/// limits (2026-11-10, docs/storage.md); `-WBStoreBudgetAppWide YES` switches to the rule for a
/// system that counts the 1 MB for the whole app, until the TV has answered.
enum StoreBudgetRule {
    @MainActor static var current: StoreBudget {
        guard UserDefaults.standard.bool(forKey: "WBStoreBudgetAppWide") else { return .perSuite }
        let profiles = Profiles.shared.list.profiles.map(\.id)
        let active = ProfileStorage.current.id
        let bundleID = ProfileStorage.bundleID
        let addOnSuites = AddOnCopy.suiteCount
        return StoreBudget(rule: .appWide) {
            // Every suite of the app as stored: the device's, each profile's own and its add-on
            // copy's, each store's.
            var rest = StoreShelf.measuredBytes(ofSuite: bundleID)
            var otherStores = 0
            for id in profiles {
                let paths = ProfilePaths(id: id)
                rest += StoreShelf.measuredBytes(ofSuite: paths.suiteName(bundleID: bundleID))
                for suite in paths.addOnSuiteNames(bundleID: bundleID, count: addOnSuites) {
                    rest += StoreShelf.measuredBytes(ofSuite: suite)
                }
                guard id != active else { continue }
                for suite in paths.storeSuiteNames(bundleID: bundleID, count: StoreShelf.suiteCount) {
                    otherStores += StoreShelf.measuredBytes(ofSuite: suite)
                }
            }
            return (rest + otherStores, otherStores)
        }
    }
}

extension Duration {
    fileprivate var milliseconds: Int {
        Int(components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000)
    }
}
