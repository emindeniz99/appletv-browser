//
//  WebsiteData.swift
//  Browser
//
//  Where pages keep cookies, caches and site storage. Normal web views share one persistent
//  store. On the Apple TV, WebKit's default store keeps localStorage and IndexedDB in memory
//  only: no Library/WebKit folder appears, and a site's data is gone after a relaunch (tvOS
//  27.2, 2026-11-07; the simulator writes it to disk). So each profile's persistent store is made
//  with the private `_WKWebsiteDataStoreConfiguration`, every folder of it in the profile's
//  Caches/Profiles/<id>/WebKit.
//  Library does not work: with the folders set there, WebKit wrote nothing and the data was
//  gone after a relaunch, as with the content rule list store (ContentBlocker). In Caches the
//  data survived a kill and relaunch; tvOS may still empty Caches. Cookies stay where WebKit
//  keeps them for the app (Library/Cookies). Without that private API it is the default store.
//  Private web views share one non-persistent store, which exists only in memory and is
//  dropped when the last private tab closes.
//
//  The private store comes from our own earlier tvOS browser work (private tabs on a
//  non-persistent data store), rewritten here in Swift.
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

    /// The store every normal web view of the active profile uses, the cookie backup reads and
    /// Clear Cookies & Website Data empties. Made once per profile switch, when first asked for;
    /// it takes Block All Cookies when it is made, before any page loads. Nil for Guest (whose
    /// tabs are all private) and for a profile whose store cannot have its own cookie file:
    /// normal tabs then fail closed, as private tabs do without a non-persistent store.
    static var persistentStore: WebKitWebsiteDataStore? {
        let storage = ProfileStorage.current
        if let made = activeStore, made.profile == storage.id { return made.store }
        let store = makePersistentStore(for: storage)
        if let store { applyCookiePolicy(to: store) }
        activeStore = (storage.id, store)
        if let store { madeStores[storage.id] = WeakStore(store: store) }
        return store
    }

    /// The active profile's store, kept until the profile is left.
    private static var activeStore: (profile: String, store: WebKitWebsiteDataStore?)?

    /// Every profile store made in this run, held weakly: a profile whose store is still alive
    /// (a web view on its way out) is not deleted until the next launch (`ProfileRemoval`).
    private struct WeakStore {
        weak var store: WebKitWebsiteDataStore?
    }
    private static var madeStores: [String: WeakStore] = [:]

    /// Leaving a profile: the app lets go of its store and of the private store, so WebKit can
    /// close both once the last web view of the profile is gone.
    static func releaseStores() {
        activeStore = nil
        privateStore = nil
    }

    /// Whether a profile's store was made in this run: WebKit's data store machinery is up.
    static var hasMadeStore: Bool { !madeStores.isEmpty }

    /// Each profile's store: its own folders and its own cookie file (`ProfileStorage`). Without
    /// the cookie file a configured store would use WebKit's default cookie storage, shared by
    /// every store (measured), so none is made without it; nor with any other folder outside the
    /// profile's (`StoreFolders`). Only when this WebKit lacks the private configuration does the
    /// default profile fall back to WebKit's default store (pages still load; site storage may
    /// not survive a relaunch); other profiles then fail closed.
    private static func makePersistentStore(for storage: ProfileStorage) -> WebKitWebsiteDataStore? {
        guard !storage.isGuest, let storeClass = WebKitRuntime.websiteDataStore else { return nil }
        guard WebKitRuntime.canMakeProfileStores,
            let (configurationClass, customStore) = WebKitRuntime.websiteDataStoreConfiguration,
            let base = storage.webKitFolder, let data = storage.siteDataFolder,
            let networkCache = storage.networkCacheFolder,
            let cacheStorage = storage.cacheStorageFolder, let cookieFile = storage.cookieFile
        else {
            guard storage.isDefault else {
                Diagnostics.log(.storage, "This WebKit cannot keep a profile's data apart; its normal tabs stay closed")
                return nil
            }
            Diagnostics.log(.storage, "Using WebKit's default data store: site storage may not survive a relaunch")
            return storeClass.defaultDataStore()
        }
        // Every folder in the profile's: with the plain `init` the HSTS hosts, HTTP/3 hints and
        // tracking prevention's records went to WebKit's default folders, shared by every
        // profile (docs/bugs/2026-11-12-profiles-share-webkit-folders.md). The folders set below
        // keep the places earlier builds used.
        let configuration = configurationClass.init(directory: base)
        configuration.setGeneralStorageDirectory(data.appending(path: "Default", directoryHint: .isDirectory))
        configuration.setWebStorageDirectory(data.appending(path: "LocalStorage", directoryHint: .isDirectory))
        configuration.setIndexedDBDatabaseDirectory(data.appending(path: "IndexedDB", directoryHint: .isDirectory))
        configuration.setServiceWorkerRegistrationDirectory(
            data.appending(path: "ServiceWorkers", directoryHint: .isDirectory))
        configuration.setCacheStorageDirectory(cacheStorage)
        configuration.setNetworkCacheDirectory(networkCache)
        guard let cookies = (configuration as AnyObject) as? WebKitCookieStorageFile else { return nil }
        try? FileManager.default.createDirectory(
            at: cookieFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        cookies.setCookieStorageFile(cookieFile)
        let strays = StoreFolders.strays(folders(of: configuration), base: base, cookieFile: cookieFile)
        guard strays.isEmpty else {
            Diagnostics.log(
                .storage,
                "A profile's store would share \(strays.joined(separator: ", ")) with other profiles; its normal tabs stay closed"
            )
            return nil
        }
        let store = customStore.init(configuration: configuration)
        guard let store = store as? WebKitWebsiteDataStore, store.isPersistent else {
            Diagnostics.log(.storage, "The configured data store is not persistent; normal tabs stay closed")
            return nil
        }
        return store
    }

    /// The folders and the cookie file `configuration` names, by getter (`StoreFolders`), those
    /// this WebKit has.
    private static func folders(of configuration: WebKitWebsiteDataStoreConfiguration) -> [String: URL] {
        var folders: [String: URL] = [:]
        for getter in StoreFolders.getters + [StoreFolders.cookieFileGetter] {
            let selector = NSSelectorFromString(getter)
            guard configuration.responds(to: selector),
                let url = configuration.perform(selector)?.takeUnretainedValue() as? URL
            else { continue }
            folders[getter] = url
        }
        return folders
    }

    /// Deleting profile `id` (`ProfileRemoval`), which is not the active one: its store is made
    /// on its folders, WebKit removes every kind of data from it, and the app lets go of it.
    /// The private types too: WebKit opens tracking prevention's database on a queue of its own, and
    /// without its type it answered before that. On a busy device the database, and the profile's
    /// folder with it, was then made again after the folder had gone
    /// (docs/bugs/2026-12-24-deleted-profiles-folder-comes-back.md).
    /// True when no reference to a store of that profile is left, so its folders may go.
    static func removeData(ofProfile id: String) async -> Bool {
        guard id != ProfileStorage.current.id, let storeClass = WebKitRuntime.websiteDataStore else { return false }
        do {
            let storage = ProfileStorage(id: id)
            guard let store = madeStores[id]?.store ?? makePersistentStore(for: storage) else { return true }
            madeStores[id] = WeakStore(store: store)
            await withCheckedContinuation { continuation in
                store.removeData(ofTypes: everyType(storeClass), modifiedSince: .distantPast) {
                    continuation.resume()
                }
            }
        }
        // The app's last reference went with the scope above; WebKit lets go of the store once
        // its last callback has returned. Wait a little for that, never for long.
        for _ in 0..<10 where madeStores[id]?.store != nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return madeStores[id]?.store == nil
    }

    /// The stores WebKit keeps by identifier; nil when it does not say within 5 seconds.
    static func identifierStores() async -> [UUID]? {
        guard let stores = WebKitRuntime.identifierDataStores else { return nil }
        var listed: [UUID]?
        let fetch = Task {
            listed = await withCheckedContinuation { continuation in
                stores.fetchAllDataStoreIdentifiers { continuation.resume(returning: $0) }
            }
        }
        // A cancelled wait cannot interrupt a WebKit callback; the answer is dropped instead.
        guard await Deadline.wait(for: fetch, atMost: .seconds(5)) else { return nil }
        return listed
    }

    /// Removes a store WebKit keeps by identifier (the profiles probe's), never one in use.
    /// Returns WebKit's error, nil when it went.
    static func removeIdentifierStore(_ identifier: UUID, from stores: WebKitIdentifierDataStores.Type) async
        -> String?
    {
        await withCheckedContinuation { continuation in
            stores.removeDataStore(forIdentifier: identifier) { error in
                continuation.resume(returning: error.map { "\($0)" })
            }
        }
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

    /// Every type of website data this WebKit can remove: its public list and, where it has them,
    /// the private types for the HSTS hosts, the HTTP/3 hints, tracking prevention's records and
    /// Private Click Measurement's (`WebKitRuntime.privateDataTypes`).
    private static func everyType(_ storeClass: WebKitWebsiteDataStore.Type) -> Set<String> {
        storeClass.allWebsiteDataTypes().union(WebKitRuntime.privateDataTypes)
    }

    /// Removes every kind of website data (cookies, caches, local storage, IndexedDB, service
    /// workers, the HSTS hosts, HTTP/3 hints, tracking prevention's and Private Click
    /// Measurement's records) from the persistent store. The private store is left to its tabs: it was never on disk and goes with the last
    /// private tab.
    static func clearAll() async {
        guard let storeClass = WebKitRuntime.websiteDataStore, let store = persistentStore else { return }
        let types = everyType(storeClass)
        let before = await privateRecordCount(in: store)
        await withCheckedContinuation { continuation in
            store.removeData(ofTypes: types, modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
        if let before, let after = await privateRecordCount(in: store) {
            Diagnostics.log(
                .storage, "Cleared \(PrivateWebsiteDataTypes.held): \(before) sites before, \(after) after")
        }
        forgetTabSessionStorage()
    }

    /// How many sites have data of the private types (HSTS hosts, HTTP/3 hints, tracking
    /// prevention's and Private Click Measurement's records) in `store`, for the log line that shows the clear reached them (a
    /// count, no site). Nil when this WebKit cannot list records or has none of the private types.
    private static func privateRecordCount(in store: WebKitWebsiteDataStore) async -> Int? {
        let types = WebKitRuntime.privateDataTypes
        guard !types.isEmpty, WebKitRuntime.canClearSiteData,
            let records = (store as AnyObject) as? WebKitWebsiteDataRecords
        else { return nil }
        return await withCheckedContinuation { continuation in
            records.fetchDataRecords(ofTypes: types) { continuation.resume(returning: $0.count) }
        }
    }

    /// Ends the app's network process, which closes every connection WebKit keeps open, for
    /// every store: private tabs lose their sign-ins, as their cookies live in that process.
    /// False when this WebKit cannot, or there is no store to ask.
    static func endNetworkProcess() -> Bool {
        guard WebKitRuntime.canEndNetworkProcess,
            let store = ((persistentStore ?? privateStore) as AnyObject?) as? WebKitNetworkProcessEnd
        else { return false }
        store.terminateNetworkProcess()
        return true
    }

    /// Whether the profile's store holds an HSTS record for `host`'s site (WebKit names its records
    /// by registrable domain, `SiteDataMatch`), for Visit This Website Anyway
    /// (`CertificateSession.knownHSTS`). Nil when this WebKit cannot list records or lacks the
    /// HSTS type (`WebKitRuntime.privateDataTypes`), or there is no store: the caller refuses.
    static func hasHSTSRecord(forHost host: String) async -> Bool? {
        let type = "_WKWebsiteDataTypeHSTSCache"
        guard WebKitRuntime.canClearSiteData, WebKitRuntime.privateDataTypes.contains(type),
            let store = persistentStore, let records = (store as AnyObject) as? WebKitWebsiteDataRecords
        else { return nil }
        return await withCheckedContinuation { continuation in
            records.fetchDataRecords(ofTypes: [type]) { all in
                continuation.resume(
                    returning: all.contains { record in
                        guard let record = record as? WebKitWebsiteDataRecord else { return false }
                        return SiteDataMatch.matches(displayName: record.displayName, site: host)
                    })
            }
        }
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
    /// IndexedDB, service workers, the HSTS hosts, HTTP/3 hints, tracking prevention's and Private
    /// Click Measurement's records) that WebKit keeps for `site`, its parent domain and its
    /// subdomains (`SiteDataMatch`), from the persistent store, or from the private store for a
    /// private tab, never the other. Tracking prevention's records are kept per site too (the
    /// site's last user interaction, the third parties it loaded), and so are the ad clicks whose
    /// source or destination is the site; both say the site was visited and go with its other
    /// data. Returns how many of WebKit's records went; nil when this WebKit cannot list them or
    /// there is no such store.
    static func clear(site: String, isPrivate: Bool) async -> Int? {
        guard WebKitRuntime.canClearSiteData, let storeClass = WebKitRuntime.websiteDataStore,
            let store = isPrivate ? privateStore : persistentStore,
            let records = (store as AnyObject) as? WebKitWebsiteDataRecords
        else { return nil }
        let types = everyType(storeClass)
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
