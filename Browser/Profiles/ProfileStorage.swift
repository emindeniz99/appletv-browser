//
//  ProfileStorage.swift
//  Browser
//
//  The one place the app's own data for a profile is kept (docs/design/profiles.md, "Room for
//  encryption later"). Feature code never picks a UserDefaults suite, a store file, a folder in
//  Caches or a Keychain service for profile data itself: it asks `ProfileStorage.current`. So
//  encrypting a profile's data later means changing this object (a key derived from the PIN
//  wrapping what it hands out), not every feature. What WebKit writes (cookies, site storage,
//  caches) it writes itself, from the folders named here.
//
//  Device-wide data (the profiles list, the phone remote's pairing, the fetched block lists, the
//  install marker) lives in `ProfileStorage.device`, the standard suite. Every profile, the
//  default one included, has the same layout (`ProfilePaths`): the app is unreleased, and the
//  owner chose a clean layout over keeping the data of builds before profiles (2026-11-08).
//

import BrowserCore
import BrowserStore
import Foundation
import Security

@MainActor
final class ProfileStorage {
    /// The active profile's storage. Set by `ProfileContext.activate` before anything reads it;
    /// until then the default profile's.
    private(set) static var current = ProfileStorage(id: Profile.defaultID)

    /// The device's store: the profiles list and its switches, the phone remote's switches and
    /// paired phones, the block lists' fetch state, as `PreferenceRecord`s (docs/storage.md,
    /// Preferences). Opened at the first read, which is the launch's first.
    static let deviceStore = BrowserStore.shared(
        shelf: StoreShelf(
            suiteNames: ProfilePaths.deviceStoreSuiteNames(bundleID: bundleID, count: StoreShelf.suiteCount)))

    /// Device-wide data: never a profile's.
    static var device: UserDefaults { deviceStore.defaults }

    static let bundleID = Bundle.main.bundleIdentifier ?? "local.appletvbrowser"

    let id: String
    let paths: ProfilePaths
    /// The profile's store: history, tabs, videos, add-on values, and its preferences. Memory for
    /// Guest.
    private(set) lazy var store: BrowserStore = BrowserStore.opened(for: self)

    /// The profile's settings, bookmarks, per-site lists and installed add-ons' records: the
    /// store's preferences (`StoreDefaults`), memory for Guest. Made with the store, so a read
    /// always finds what the store holds.
    private(set) lazy var defaults: UserDefaults = isGuest ? VolatileDefaults() : store.defaults

    var isGuest: Bool { id == Profile.guestID }
    var isDefault: Bool { id == Profile.defaultID }

    init(id: String) {
        self.id = id
        paths = ProfilePaths(id: id)
    }

    static func activate(_ storage: ProfileStorage) { current = storage }

    private static let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    private static let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first

    /// A path under Caches for this profile; nil for Guest, which writes no file.
    private func caches(_ relative: String, directory: Bool) -> URL? {
        guard !isGuest else { return nil }
        return Self.caches?.appending(path: relative, directoryHint: directory ? .isDirectory : .notDirectory)
    }

    /// The store's suites (history, the tab session, video positions, subtitle delays and files,
    /// script storage); nil for Guest, whose store is memory only.
    var storeShelf: StoreShelf? {
        guard !isGuest else { return nil }
        return StoreShelf(suiteNames: paths.storeSuiteNames(bundleID: Self.bundleID, count: StoreShelf.suiteCount))
    }
    /// The copy of the add-on code in UserDefaults (`FileVault`, docs/storage.md, Add-on code); nil
    /// for Guest, which installs nothing.
    private(set) lazy var addOnVault: FileVault? = {
        guard let userscripts = userscriptsFolder, let extensions = extensionsFolder else { return nil }
        return FileVault(
            shelf: StoreShelf(suiteNames: paths.addOnSuiteNames(bundleID: Self.bundleID, count: AddOnCopy.suiteCount)),
            roots: [
                .init(prefix: AddOnCopy.userscripts, folder: userscripts),
                .init(prefix: AddOnCopy.extensions, folder: extensions),
            ], share: AddOnCopy.share)
    }()
    private var restoredAddOns = false

    /// Puts back the add-on code a purge of Caches took, once per opening of the profile, before a
    /// library reads it.
    func restoreAddOns() {
        guard !restoredAddOns, let vault = addOnVault else { return }
        restoredAddOns = true
        let (restored, failed) = vault.restoreMissing()
        if restored > 0 { Diagnostics.log(.storage, "Restored \(restored) add-on files from UserDefaults") }
        if !failed.isEmpty {
            Diagnostics.log(.storage, "\(failed.count) add-on files did not read back from UserDefaults")
        }
        AddOnCopy.syncSoon(self)
    }

