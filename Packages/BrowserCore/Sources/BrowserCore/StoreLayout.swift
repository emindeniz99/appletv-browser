//
//  StoreLayout.swift
//  BrowserCore
//
//  Two checks that keep each profile's data in its own places (docs/storage.md, Profiles;
//  docs/bugs/2026-11-12-profiles-share-webkit-folders.md).
//
//  `StoreFolders`: every folder WebKit keeps for a profile's store lies in that profile's own WebKit
//  folder. A folder left at WebKit's default is the same for every store, so the profiles share
//  what is in it: until 2026-11-12 they shared the HSTS hosts and HTTP/3 hints that way.
//
//  `LayoutSweep`: what earlier layouts left goes once per layout version, not at every launch. Run
//  at every launch, the sweep deleted WebKit folders the running build had just made again and
//  logged only a count, so the repeat read as a harmless clean-up.
//

import Foundation

public enum StoreFolders {
    /// `_WKWebsiteDataStoreConfiguration`'s getters for the folders a store keeps data in
    /// (_WKWebsiteDataStoreConfiguration.h; each answered on tvOS 27.2), the cookie file apart. The
    /// app reads the ones this WebKit has.
    public static let getters = [
        "generalStorageDirectory", "_webStorageDirectory", "_indexedDBDatabaseDirectory",
        "_serviceWorkerRegistrationDirectory", "_cacheStorageDirectory", "networkCacheDirectory",
        "hstsStorageDirectory", "alternativeServicesStorageDirectory", "_resourceLoadStatisticsDirectory",
        "mediaKeysStorageDirectory", "deviceIdHashSaltsStorageDirectory", "mediaCacheDirectory",
        "applicationCacheDirectory", "_webSQLDatabaseDirectory", "_resourceMonitorThrottlerDirectory",
    ]
    /// The store's cookie file, which lives outside Caches (`ProfilePaths.libraryCookieFile`).
    public static let cookieFileGetter = "_cookieStorageFile"

    /// The getters, sorted, whose folder is not inside `base`, or whose cookie file is not
    /// `cookieFile`: what the store would share with other profiles' stores. Empty when every
    /// place is the profile's own. A getter that answered nil names no folder and is fine.
    public static func strays(_ folders: [String: URL], base: URL, cookieFile: URL) -> [String] {
        folders.compactMap { getter, url in
            if getter == cookieFileGetter {
                return url.standardizedFileURL.path == cookieFile.standardizedFileURL.path ? nil : getter
            }
            return isInside(url, base) ? nil : getter
        }.sorted()
    }

    private static func isInside(_ url: URL, _ base: URL) -> Bool {
        let path = url.standardizedFileURL.pathComponents
        let root = base.standardizedFileURL.pathComponents
        return path.count > root.count && Array(path.prefix(root.count)) == root
    }
}

public enum LayoutSweep {
    /// The standard suite's key with the layout version the last sweep cleaned up to.
    public static let versionKey = "storage.layout"
    /// Raise it whenever a place is added below, so the next launch sweeps once more.
    public static let version = 1

    /// Under `Library/Caches`. `WebKit`: the default profile's store before profiles (with the
    /// profiles probe's `WebKit/Profiles`), and WebKit's default store's caches on the TV, which
    /// every profile store made and partly shared before 2026-11-12; `<bundle id>/WebKit`: the same
    /// default caches in the simulator. `Store`, `AddOns`, `ExtensionRuleLists`: builds before
    /// profiles. Never `<bundle id>` itself: the system keeps its own folders there.
    static func cachesPlaces(bundleID: String) -> [String] {
        ["WebKit", "\(bundleID)/WebKit", "Store", "AddOns", "ExtensionRuleLists"]
    }

    /// Under `Library`: the profiles probe's cookie file, and WebKit's default store's data
    /// (`WebKit/WebsiteData` on the TV, `WebKit/<bundle id>` in the simulator). Never `WebKit`
    /// itself: the probe's identifier store, which goes through WebKit, lives there.
    static func libraryPlaces(bundleID: String) -> [String] {
        ["Cookies/probe-libC.binarycookies", "WebKit/WebsiteData", "WebKit/\(bundleID)"]
    }

    public struct Outcome: Equatable, Sendable {
        /// What this launch removed, named for the log.
        public var removed: [String]
        /// What it found again after a sweep of this version already ran: made by the running
        /// build, so left alone and logged.
        public var back: [String]
    }

    /// One launch's sweep, before any store is made. `recorded` is the version the last sweep
    /// cleaned up to (0 when none); `suites` the non-empty suites found in `Library/Preferences`
    /// (any but profile suites are ignored). When it is below `version` the places that exist,
    /// each profile's SQLite store of the builds before the compact store (`ProfilePaths.cachesOldStoreFolder`, not read: owner, 2026-11-10), the
    /// profile suites this layout does not name, and the Keychain cookie copy of the builds before
    /// profiles go; the caller then records `version`. Otherwise nothing is removed and whatever of
    /// those exists is listed in `back`.
    public static func run(
        recorded: Int, bundleID: String, caches: URL, library: URL, suites: [String],
        removeSuite: (String) -> Void, removeKeychainCopy: () -> Bool, fileManager: FileManager = .default
    ) -> Outcome {
        let profiles = (try? fileManager.contentsOfDirectory(atPath: caches.appending(path: "Profiles").path)) ?? []
        let places =
            cachesPlaces(bundleID: bundleID).map { (caches.appending(path: $0), "Caches/" + $0) }
            + profiles.sorted().map { id in
                let old = ProfilePaths(id: id).cachesOldStoreFolder
                return (caches.appending(path: old), "Caches/" + old)
            }
            + libraryPlaces(bundleID: bundleID).map { (library.appending(path: $0), "Library/" + $0) }
        let found = places.filter { fileManager.fileExists(atPath: $0.0.path) }
        let oldSuites = suites.filter {
            $0.hasPrefix(bundleID + ".p.") && !ProfilePaths.isCurrentSuite($0, bundleID: bundleID)
        }.sorted()
        // Names without the bundle id: it can name the person who built the app.
        let names = found.map { $0.1.replacingOccurrences(of: bundleID, with: "<bundle id>") }
        let suiteNames = oldSuites.map { "suite " + $0.dropFirst(bundleID.count) }
        guard recorded < version else { return Outcome(removed: [], back: names + suiteNames) }
        var removed: [String] = []
        for (place, name) in zip(found, names) where (try? fileManager.removeItem(at: place.0)) != nil {
            removed.append(name)
        }
        for (suite, name) in zip(oldSuites, suiteNames) {
            removeSuite(suite)
            removed.append(name)
        }
        if removeKeychainCopy() { removed.append("the Keychain cookie copy") }
        return Outcome(removed: removed, back: [])
    }
}
