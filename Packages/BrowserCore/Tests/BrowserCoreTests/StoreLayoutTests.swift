import Foundation
import Testing

@testable import BrowserCore

/// Each profile's data stays in its own places, and the launch's clean-up of earlier layouts never
/// turns into a loop that deletes what the running build makes
/// (docs/bugs/2026-11-12-profiles-share-webkit-folders.md).
@Suite struct StoreLayoutTests {
    private let library = URL(filePath: "/c/Library", directoryHint: .isDirectory)
    private var base: URL { library.appending(path: "Caches/" + ProfilePaths(id: "0000000a").cachesWebKit) }
    private var cookieFile: URL { library.appending(path: ProfilePaths(id: "0000000a").libraryCookieFile) }

    /// What `initWithDirectory:` gave on tvOS 27.2 for a store folder, read back in the simulator,
    /// with the folders the app sets on top.
    private var measured: [String: URL] {
        var folders: [String: URL] = [:]
        let names = [
            "networkCacheDirectory": "NetworkCache", "_cacheStorageDirectory": "CacheStorage",
            "hstsStorageDirectory": "HSTS", "alternativeServicesStorageDirectory": "AlternativeServices",
            "_resourceLoadStatisticsDirectory": "ResourceLoadStatistics", "mediaKeysStorageDirectory": "MediaKeys",
            "deviceIdHashSaltsStorageDirectory": "DeviceIdHashSalts", "mediaCacheDirectory": "MediaCache",
            "_webSQLDatabaseDirectory": "WebSQL", "_resourceMonitorThrottlerDirectory": "ResourceMonitorThrottler",
            "generalStorageDirectory": "WebsiteData/Default", "_webStorageDirectory": "WebsiteData/LocalStorage",
            "_indexedDBDatabaseDirectory": "WebsiteData/IndexedDB",
            "_serviceWorkerRegistrationDirectory": "WebsiteData/ServiceWorkers",
        ]
        for (getter, folder) in names { folders[getter] = base.appending(path: folder, directoryHint: .isDirectory) }
        folders[StoreFolders.cookieFileGetter] = cookieFile
        return folders
    }

    @Test("A store made on the profile's own folder shares nothing with another profile")
    func ownFolders() {
        #expect(StoreFolders.strays(measured, base: base, cookieFile: cookieFile).isEmpty)
        #expect(Set(measured.keys).subtracting([StoreFolders.cookieFileGetter]).isSubset(of: StoreFolders.getters))
    }

