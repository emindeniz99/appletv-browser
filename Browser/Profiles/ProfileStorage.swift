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
//  install marker) lives in `ProfileStorage.device`, the standard suite. The default profile
//  keeps today's places: its suite is the standard one too, so nothing moved for the owner.
//

import BrowserCore
import Foundation

@MainActor
final class ProfileStorage {
    /// The active profile's storage. Set by `ProfileContext.activate` before anything reads it;
    /// until then the default profile's.
    private(set) static var current = ProfileStorage(id: Profile.defaultID)

    /// Device-wide data: never a profile's.
    static let device = UserDefaults.standard

    static let bundleID = Bundle.main.bundleIdentifier ?? "local.appletvbrowser"

    let id: String
    let paths: ProfilePaths
    /// The profile's settings, bookmarks, per-site lists and installed add-ons' records: the
    /// standard suite for the default profile, a suite of its own for another, memory for Guest.
    let defaults: UserDefaults

    var isGuest: Bool { id == Profile.guestID }
    var isDefault: Bool { id == Profile.defaultID }

    init(id: String) {
        self.id = id
        paths = ProfilePaths(id: id)
        if id == Profile.guestID {
            defaults = VolatileDefaults()
        } else if let suite = paths.suiteName(bundleID: Self.bundleID), let defaults = UserDefaults(suiteName: suite) {
            self.defaults = defaults
        } else {
            defaults = .standard
        }
    }

    static func activate(_ storage: ProfileStorage) { current = storage }

    private static let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    private static let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first

    /// A path under Caches for this profile; nil for Guest, which writes no file.
    private func caches(_ relative: String, directory: Bool) -> URL? {
        guard !isGuest else { return nil }
        return Self.caches?.appending(path: relative, directoryHint: directory ? .isDirectory : .notDirectory)
    }

    /// History, the tab session, video positions and script storage; nil means memory only.
    var storeURL: URL? { caches(paths.cachesStoreFile, directory: false) }
    var userscriptsFolder: URL? { caches(paths.cachesUserscripts, directory: true) }
    var extensionsFolder: URL? { caches(paths.cachesExtensions, directory: true) }
    var extensionRuleListsFolder: URL? { caches(paths.cachesExtensionRuleLists, directory: true) }
    /// WebKit's localStorage, IndexedDB and service worker folders.
    var siteDataFolder: URL? { caches(paths.cachesSiteData, directory: true) }
    /// WebKit's HTTP cache and its Cache API.
    var networkCacheFolder: URL? { caches(paths.cachesNetworkCache, directory: true) }
    var cacheStorageFolder: URL? { caches(paths.cachesCacheStorage, directory: true) }
    /// The WebKit store's own cookie file; nil for the default profile (WebKit's default cookie
    /// storage) and Guest.
    var cookieFile: URL? {
        guard !isGuest, let file = paths.libraryCookieFile else { return nil }
        return Self.library?.appending(path: file)
    }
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
        if let suite = paths.suiteName(bundleID: bundleID) {
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    /// The feasibility probe's leftovers on the owner's TV (research note): folders under
    /// Caches/WebKit/Profiles that no real profile can be named, a cookie file and an identifier
    /// store. Removed once, at launch, before any profile store is made, so none is open.
    static func removeProbeLeftovers() {
        let key = "profiles.probeLeftoversRemoved"
        guard !device.bool(forKey: key) else { return }
        device.set(true, forKey: key)
        let fileManager = FileManager.default
        var removed = 0
        for relative in ProfilePaths.probeCachesFolders {
            if let url = caches?.appending(path: relative), (try? fileManager.removeItem(at: url)) != nil {
                removed += 1
            }
        }
        for relative in ProfilePaths.probeLibraryFiles {
            if let url = library?.appending(path: relative), (try? fileManager.removeItem(at: url)) != nil {
                removed += 1
            }
        }
        if let identifier = UUID(uuidString: ProfilePaths.probeIdentifierStore) {
            WebsiteData.removeIdentifierStore(identifier)
        }
        if removed > 0 { Diagnostics.log(.storage, "Removed \(removed) items the profiles probe left") }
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
        lock.withLock { values[defaultName] ?? registered[defaultName] }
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
        (object(forKey: defaultName) as? NSNumber)?.boolValue ?? false
    }
    override func integer(forKey defaultName: String) -> Int {
        (object(forKey: defaultName) as? NSNumber)?.intValue ?? 0
    }
    override func double(forKey defaultName: String) -> Double {
        (object(forKey: defaultName) as? NSNumber)?.doubleValue ?? 0
    }
    override func float(forKey defaultName: String) -> Float {
        (object(forKey: defaultName) as? NSNumber)?.floatValue ?? 0
    }
    override func url(forKey defaultName: String) -> URL? { object(forKey: defaultName) as? URL }
    override func set(_ value: Bool, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ value: Int, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ value: Double, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ value: Float, forKey defaultName: String) { set(NSNumber(value: value), forKey: defaultName) }
    override func set(_ url: URL?, forKey defaultName: String) { set(url as Any?, forKey: defaultName) }
    override func synchronize() -> Bool { true }
}
