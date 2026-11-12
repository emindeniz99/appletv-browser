//
//  StoreSetup.swift
//  Browser
//
//  Opens the profile's store (BrowserStore in the BrowserCore package) once per profile opening,
//  and writes what its load found to the diagnostics log: per list, its rows, size and decode
//  time, and any blob it kept as it is because it did not read. What lives where is in
//  docs/storage.md.
//

import BrowserCore
import BrowserStore
import Foundation

extension BrowserStore {
    /// The active profile's store (`ProfileContext`).
    static var shared: BrowserStore { ProfileContext.current.store }

    /// The store of a profile, in its churn and add-on data suites (`ProfileStorage.storeSuites`);
    /// Guest's lives in memory only.
    static func opened(for storage: ProfileStorage) -> BrowserStore {
        guard let suites = storage.storeSuites else { return BrowserStore.inMemory() }
        let start = ContinuousClock.now
        let store = BrowserStore.shared(suites: suites)
        let opened = ContinuousClock.now - start
        store.onError = { Diagnostics.log(.storage, $0) }
        // `-WBHistoryMergeAt <n>`: history merges hot into cold at n pages (docs/testing.md).
        let mergeAt = UserDefaults.standard.integer(forKey: "WBHistoryMergeAt")
        if mergeAt > 0 { store.mergeAt = mergeAt }
        store.whenHistoryLoaded { [weak store] in
            guard let store else { return }
            let total = ContinuousClock.now - start
            let sizes = "\((store.storedBytes + 1023) / 1024) KB"
            switch store.opening {
            case .opened:
                Diagnostics.log(
                    .storage,
                    "Store opened in \(opened.milliseconds) ms, history in \(total.milliseconds) ms; \(sizes): \(store.loadReport)"
                )
            case .created:
                Diagnostics.log(.storage, "Store empty; created")
            case .repaired(let kept):
                Diagnostics.log(
                    .storage,
                    "Store kept \(kept.count) blobs that did not read, read-only for this run: "
                        + "\(kept.joined(separator: ", ")); \(sizes): \(store.loadReport)")
            }
        }
        return store
    }
}

extension Duration {
    fileprivate var milliseconds: Int {
        Int(components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000)
    }
}