    /// The plain `init` left these at WebKit's default folders, the same for every profile's store:
    /// one profile's HSTS hosts and HTTP/3 hints, which name sites it visited, reached every other.
    @Test("A folder left at WebKit's default, or a cookie file not the profile's, is refused")
    func defaultFoldersRefused() {
        var folders = measured
        folders["hstsStorageDirectory"] = library.appending(path: "Caches/WebKit/HSTS")
        folders["_resourceLoadStatisticsDirectory"] = library.appending(
            path: "WebKit/WebsiteData/ResourceLoadStatistics")
        #expect(
            StoreFolders.strays(folders, base: base, cookieFile: cookieFile) == [
                "_resourceLoadStatisticsDirectory", "hstsStorageDirectory",
            ])
        folders = measured
        // WebKit's default cookie storage is shared by every store (measured, research note).
        folders[StoreFolders.cookieFileGetter] = library.appending(path: "Cookies/Cookies.binarycookies")
        #expect(StoreFolders.strays(folders, base: base, cookieFile: cookieFile) == [StoreFolders.cookieFileGetter])
    }

    @Test("Inside means inside: not a sibling profile's folder, not a way out with ..")
    func insideOnly() {
        for path in ["Caches/Profiles/0000000a/WebKitOld/HSTS", "Caches/Profiles/0000000a/WebKit/../../../WebKit/HSTS"]
        {
            let folders = ["hstsStorageDirectory": library.appending(path: path)]
            #expect(
                StoreFolders.strays(folders, base: base, cookieFile: cookieFile) == ["hstsStorageDirectory"], "\(path)")
        }
        #expect(StoreFolders.strays(["hstsStorageDirectory": base], base: base, cookieFile: cookieFile).count == 1)
    }

    // MARK: The sweep

    private let bundleID = "example.app"

    private func make(_ paths: [String], in root: URL) throws {
        for path in paths {
            let url = root.appending(path: path)
            if path.hasSuffix("/") {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            } else {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data([1]).write(to: url)
            }
        }
    }

    private func exists(_ path: String, in root: URL) -> Bool {
        FileManager.default.fileExists(atPath: root.appending(path: path).path)
    }

    /// Before, the sweep ran at every launch: a folder the running build made again was deleted at
    /// the next launch, logged as "Removed 2 places", over and over. Now it runs once per layout
    /// version; whatever comes back after it is named and left alone.
    @Test("A launch after a launch removes nothing, and names what came back")
    func secondLaunchRemovesNothing() throws {
        let container = FileManager.default.temporaryDirectory.appending(path: "StoreLayoutTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: container) }
        let library = container.appending(path: "Library", directoryHint: .isDirectory)
        let caches = library.appending(path: "Caches", directoryHint: .isDirectory)
        let current = [
            "Profiles/default/keep-copy.plist", "Profiles/default/WebKit/NetworkCache/",
            "Profiles/0000000a/WebKit/HSTS/HSTS.plist", "Profiles/0000000a/AddOns/Extensions/",
            "ContentRuleLists/", "Blocklists/", "Diagnostics/wb.log", "\(bundleID)/com.apple.metal/",
            "com.apple.WebKit.Networking/",
        ]
        try make(current, in: caches)
        try make(
            ["Cookies/default.binarycookies", "Cookies/0000000a.binarycookies", "WebKit/WebsiteDataStore/"], in: library
        )
        try make(
            [
                "WebKit/NetworkCache/", "WebKit/HSTS/HSTS.plist", "WebKit/Profiles/cfgA/",
                "\(bundleID)/WebKit/CacheStorage/",
                "Store/", "Profiles/0000000a/Store/browser.store",
            ], in: caches)
        try make(
            ["Cookies/probe-libC.binarycookies", "WebKit/\(bundleID)/WebsiteData/ResourceLoadStatistics/"], in: library)
        let suites = [
            "\(bundleID).p.default.keep", "\(bundleID).p.default.hot", "\(bundleID).p.0000000a.addons3",
            "\(bundleID).p.0000000a", "other.app.p.0000000b",
        ]
        var removedSuites: [String] = []
        var keychainAsked = 0
        func launch(recorded: Int, suites: [String]) -> LayoutSweep.Outcome {
            LayoutSweep.run(
                recorded: recorded, bundleID: bundleID, caches: caches, library: library, suites: suites,
                removeSuite: { removedSuites.append($0) },
                removeKeychainCopy: {
                    keychainAsked += 1
                    return true
                })
        }

        let first = launch(recorded: 0, suites: suites)
        #expect(
            first.removed == [
                "Caches/WebKit", "Caches/<bundle id>/WebKit", "Caches/Store", "Caches/Profiles/0000000a/Store",
                "Library/Cookies/probe-libC.binarycookies", "Library/WebKit/<bundle id>", "suite .p.0000000a",
                "the Keychain cookie copy",
            ])
        #expect(first.back.isEmpty)
        #expect(removedSuites == ["\(bundleID).p.0000000a"], "only the old profile suite, never another app's")
        #expect(!first.removed.contains { $0.contains(bundleID) }, "the log never carries the bundle id")
        for path in current { #expect(exists(path, in: caches), "\(path) is this layout's and stays") }
        for path in ["Cookies/default.binarycookies", "Cookies/0000000a.binarycookies", "WebKit/WebsiteDataStore"] {
            #expect(exists(path, in: library), "\(path) stays")
        }

        // The next launch: the version is recorded, the old places are gone.
        let second = launch(recorded: LayoutSweep.version, suites: Array(suites.prefix(3)) + ["other.app.p.0000000b"])
        #expect(second == LayoutSweep.Outcome(removed: [], back: []))
        #expect(keychainAsked == 1, "the Keychain is not asked again")

        // Something in the running build makes WebKit's default folders again: named, not deleted.
        try make(["WebKit/NetworkCache/"], in: caches)
        let third = launch(recorded: LayoutSweep.version, suites: suites)
        #expect(third.removed.isEmpty)
        #expect(third.back == ["Caches/WebKit", "suite .p.0000000a"])
        #expect(exists("WebKit/NetworkCache", in: caches))
        #expect(removedSuites == ["\(bundleID).p.0000000a"])
    }

    @Test("Nothing the sweep removes is, or holds, a place this layout uses")
    func sweepMissesCurrentPlaces() {
        let olds = LayoutSweep.cachesPlaces(bundleID: bundleID)
        for id in [Profile.defaultID, "0000000a"] {
            let paths = ProfilePaths(id: id)
            for path in [
                paths.cachesFolder, paths.cachesWebKit, paths.cachesSiteData, paths.cachesNetworkCache,
                paths.cachesKeepCopy, paths.cachesUserscripts, paths.cachesExtensionRuleLists,
                paths.cachesTabSnapshots, ProfilePaths.cachesDeviceKeepCopy,
            ] {
                #expect(!olds.contains { path == $0 || path.hasPrefix($0 + "/") }, "\(path)")
            }
            #expect(!LayoutSweep.libraryPlaces(bundleID: bundleID).contains(paths.libraryCookieFile))
        }
        #expect(!olds.contains(bundleID), "the system's own folders under <bundle id> stay")
        #expect(!LayoutSweep.libraryPlaces(bundleID: bundleID).contains("WebKit"), "the probe's identifier store")
    }
}
