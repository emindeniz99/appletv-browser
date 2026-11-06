//
//  WebsiteData.swift
//  Browser
//
//  Where pages keep cookies, caches and site storage. Normal web views use WebKit's default
//  persistent store. Private web views share one non-persistent store, which exists only in
//  memory and is dropped when the last private web view goes away.
//
//  The private store follows nebula-browser commit 3d45067 ("add private tabs with a
//  non-persistent data store"), rewritten here in Swift.
//

import Foundation

enum WebsiteData {

    /// Shared by every private web view, so a sign-in carries from one private tab to the next.
    private static var privateStore: WebKitWebsiteDataStore?
    private static var privateViewCount = 0

    /// The non-persistent store for a new private web view, or nil when this WebKit cannot
    /// give one. A caller must then make no web view at all rather than fall back to the
    /// persistent store. Pair every non-nil result with `releasePrivateStore()`.
    static func acquirePrivateStore() -> WebKitWebsiteDataStore? {
        if privateStore == nil {
            guard let storeClass = WebKitRuntime.websiteDataStore,
                (storeClass as AnyObject).responds(to: NSSelectorFromString("nonPersistentDataStore"))
            else { return nil }
            let store = storeClass.nonPersistentDataStore()
            guard !store.isPersistent else { return nil }
            privateStore = store
        }
        privateViewCount += 1
        return privateStore
    }

    /// Called when a private web view goes away. After the last one the store is dropped, so
    /// the next private tab starts with no cookies or storage.
    static func releasePrivateStore() {
        privateViewCount = max(0, privateViewCount - 1)
        if privateViewCount == 0 { privateStore = nil }
    }

    /// Removes every kind of website data (cookies, caches, local storage, IndexedDB, service
    /// workers) from the persistent store, and from the private store while one exists.
    static func clearAll() async {
        guard let storeClass = WebKitRuntime.websiteDataStore else { return }
        let types = storeClass.allWebsiteDataTypes()
        for store in [storeClass.defaultDataStore(), privateStore].compactMap({ $0 }) {
            await withCheckedContinuation { continuation in
                store.removeData(ofTypes: types, modifiedSince: .distantPast) { continuation.resume() }
            }
        }
    }
}