    var userscriptsFolder: URL? { caches(paths.cachesUserscripts, directory: true) }
    var extensionsFolder: URL? { caches(paths.cachesExtensions, directory: true) }
    var extensionRuleListsFolder: URL? { caches(paths.cachesExtensionRuleLists, directory: true) }
    /// WebKit's localStorage, IndexedDB and service worker folders.
    var siteDataFolder: URL? { caches(paths.cachesSiteData, directory: true) }
    /// WebKit's HTTP cache and its Cache API.
    var networkCacheFolder: URL? { caches(paths.cachesNetworkCache, directory: true) }
    var cacheStorageFolder: URL? { caches(paths.cachesCacheStorage, directory: true) }
    /// The WebKit store's own cookie file; nil for Guest.
    var cookieFile: URL? {
        guard !isGuest else { return nil }
        return Self.library?.appending(path: paths.libraryCookieFile)
    }
    /// Tab History's page snapshots: a normal tab's in this profile's Caches, a private tab's (and
    /// every Guest tab's) in memory.
    private(set) lazy var pageSnapshots = PageSnapshots(folder: caches(paths.cachesTabSnapshots, directory: true))
    /// The Keychain service of the cookie copy; nil for Guest, which keeps none.
    var cookieBackupService: String? { isGuest ? nil : paths.cookieBackupService(bundleID: Self.bundleID) }

