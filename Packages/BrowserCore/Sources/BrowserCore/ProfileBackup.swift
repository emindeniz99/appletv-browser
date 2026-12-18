//
//  ProfileBackup.swift
//  BrowserCore
//
//  Back Up and Restore from the phone (docs/storage.md, Backup; docs/remote.md, Backup and
//  Restore). On tvOS most of what a profile builds up is fragile: history, open tabs, video
//  positions, add-on code and what extensions store live in Caches, which tvOS purges, and a
//  reinstall takes the rest. The TV cannot save a file anywhere the owner can reach; the phone
//  can. So the TV writes one JSON document of the sections the owner picked, and reads one back.
//
//  What goes in is an allowlist: the keys of `BackupKeys` and `BackupSettings.rules`, the add-on
//  files their records name, and the store's history, tabs and video positions. Nothing reads a
//  suite or a folder whole, so a setting or a store added later stays out until someone adds it
//  here on purpose. Cookies, site data, PINs, paired phones, the TV's certificate, agent access,
//  the device's block-list state, private tabs and Recently Closed have no way in at all.
//
//  The file is not encrypted (docs/privacy.md, Backups): the panel reaches the phone over plain
//  HTTP at Home, where the page has no `crypto.subtle`.
//

import Foundation

/// A part of a profile the owner can back up or restore on its own.
public enum BackupSection: String, CaseIterable, Codable, Sendable, Comparable {
    /// The profile's own settings (`BackupSettings.rules`).
    case settings
    /// Bookmarks and favourites, and Save for Later beside them (`BackupContents.savedPages`), as
    /// Safari keeps its Reading List with its bookmarks.
    case bookmarks
    /// Per-site zoom, This Site's choices, and the sites with ad blocking, cookie banners or
    /// tracking-parameter removal off.
    case website
    /// Which block lists are on, My Filters and the lists added by address.
    case blockLists
    /// Userscripts with their code, values and allowed hosts, extensions with their file, storage
    /// and network rules, per-site CSS and hidden elements.
    case addOns
    case tabs
    case history
    /// Video positions and subtitle delays.
    case video

    /// On in the Back Up sheet until the owner turns it off. Tabs, history and what was watched
    /// say where the profile has been, so they go only when asked for.
    public var isOnByDefault: Bool {
        switch self {
        case .tabs, .history, .video: false
        default: true
        }
    }

    public static func < (a: BackupSection, b: BackupSection) -> Bool {
        (allCases.firstIndex(of: a) ?? 0) < (allCases.firstIndex(of: b) ?? 0)
    }
}

/// The keys of a profile's suite a backup reads and a restore writes, each the key its owner in
/// the app uses (named beside each). Settings are in `BackupSettings.rules`.
public enum BackupKeys {
    /// `LibraryStore`: `[Bookmark]`, which `BackupBookmark` mirrors field for field.
    public static let bookmarks = "library.bookmarks"
    /// `LibraryStore`: Save for Later (`SavedPageRows`), in the bookmarks' section.
    public static let savedPages = "library.savedPages"
    /// `BrowserSettings`.
    public static let siteZooms = "settings.siteZoomList"
    public static let sitePreferences = "settings.sitePreferences"
    /// `ContentBlocker`, `CookieBanners`, `TrackingParameterRemoval`.
    public static let blockingOff = "blocking.offSites"
    public static let cookieBannersOff = "cookieBanners.offSites"
    public static let trackingKept = "trackingParameters.keptSites"
    /// `BlocklistLibrary`: the profile's choices only, never the device's `blocking.listState`.
    public static let blockLists = "blocking.lists"
    /// `BlocklistLibrary`: My Filters (`MyFilters`) and the lists added by address
    /// (`CustomBlocklists`), in the block lists' section.
    public static let myFilters = MyFilters.key
    public static let customLists = CustomBlocklists.key
    /// `UserscriptLibrary`, `ExtensionLibrary`, `PageAddOns`.
    public static let userscripts = "userscripts.installed"
    public static let extensions = "extensions.installed"
    public static let siteRules = "addOns.siteRules"
}

