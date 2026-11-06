//
//  WebsiteData.swift
//  Browser
//
//  Where pages keep cookies, caches and site storage. Normal web views use WebKit's default
//  persistent store. Private web views share one non-persistent store, which exists only in
//  memory and is dropped when the last private tab closes.
//
//  The private store follows nebula-browser commit 3d45067 ("add private tabs with a
//  non-persistent data store"), rewritten here in Swift.
//

import Foundation

enum WebsiteData {

    /// Shared by every private web view, so a sign-in carries from one private tab to the next.
    /// It outlives a suspended tab's web view and goes only when the last private tab closes.
    private static var privateStore: WebKitWebsiteDataStore?

    /// The non-persistent store for a new private web view, or nil when this WebKit cannot
    /// give one. A caller must then make no web view at all rather than fall back to the
    /// persistent store.
    static func currentPrivateStore() -> WebKitWebsiteDataStore? {
        if let privateStore { return privateStore }
        guard let storeClass = WebKitRuntime.websiteDataStore,
            (storeClass as AnyObject).responds(to: NSSelectorFromString("nonPersistentDataStore"))
        else { return nil }
        let store = storeClass.nonPersistentDataStore()
        guard !store.isPersistent else { return nil }
        privateStore = store
        return store
    }

    /// Called when the last private tab closes. The store is dropped, so the next private tab
    /// starts with no cookies or storage. A private web view still on its way out keeps the old
    /// store alive until it goes; nothing new can reach it.
    static func discardPrivateStore() {
        privateStore = nil
    }

    /// Removes every kind of website data (cookies, caches, local storage, IndexedDB, service
    /// workers) from the persistent store. The private store is left to its tabs: it was never
    /// on disk and goes with the last private tab.
    static func clearAll() async {
        guard let storeClass = WebKitRuntime.websiteDataStore else { return }
        let store = storeClass.defaultDataStore()
        await withCheckedContinuation { continuation in
            store.removeData(ofTypes: storeClass.allWebsiteDataTypes(), modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
    }
}