    /// Removes everything the app wrote for profile `id` outside WebKit's open store: its folders
    /// and files (`ProfilePaths.cachesDeletion`, `libraryDeletion`) and its suite. Only for a
    /// profile whose store is closed (`ProfileRemoval`).
    static func deleteFiles(of id: String) {
        let paths = ProfilePaths(id: id)
        guard !paths.isDefault, ProfileList.isValidID(id) else { return }
        let fileManager = FileManager.default
        for relative in paths.cachesDeletion {
            guard let url = caches?.appending(path: relative) else { continue }
            try? fileManager.removeItem(at: url)
        }
        for relative in paths.libraryDeletion {
            guard let url = library?.appending(path: relative) else { continue }
            try? fileManager.removeItem(at: url)
        }
        UserDefaults.standard.removePersistentDomain(forName: paths.suiteName(bundleID: bundleID))
        for suite in paths.storeSuiteNames(bundleID: bundleID, count: StoreShelf.suiteCount)
            + paths.addOnSuiteNames(bundleID: bundleID, count: AddOnCopy.suiteCount)
        {
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    /// The data places of builds before profiles, and the feasibility probe's folders and cookie
    /// file (`ProfilePaths.oldCachesFolders`): nothing uses them now. Runs at launch, before any
    /// store is made, so WebKit has none of them open; once the folders are gone a later launch
    /// finds nothing to do. The old cookie copy in the Keychain goes too.
    static func removeOldLayout() {
        let fileManager = FileManager.default
        var removed = 0
        for relative in ProfilePaths.oldCachesFolders {
            guard let url = caches?.appending(path: relative), fileManager.fileExists(atPath: url.path) else {
                continue
            }
            if (try? fileManager.removeItem(at: url)) != nil { removed += 1 }
        }
        for relative in ProfilePaths.oldLibraryFiles {
            guard let url = library?.appending(path: relative), fileManager.fileExists(atPath: url.path) else {
                continue
            }
            if (try? fileManager.removeItem(at: url)) != nil { removed += 1 }
        }
        // The SQLite store each profile kept in Caches before the compact store: not read
        // (owner, 2026-11-10).
        let profiles = caches?.appending(path: "Profiles", directoryHint: .isDirectory)
        for id in (profiles.flatMap { try? fileManager.contentsOfDirectory(atPath: $0.path) }) ?? [] {
            guard let url = caches?.appending(path: ProfilePaths(id: id).cachesOldStoreFolder),
                fileManager.fileExists(atPath: url.path)
            else { continue }
            if (try? fileManager.removeItem(at: url)) != nil { removed += 1 }
        }
        // Each profile's own suite of the builds before its preferences moved into its store
        // (owner, 2026-11-10: not read); the store's and add-on copy's suites stay.
        let preferences = library?.appending(path: "Preferences", directoryHint: .isDirectory)
        for file in (preferences.flatMap { try? fileManager.contentsOfDirectory(atPath: $0.path) }) ?? [] {
            let suite = (file as NSString).deletingPathExtension
            guard suite.hasPrefix(bundleID + ".p."), !suite.contains(".store"), !suite.contains(".addons"),
                UserDefaults.standard.persistentDomain(forName: suite)?.isEmpty == false
            else { continue }
            UserDefaults.standard.removePersistentDomain(forName: suite)
            removed += 1
        }
        let oldCopy =
            [
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: ProfilePaths.oldCookieBackupService(bundleID: bundleID),
            ] as CFDictionary
        if SecItemDelete(oldCopy) == errSecSuccess { removed += 1 }
        if removed > 0 { Diagnostics.log(.storage, "Removed \(removed) places of earlier layouts") }
    }

    /// The probe's identifier store (research note), through WebKit. Only once a profile's store
    /// exists, so WebKit's data store machinery is up (asked for at the first launch of a fresh
    /// install, before any store, WebKit crashed: docs/bugs/2026-11-08-first-launch-crash.md), only
    /// when WebKit lists the identifier, and the flag is set only after WebKit answered, so a crash
    /// cannot hide itself.
    static func removeProbeIdentifierStore() async {
        let key = "profiles.probeIdentifierRemoved"
        guard !device.bool(forKey: key), WebsiteData.hasMadeStore,
            let identifier = UUID(uuidString: ProfilePaths.probeIdentifierStore),
            let stores = WebKitRuntime.identifierDataStores
        else { return }
        let listed = await WebsiteData.identifierStores()
        guard let listed else { return }
        if listed.contains(identifier) {
            let error = await WebsiteData.removeIdentifierStore(identifier, from: stores)
            guard error == nil else {
                Diagnostics.log(.storage, "The profiles probe's data store did not go: \(error ?? "")")
                return
            }
            Diagnostics.log(.storage, "Removed the profiles probe's data store")
        }
        device.set(true, forKey: key)
    }
}

/// Guest's settings: the app's defaults, changed in memory only. Nothing reaches a plist.
nonisolated final class VolatileDefaults: UserDefaults {
    private let lock = NSLock()
    private var values: [String: Any] = [:]
    private var registered: [String: Any] = [:]

    init() {
        // A suite name no code writes; nothing goes to it, every method below stays in memory.
        super.init(suiteName: "local.appletvbrowser.volatile")!
    }

    override func object(forKey defaultName: String) -> Any? {
        // The launch arguments (`-settings.showHints NO`) come first for every suite, as they do
        // for UserDefaults itself.
        if let argument = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[defaultName] {
            return argument
        }
        return lock.withLock { values[defaultName] ?? registered[defaultName] }
    }
    override func set(_ value: Any?, forKey defaultName: String) {
        lock.withLock { values[defaultName] = value }
    }
    override func removeObject(forKey defaultName: String) {
        lock.withLock { values[defaultName] = nil }
    }
    override func register(defaults registrationDictionary: [String: Any]) {
        lock.withLock { registered.merge(registrationDictionary) { $1 } }
    }
    override func dictionaryRepresentation() -> [String: Any] {
        lock.withLock { registered.merging(values) { $1 } }
    }
    override func string(forKey defaultName: String) -> String? { object(forKey: defaultName) as? String }
    override func data(forKey defaultName: String) -> Data? { object(forKey: defaultName) as? Data }
    override func array(forKey defaultName: String) -> [Any]? { object(forKey: defaultName) as? [Any] }
    override func dictionary(forKey defaultName: String) -> [String: Any]? {
        object(forKey: defaultName) as? [String: Any]
    }
    override func stringArray(forKey defaultName: String) -> [String]? { object(forKey: defaultName) as? [String] }
    override func bool(forKey defaultName: String) -> Bool {
        // A launch argument arrives as a string ("NO", "2").
        switch object(forKey: defaultName) {
        case let number as NSNumber: number.boolValue
        case let text as String: (text as NSString).boolValue
        default: false
        }
    }
    override func integer(forKey defaultName: String) -> Int {
        // A launch argument arrives as a string ("NO", "2").
        switch object(forKey: defaultName) {
        case let number as NSNumber: number.intValue
        case let text as String: (text as NSString).integerValue
        default: 0
        }
    }
    override func double(forKey defaultName: String) -> Double {
        // A launch argument arrives as a string ("NO", "2").
        switch object(forKey: defaultName) {
        case let number as NSNumber: number.doubleValue
        case let text as String: (text as NSString).doubleValue
        default: 0
        }
    }
    override func float(forKey defaultName: String) -> Float {
        // A launch argument arrives as a string ("NO", "2").
        switch object(forKey: defaultName) {
        case let number as NSNumber: number.floatValue
        case let text as String: (text as NSString).floatValue
        default: 0
        }
    }
    override func url(forKey defaultName: String) -> URL? { object(forKey: defaultName) as? URL }
    override func set(_ value: Bool, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ value: Int, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ value: Double, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ value: Float, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ url: URL?, forKey defaultName: String) { set(url as Any?, forKey: defaultName) }
    override func synchronize() -> Bool { true }
}