// MARK: - What the file holds

/// The profile the file was made from, for the preview only: a restore never renames a profile
/// or changes its picture.
public struct BackupProfileInfo: Codable, Equatable, Sendable {
    public var name: String
    public var symbol: String?
    public var color: String?

    public init(name: String, symbol: String? = nil, color: String? = nil) {
        self.name = name
        self.symbol = symbol
        self.color = color
    }
}

/// A bookmark as `LibraryStore` keeps it: the same fields and coding keys as the app's
/// `Bookmark`, so the suite's data decodes into it and its encoding decodes back as `[Bookmark]`.
public struct BackupBookmark: Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var url: URL
    public var isFavorite: Bool
    public var dateAdded: Date
    public var icon: FavoriteIcon?
    /// Open as App (C32): the favourite opens full screen in a tab of its own (`WebApp`). True or
    /// nil, never false, so a file without it reads the same and a bookmark that is no app writes
    /// nothing. Only a favourite opens as an app.
    public var opensAsApp: Bool?

    public init(
        id: UUID = UUID(), title: String, url: URL, isFavorite: Bool, dateAdded: Date, icon: FavoriteIcon? = nil,
        opensAsApp: Bool = false
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.isFavorite = isFavorite
        self.dateAdded = dateAdded
        self.icon = icon
        self.opensAsApp = opensAsApp ? true : nil
    }
}

/// Website Settings: the per-site lists, each as its own type keeps its entries.
public struct BackupWebsite: Codable, Equatable, Sendable {
    public var zooms: [SiteZooms.Entry]
    public var preferences: [SitePreferences]
    public var blockingOff: [String]
    public var cookieBannersOff: [String]
    public var trackingKept: [String]

    public init(
        zooms: [SiteZooms.Entry] = [], preferences: [SitePreferences] = [], blockingOff: [String] = [],
        cookieBannersOff: [String] = [], trackingKept: [String] = []
    ) {
        self.zooms = zooms
        self.preferences = preferences
        self.blockingOff = blockingOff
        self.cookieBannersOff = cookieBannersOff
        self.trackingKept = trackingKept
    }

    /// Entries the decoder could not read (an unknown choice, a wrong type); not coded.
    public var unreadable = 0

    private enum CodingKeys: String, CodingKey {
        case zooms, preferences, blockingOff, cookieBannersOff, trackingKept
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var unreadable = 0
        func lossy<T: Decodable>(_ key: CodingKeys, _ type: T.Type) throws -> [T] {
            guard let read = try container.decodeIfPresent(Lossy<T>.self, forKey: key) else { return [] }
            unreadable += read.dropped
            return read.values
        }
        zooms = try lossy(.zooms, SiteZooms.Entry.self)
        preferences = try lossy(.preferences, SitePreferences.self)
        blockingOff = try lossy(.blockingOff, String.self)
        cookieBannersOff = try lossy(.cookieBannersOff, String.self)
        trackingKept = try lossy(.trackingKept, String.self)
        self.unreadable = unreadable
    }

    var count: Int { zooms.count + preferences.count + blockingOff.count + cookieBannersOff.count + trackingKept.count }
}

/// A userscript with its files, by the names the library gives them in the script's folder
/// (`script.user.js`, `require-<n>.js`, `resources.json`, `resource-<n>`), what it stored
/// (`GM_setValue`: key to JSON text) and the hosts the user let its requests reach or refused
/// (`ConnectPolicy`: host to `true` or `false`). A built-in script has no files: only its
/// switches, values and hosts travel. `storage` and `connect` are nil when empty.
public struct BackupUserscript: Codable, Equatable, Sendable {
    public var record: InstalledUserscript
    public var files: [String: Data]
    public var storage: [String: String]?
    public var connect: [String: String]?

