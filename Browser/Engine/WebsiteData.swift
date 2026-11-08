//
//  WebsiteData.swift
//  Browser
//
//  Where pages keep cookies, caches and site storage. Normal web views share one persistent
//  store. On the Apple TV, WebKit's default store keeps localStorage and IndexedDB in memory
//  only: no Library/WebKit folder appears, and a site's data is gone after a relaunch (tvOS
//  27.2, 2026-11-07; the simulator writes it to disk). So the persistent store is made with the
//  private `_WKWebsiteDataStoreConfiguration`, its site storage in Caches/WebKit/WebsiteData.
//  Library does not work: with the folders set there, WebKit wrote nothing and the data was
//  gone after a relaunch, as with the content rule list store (ContentBlocker). In Caches the
//  data survived a kill and relaunch; tvOS may still empty Caches. Cookies stay where WebKit
//  keeps them for the app (Library/Cookies). Without that private API it is the default store.
//  Private web views share one non-persistent store, which exists only in memory and is
//  dropped when the last private tab closes.
//
//  The private store follows nebula-browser commit 3d45067 ("add private tabs with a
//  non-persistent data store"), rewritten here in Swift.
//

import BrowserCore
import BrowserStore
import Foundation

extension Notification.Name {
    /// Website data was cleared, all of it or one site's: tabs drop the session storage they keep
    /// for the next relaunch (`TabHistory`).
    static let websiteDataDidClear = Notification.Name("WBWebsiteDataDidClear")
}

enum WebsiteData {

    /// The store every normal web view uses, the cookie backup reads and Clear Cookies & Website
    /// Data empties. It takes Block All Cookies when it is made, before any page loads.
    static let persistentStore: WebKitWebsiteDataStore? = {
        let store = makePersistentStore()
        if let store { applyCookiePolicy(to: store) }
        return store
    }()

    private static func makePersistentStore() -> WebKitWebsiteDataStore? {
        guard let storeClass = WebKitRuntime.websiteDataStore else { return nil }
        let fileManager = FileManager.default
        guard let (configurationClass, customStore) = WebKitRuntime.websiteDataStoreConfiguration,
            let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
        else {
            Diagnostics.log(.storage, "Using WebKit's default data store: site storage may not survive a relaunch")
            return storeClass.defaultDataStore()
        }
        let data = caches.appending(path: "WebKit/WebsiteData", directoryHint: .isDirectory)
        let webKitCaches = caches.appending(path: "WebKit", directoryHint: .isDirectory)
        let configuration = configurationClass.init()
        configuration.setGeneralStorageDirectory(data.appending(path: "Default", directoryHint: .isDirectory))
        configuration.setWebStorageDirectory(data.appending(path: "LocalStorage", directoryHint: .isDirectory))
        configuration.setIndexedDBDatabaseDirectory(data.appending(path: "IndexedDB", directoryHint: .isDirectory))
        configuration.setServiceWorkerRegistrationDirectory(
            data.appending(path: "ServiceWorkers", directoryHint: .isDirectory))
        configuration.setCacheStorageDirectory(
            webKitCaches.appending(path: "CacheStorage", directoryHint: .isDirectory))
        configuration.setNetworkCacheDirectory(
            webKitCaches.appending(path: "NetworkCache", directoryHint: .isDirectory))
        let store = customStore.init(configuration: configuration)
        guard let store = store as? WebKitWebsiteDataStore, store.isPersistent else {
            Diagnostics.log(.storage, "The configured data store is not persistent; using WebKit's default one")
            return storeClass.defaultDataStore()
        }
        return store
    }

    /// Settings > Block All Cookies, on both stores. WebKit's cookie policy is per store, not per
    /// site: with it on, no response or script can set a cookie (measured in the simulator,
    /// docs/privacy.md). Called when the setting changes; each store also takes it when made.
    static func applyCookiePolicy() {
        for store in [persistentStore, privateStore].compactMap({ $0 }) { applyCookiePolicy(to: store) }
    }

    private static func applyCookiePolicy(to store: WebKitWebsiteDataStore) {
        guard WebKitRuntime.canBlockCookies,
            let cookies = (store.httpCookieStore as AnyObject) as? WebKitHTTPCookiePolicy
        else { return }
        // WKCookiePolicyDisallow is 1, WKCookiePolicyAllow 0.
        cookies.setCookiePolicy(BrowserSettings.shared.blockAllCookies ? 1 : 0, completionHandler: nil)
    }

    /// Shared by every private web view, so a sign-in carries from one private tab to the next.
    /// It outlives a suspended tab's web view and goes only when the last private tab closes.
    private static var privateStore: WebKitWebsiteDataStore?

    /// The non-persistent store for a new private web view, or nil when this WebKit cannot
    /// give one. A caller must then make no web view at all rather than fall back to the
    /// persistent store.
    static func currentPrivateStore() -> WebKitWebsiteDataStore? {
        if let privateStore { return privateStore }
        guard let store = WebKitRuntime.websiteDataStore?.nonPersistentDataStore?(), !store.isPersistent else {
            return nil
        }
        privateStore = store
        applyCookiePolicy(to: store)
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
        guard let storeClass = WebKitRuntime.websiteDataStore, let store = persistentStore else { return }
        await withCheckedContinuation { continuation in
            store.removeData(ofTypes: storeClass.allWebsiteDataTypes(), modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
        forgetTabSessionStorage()
    }

    /// Settings > Clear Cache: only WebKit's caches (`WebsiteCaches`) from the persistent store.
    /// Cookies, site storage and the tabs' saved session storage stay, so sites stay signed in,
    /// and so does the Keychain copy of the cookies. The private store is left to its tabs.
    static func clearCaches() async {
        guard let storeClass = WebKitRuntime.websiteDataStore, let store = persistentStore else { return }
        let types = WebsiteCaches.types(in: storeClass.allWebsiteDataTypes())
        guard !types.isEmpty else { return }
        await withCheckedContinuation { continuation in
            store.removeData(ofTypes: types, modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
    }

    /// The tabs' saved session storage is website data too, whichever site it holds.
    private static func forgetTabSessionStorage() {
        BrowserStore.shared.removeTabSessionStorage()
        NotificationCenter.default.post(name: .websiteDataDidClear, object: nil)
    }

    /// This Site > Clear Site Data: removes every kind of data (cookies, caches, local storage,
    /// IndexedDB, service workers) that WebKit keeps for `site`, its parent domain and its
    /// subdomains (`SiteDataMatch`), from the persistent store, or from the private store for a
    /// private tab, never the other. Returns how many of WebKit's records went; nil when this
    /// WebKit cannot list them or there is no such store.
    static func clear(site: String, isPrivate: Bool) async -> Int? {
        guard WebKitRuntime.canClearSiteData, let storeClass = WebKitRuntime.websiteDataStore,
            let store = isPrivate ? privateStore : persistentStore,
            let records = (store as AnyObject) as? WebKitWebsiteDataRecords
        else { return nil }
        let types = storeClass.allWebsiteDataTypes()
        if !isPrivate { forgetTabSessionStorage() }
        return await withCheckedContinuation { continuation in
            records.fetchDataRecords(ofTypes: types) { all in
                let matching = all.filter { record in
                    guard let record = record as? WebKitWebsiteDataRecord else { return false }
                    return SiteDataMatch.matches(displayName: record.displayName, site: site)
                }
                guard !matching.isEmpty else {
                    continuation.resume(returning: 0)
                    return
                }
                let count = matching.count
                records.removeData(ofTypes: types, for: matching) { continuation.resume(returning: count) }
            }
        }
    }
}
