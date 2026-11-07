//
//  StoreSetup.swift
//  Browser
//
//  Opens the store in Caches once per launch (BrowserStore in the BrowserCore package) and
//  writes anything but a plain open to the diagnostics log. What lives where is in
//  docs/storage.md.
//

import BrowserCore
import BrowserStore
import Foundation

extension BrowserStore {
    /// `Library/Caches/Store/wb.store`: tvOS may delete it, and everything in it may be lost.
    static let fileURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appending(path: "Store/wb.store")

    static let shared: BrowserStore = {
        let store = BrowserStore.open(at: fileURL)
        switch store.opening {
        case .opened:
            break
        case .created:
            Diagnostics.log(.storage, "Store missing; created an empty one")
        case .recreated(let error):
            Diagnostics.log(.storage, "Store did not open; deleted and created an empty one: \(error)")
        case .inMemory(let error):
            Diagnostics.log(.storage, "Store could not be created; history and tabs stay in memory this run: \(error)")
        }
        store.onError = { Diagnostics.log(.storage, $0) }
        return store
    }()
}