    public init(
        record: InstalledUserscript, files: [String: Data], storage: [String: String]? = nil,
        connect: [String: String]? = nil
    ) {
        self.record = record
        self.files = files
        self.storage = storage
        self.connect = connect
    }
}

/// An extension with its downloaded file (nil when it was gone here: the record then comes back
/// as Needs Reinstalling), what it stored (`local:` and `sync:` keys, JSON text), what the host
/// keeps for it (`AddOnPaths.hostKeys`: registered content scripts, menu items; absent in older
/// files) and its network rules (`ExtensionRules`: `dynamic`, the rules `updateDynamicRules`
/// added, and `rulesets`, the rulesets it turned on and off; nil when it has none).
public struct BackupExtension: Codable, Equatable, Sendable {
    public var record: InstalledExtension
    public var file: Data?
    public var storage: [String: String]
    public var host: [String: String]
    public var rules: [String: String]?

    public init(
        record: InstalledExtension, file: Data?, storage: [String: String], host: [String: String] = [:],
        rules: [String: String]? = nil
    ) {
        self.record = record
        self.file = file
        self.storage = storage
        self.host = host
        self.rules = rules
    }

    private enum CodingKeys: String, CodingKey { case record, file, storage, host, rules }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        record = try container.decode(InstalledExtension.self, forKey: .record)
        file = try container.decodeIfPresent(Data.self, forKey: .file)
        storage = try container.decode([String: String].self, forKey: .storage)
        host = try container.decodeIfPresent([String: String].self, forKey: .host) ?? [:]
        rules = try container.decodeIfPresent([String: String].self, forKey: .rules)
    }
}

public struct BackupAddOns: Codable, Equatable, Sendable {
    public var userscripts: [BackupUserscript]
    public var extensions: [BackupExtension]
    public var siteRules: [SiteStyleRule]
    /// Add-ons the decoder could not read; not coded.
    public var unreadable = 0

    public init(
        userscripts: [BackupUserscript] = [], extensions: [BackupExtension] = [], siteRules: [SiteStyleRule] = []
    ) {
        self.userscripts = userscripts
        self.extensions = extensions
        self.siteRules = siteRules
    }

    private enum CodingKeys: String, CodingKey { case userscripts, extensions, siteRules }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let scripts = try container.decodeIfPresent(Lossy<BackupUserscript>.self, forKey: .userscripts)
        let extensions = try container.decodeIfPresent(Lossy<BackupExtension>.self, forKey: .extensions)
        let rules = try container.decodeIfPresent(Lossy<SiteStyleRule>.self, forKey: .siteRules)
        userscripts = scripts?.values ?? []
        self.extensions = extensions?.values ?? []
        siteRules = rules?.values ?? []
        unreadable = (scripts?.dropped ?? 0) + (extensions?.dropped ?? 0) + (rules?.dropped ?? 0)
    }

    /// Userscripts the owner installed (not the built-in ones), extensions and site rules.
    var count: Int { userscripts.filter { !$0.record.isBuiltIn }.count + extensions.count + siteRules.count }
}

/// A normal tab: its address (nil on the start page) and title. Back and Forward stay on the TV.
public struct BackupTab: Codable, Equatable, Sendable {
    public var url: URL?
    public var title: String
    public var selected: Bool?

    public init(url: URL?, title: String, selected: Bool? = nil) {
        self.url = url
        self.title = title
        self.selected = selected
    }
}

/// A page in history, as the store keeps it.
public struct BackupVisit: Codable, Equatable, Sendable {
    public var url: URL
    public var title: String
    public var lastVisited: Date
    public var visitCount: Int

    public init(url: URL, title: String, lastVisited: Date, visitCount: Int) {
        self.url = url
        self.title = title
        self.lastVisited = lastVisited
        self.visitCount = visitCount
    }
}

/// Where the native player stopped in one video (`PlaybackResume.key`), with what Continue
/// Watching shows.
public struct BackupVideoPosition: Codable, Equatable, Sendable {
    public var key: String
    public var position: Double
    public var updated: Date
    public var page: String
    public var title: String
    public var duration: Double

    public init(key: String, position: Double, updated: Date, page: String, title: String, duration: Double) {
        self.key = key
        self.position = position
        self.updated = updated
        self.page = page
        self.title = title
        self.duration = duration
    }
}

public struct BackupSubtitleDelay: Codable, Equatable, Sendable {
    public var key: String
    public var delay: Double
    public var updated: Date

    public init(key: String, delay: Double, updated: Date) {
        self.key = key
        self.delay = delay
        self.updated = updated
    }
}

public struct BackupVideo: Codable, Equatable, Sendable {
    public var positions: [BackupVideoPosition]
    public var subtitleDelays: [BackupSubtitleDelay]

    public init(positions: [BackupVideoPosition] = [], subtitleDelays: [BackupSubtitleDelay] = []) {
        self.positions = positions
        self.subtitleDelays = subtitleDelays
    }
}

/// My Filters in a backup: the text and its switch. Which text last converted is the device's
/// business; a restore converts the text again.
public struct BackupMyFilters: Codable, Equatable, Sendable {
    public var text: String
    public var isEnabled: Bool

    public init(text: String, isEnabled: Bool = true) {
        self.text = text
        self.isEnabled = isEnabled
    }
}

/// The chosen sections; a section left out is nil. Each array is read item by item, so one item
/// a newer build wrote differently is skipped (and counted) rather than losing its section.
public struct BackupContents: Codable, Equatable, Sendable {
    public var settings: [String: BackupValue]?
    public var bookmarks: [BackupBookmark]?
    /// In the bookmarks' section, with `bookmarks`; nil in a file made before Save for Later, and
    /// a restore of such a file leaves the saved pages alone.
    public var savedPages: [SavedPage]?
    public var website: BackupWebsite?
    public var blockLists: [String: Bool]?
    /// In the block lists' section, with `blockLists`; nil in a file made before they were.
    public var myFilters: BackupMyFilters?
    public var customLists: [CustomBlocklist]?
    public var addOns: BackupAddOns?
    public var tabs: [BackupTab]?
    public var history: [BackupVisit]?
    /// Recent Searches, newest first, in the history section with `history`; nil in a file made
    /// before they were kept, and a restore of such a file leaves them alone.
    public var searches: [RecentSearch]?
    public var video: BackupVideo?
    /// Per section, items the decoder could not read; a section that did not read at all counts
    /// one and stays nil. Not coded.
    public var unreadable: [BackupSection: Int] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case settings, bookmarks, savedPages, website, blockLists, myFilters, customLists, addOns, tabs, history
        case searches, video
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var unreadable: [BackupSection: Int] = [:]
        func section<T: Decodable>(_ key: CodingKeys, _ which: BackupSection, _ type: T.Type) -> T? {
            guard container.contains(key) else { return nil }
            do {
                return try container.decodeIfPresent(T.self, forKey: key)
            } catch {
                unreadable[which, default: 0] += 1
                return nil
            }
        }
        func list<T: Decodable>(_ key: CodingKeys, _ which: BackupSection, _ type: T.Type) -> [T]? {
            guard let lossy = section(key, which, Lossy<T>.self) else { return nil }
            if lossy.dropped > 0 { unreadable[which, default: 0] += lossy.dropped }
            return lossy.values
        }
        if let read = section(.settings, .settings, LossyDictionary<BackupValue>.self) {
            settings = read.values
            if read.dropped > 0 { unreadable[.settings, default: 0] += read.dropped }
        }
        bookmarks = list(.bookmarks, .bookmarks, BackupBookmark.self)
        savedPages = list(.savedPages, .bookmarks, SavedPage.self)
        website = section(.website, .website, BackupWebsite.self)
        if let dropped = website?.unreadable, dropped > 0 { unreadable[.website, default: 0] += dropped }
        if let read = section(.blockLists, .blockLists, LossyDictionary<Bool>.self) {
            blockLists = read.values
            if read.dropped > 0 { unreadable[.blockLists, default: 0] += read.dropped }
        }
        myFilters = section(.myFilters, .blockLists, BackupMyFilters.self)
        customLists = list(.customLists, .blockLists, CustomBlocklist.self)
        addOns = section(.addOns, .addOns, BackupAddOns.self)
        if let dropped = addOns?.unreadable, dropped > 0 { unreadable[.addOns, default: 0] += dropped }
        tabs = list(.tabs, .tabs, BackupTab.self)
        history = list(.history, .history, BackupVisit.self)
        searches = list(.searches, .history, RecentSearch.self)
        video = section(.video, .video, BackupVideo.self)
        self.unreadable = unreadable
    }

    /// The sections this holds, readable or not.
    public var sections: Set<BackupSection> {
        var present = Set(unreadable.keys)
        if settings != nil { present.insert(.settings) }
        if bookmarks != nil || savedPages != nil { present.insert(.bookmarks) }
        if website != nil { present.insert(.website) }
        if blockLists != nil || myFilters != nil || customLists != nil { present.insert(.blockLists) }
        if addOns != nil { present.insert(.addOns) }
        if tabs != nil { present.insert(.tabs) }
        if history != nil || searches != nil { present.insert(.history) }
        if video != nil { present.insert(.video) }
        return present
    }

    /// Only `sections` of this.
    public func only(_ sections: Set<BackupSection>) -> BackupContents {
        var copy = BackupContents()
        if sections.contains(.settings) { copy.settings = settings }
        if sections.contains(.bookmarks) {
            copy.bookmarks = bookmarks
            copy.savedPages = savedPages
        }
        if sections.contains(.website) { copy.website = website }
        if sections.contains(.blockLists) {
            copy.blockLists = blockLists
            copy.myFilters = myFilters
            copy.customLists = customLists
        }
        if sections.contains(.addOns) { copy.addOns = addOns }
        if sections.contains(.tabs) { copy.tabs = tabs }
        if sections.contains(.history) {
            copy.history = history
            copy.searches = searches
        }
        if sections.contains(.video) { copy.video = video }
        copy.unreadable = unreadable.filter { sections.contains($0.key) }
        return copy
    }
}

/// The whole document. `format` and `version` come first in the file (the encoder sorts keys, and
/// a person opening the file reads them before the sections).
public struct BackupFile: Codable, Equatable, Sendable {
    /// What every backup file says it is; anything else is refused as not a backup.
    public static let formatID = "web-browser-profile-backup"
    /// The version this build writes and the newest it reads. A newer file is refused rather than
    /// half read: a newer build may have changed what a field means.
    public static let currentVersion = 1
    /// How an older file reaches `currentVersion` (docs/storage.md, Migrations): one step per
    /// change, none yet.
    public static let format = JSONFormat(key: "version", current: currentVersion, steps: [])

    public var format: String
    public var version: Int
    /// The app's build stamp (`AppInfo`), for information.
    public var build: String
    /// ISO 8601, UTC, to the second.
    public var created: String
    public var profile: BackupProfileInfo
    public var sections: BackupContents

    public init(build: String, created: Date, profile: BackupProfileInfo, sections: BackupContents) {
        format = Self.formatID
        version = Self.currentVersion
        self.build = build
        self.created = created.formatted(.iso8601)
        self.profile = profile
        self.sections = sections
    }

    private enum CodingKeys: String, CodingKey { case format, version, build, created, profile, sections }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = try container.decode(String.self, forKey: .format)
        version = try container.decode(Int.self, forKey: .version)
        build = (try? container.decodeIfPresent(String.self, forKey: .build)) ?? ""
        created = (try? container.decodeIfPresent(String.self, forKey: .created)) ?? ""
        profile =
            (try? container.decodeIfPresent(BackupProfileInfo.self, forKey: .profile)) ?? BackupProfileInfo(name: "")
        sections = try container.decodeIfPresent(BackupContents.self, forKey: .sections) ?? BackupContents()
    }
}

/// Why a file was refused; each is a `restore-…` code the panel has a sentence for.
public enum BackupProblem: String, Error, Sendable, CaseIterable {
    /// Not JSON, or JSON without a version, or sections that do not read.
    case broken = "restore-broken"
    /// JSON, but not a Web Browser backup (another app's file, a bookmark file).
    case foreign = "restore-foreign"
    /// Made by a newer version of Web Browser.
    case newer = "restore-newer"
    /// Larger than `ProfileBackup.maxFileBytes`.
    case tooLarge = "restore-too-large"
}

// MARK: - Reading and writing files

public enum ProfileBackup {
    /// The largest file the TV writes and reads (UTF-8 bytes of the JSON). Measured on 2026-11-10
    /// (docs/storage.md, Backup): the phone uploads about 0.6 MB a second, held back by the
    /// remote's 120 messages a second, so 24 MB takes some 40 seconds; on the Mac a 24 MB file is
    /// made, read and planned in about 0.1 s each. Past it the add-ons with the largest files are
    /// left out first, then the oldest history; the phone is told which.
    public static let maxFileBytes = 24 * 1024 * 1024

    /// The file's name on the phone. `.json` rather than a name of our own: Files and Safari know
    /// the type, so the picker offers the file and nothing appends an extension to it.
    public static func fileName(profile: String, date: Date) -> String {
        let day = date.formatted(.iso8601.year().month().day())
        let clean = profile.unicodeScalars.map { scalar -> String in
            CharacterSet.alphanumerics.contains(scalar) ? String(scalar) : "-"
        }.joined()
        let trimmed = clean.split(separator: "-").joined(separator: "-")
        return "WebBrowser-\(trimmed.isEmpty ? "Profile" : String(trimmed.prefix(40)))-\(day).json"
    }

    /// The file's bytes: sorted keys, so the same profile gives the same file.
    public static func encode(_ file: BackupFile) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(file)) ?? Data()
    }

    /// Reads a file from the phone. The checks come in order: the size, that it is JSON with
    /// this format's id, that its version is one this build reads (an older one runs the steps of
    /// `format` first), then the sections. Unknown keys anywhere are ignored.
    public static func decode(_ data: Data, format: JSONFormat = BackupFile.format)
        -> Result<BackupFile, BackupProblem>
    {
        guard data.count <= maxFileBytes else { return .failure(.tooLarge) }
        struct Header: Decodable { var format: String? }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else { return .failure(.broken) }
        guard header.format == BackupFile.formatID else { return .failure(.foreign) }
        let current: Data
        switch format.upgrade(data) {
        case .success(let upgraded): current = upgraded
        case .failure(.newer): return .failure(.newer)
        case .failure: return .failure(.broken)
        }
        guard let file = try? JSONDecoder().decode(BackupFile.self, from: current) else { return .failure(.broken) }
        return .success(file)
    }
}

// MARK: - Lossy decoding

/// Accepts any JSON value: what an unreadable item is decoded as, to step past it.
private struct Skipped: Decodable {
    init(from decoder: any Decoder) throws {}
}

/// An array read item by item: an item that does not decode is counted and skipped.
struct Lossy<Element: Decodable>: Decodable {
    var values: [Element] = []
    var dropped = 0

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        while !container.isAtEnd {
            if let value = try? container.decode(Element.self) {
                values.append(value)
            } else {
                _ = try container.decode(Skipped.self)
                dropped += 1
            }
        }
    }
}

/// An object read key by key, the same way.
struct LossyDictionary<Value: Decodable>: Decodable {
    var values: [String: Value] = [:]
    var dropped = 0

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        for key in container.allKeys {
            if let value = try? container.decode(Value.self, forKey: key) {
                values[key.stringValue] = value
            } else {
                dropped += 1
            }
        }
    }
}
