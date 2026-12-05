//
//  BackupRestore.swift
//  BrowserCore
//
//  Reading a profile into a backup, and planning and writing a restore (docs/storage.md, Backup).
//  The app hands this a `BackupSource` and a `BackupSink` over the active profile's suite, store
//  and add-on folders; everything that decides what is read, kept, skipped or written is here, so
//  the tests run it over memory.
//
//  A restore is planned before anything is written: per section, from the file and what the
//  profile holds now, in one of two modes. Merge adds what is missing and keeps what is here (for
//  settings it takes the file's value of each setting the file has); Replace clears the section
//  first. Every value goes through the checks a normal load makes, and each store's budget holds:
//  what does not pass is skipped and counted by reason, never stored.
//

import Foundation

/// Where a backup reads a profile from. Each call names one thing; there is no way to ask for
/// "everything", so a backup holds only what this file asks for.
@MainActor public protocol BackupSource: AnyObject {
    /// The value the profile's own suite holds for `key`: not a registered default, not a launch
    /// argument. Nil when the profile never changed it.
    func storedValue(forKey key: String) -> Any?
    /// An add-on's file by its path under the profile's add-on folder (`AddOnPaths`), or nil.
    func addOnFile(_ path: String) -> Data?
    /// What a userscript or extension stored (`extension:<id>`), key to JSON text.
    func scriptValues(owner: String) -> [String: String]
    /// The normal tabs, in tab order.
    func openTabs() -> [BackupTab]
    func history() -> [BackupVisit]
    /// Recent Searches, newest first; in the history section.
    func recentSearches() -> [RecentSearch]
    func videoPositions() -> [BackupVideoPosition]
    func subtitleDelays() -> [BackupSubtitleDelay]
}

/// Where a restore writes.
@MainActor public protocol BackupSink: AnyObject {
    /// Sets `key` in the profile's suite; nil removes it.
    func setStoredValue(_ value: Any?, forKey key: String)
    /// Writes an add-on's file (`AddOnPaths`), its folders made as needed. False when it failed.
    @discardableResult func writeAddOnFile(_ data: Data, to path: String) -> Bool
    /// Removes an add-on's file or folder.
    func removeAddOnFiles(at path: String)
    /// Replaces everything `owner` stored with `values`.
    func replaceScriptValues(_ values: [String: String], owner: String)
    /// The saved tab session, which the profile opens next.
    func restoreTabs(_ write: TabWrite)
    func restoreHistory(_ write: StoreWrite<BackupVisit>)
    /// `write.clear` for Replace; the store keeps the newest `RecentSearches.limit`.
    func restoreSearches(_ write: StoreWrite<RecentSearch>)
    func restoreVideo(_ write: VideoWrite)
}

/// Add-on files by path under the profile's `AddOns` folder: `Userscripts/<id>/<name>` and
/// `Extensions/<id>.bin`. A path is made only from an id and a name that passed these checks, so
/// no record from a file can point a write anywhere else.
public enum AddOnPaths {
    public static func userscriptFolder(_ id: String) -> String { "Userscripts/\(id)" }
    public static func userscriptFile(_ id: String, _ name: String) -> String { "Userscripts/\(id)/\(name)" }
    public static func extensionFile(_ id: String) -> String { "Extensions/\(id).bin" }

    /// A UUID (a script the user installed) or `builtin.` and a short lowercase name.
    public static func isUserscriptID(_ id: String) -> Bool {
        if UUID(uuidString: id) != nil { return true }
        guard id.hasPrefix("builtin.") else { return false }
        let name = id.dropFirst("builtin.".count)
        return (1...40).contains(name.count)
            && name.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
    }

    /// The names the library gives a script's files.
    public static func isUserscriptFileName(_ name: String) -> Bool {
        if name == "script.user.js" || name == "resources.json" { return true }
        for (prefix, suffix) in [("require-", ".js"), ("resource-", "")] where name.hasPrefix(prefix) {
            let digits = name.dropFirst(prefix.count).dropLast(suffix.count)
            guard name.hasSuffix(suffix), (1...3).contains(digits.count), digits.allSatisfy(\.isASCII) else { continue }
            if digits.allSatisfy(\.isNumber) { return true }
        }
        return false
    }

    static func owner(userscript id: String) -> String { "userscript:" + id }
    static func owner(extension id: String) -> String { "extension:" + id }
    /// The hosts the user let a script's requests reach, or refused (`UserscriptLibrary.connectOwner`).
    static func connectOwner(userscript id: String) -> String { "userscript-connect:" + id }
    /// An extension's dynamic network rules and ruleset choices (`ExtensionRules.owner`).
    static func rulesOwner(extension id: String) -> String { "extension-rules:" + id }
    /// The keys of `rulesOwner` a backup carries: the rules `updateDynamicRules` added and the
    /// rulesets `updateEnabledRulesets` turned on and off. Session rules live in memory.
    static let ruleKeys: Set<String> = ["dynamic", "rulesets"]
    /// What the extension host keeps for an extension besides its storage (`ExtensionLibrary`):
    /// its registered content scripts and menu items, under `hostKeys`. A restored extension
    /// hears no `onInstalled`, so without them it would not make them again.
    public static func hostOwner(extension id: String) -> String { "extension-host:" + id }
    public static let registeredScriptsKey = "registeredContentScripts"
    public static let menusKey = "menus"
    static let hostKeys: Set<String> = [registeredScriptsKey, menusKey]
    /// What else a script or extension keeps in the store, which goes when it does.
    static func otherOwners(userscript id: String) -> [String] { [connectOwner(userscript: id)] }
    static func otherOwners(extension id: String) -> [String] { [rulesOwner(extension: id)] }
}

/// A section's store changes: clear it first (Replace), then add these.
public struct StoreWrite<Item: Sendable & Equatable>: Sendable, Equatable {
    public var clear: Bool
    public var add: [Item]

    public init(clear: Bool, add: [Item]) {
        self.clear = clear
        self.add = add
    }
}

public struct VideoWrite: Sendable, Equatable {
    public var clear: Bool
    public var positions: [BackupVideoPosition]
    public var subtitleDelays: [BackupSubtitleDelay]

    public init(clear: Bool, positions: [BackupVideoPosition], subtitleDelays: [BackupSubtitleDelay]) {
        self.clear = clear
        self.positions = positions
        self.subtitleDelays = subtitleDelays
    }
}

/// Tabs to open: after the ones there are (Merge), or in place of every normal tab (Replace).
public struct TabWrite: Sendable, Equatable {
    public var closeAll: Bool
    public var open: [BackupTab]

    public init(closeAll: Bool, open: [BackupTab]) {
        self.closeAll = closeAll
        self.open = open
    }
}

/// The add-ons after a restore: the records as they will be, the add-ons whose files and values go,
/// and those whose files and values are written from the file.
public struct AddOnWrite: Sendable, Equatable {
    public var userscripts: [InstalledUserscript] = []
    public var extensions: [InstalledExtension] = []
    public var siteRules: [SiteStyleRule] = []
    public var removedUserscripts: [String] = []
    public var removedExtensions: [String] = []
    public var writtenUserscripts: [BackupUserscript] = []
    public var writtenExtensions: [BackupExtension] = []
    /// What the store holds for an add-on after the restore, by owner (`userscript:<id>`,
    /// `userscript-connect:<id>`, `extension-rules:<id>`): each replaces what the owner had.
    public var values: [String: [String: String]] = [:]
}

public enum RestoreMode: String, Sendable, CaseIterable {
    case merge, replace
}

/// Why an item of a file was not restored.
public enum SkipReason: String, Sendable, CaseIterable {
    /// Not something a normal load keeps: an unknown choice, a number out of range, an address
    /// that is not a web address, a field of the wrong type.
    case invalid
    /// Past the store's budget (`DefaultsBudget`, `ScriptStorageBudget`, the store's 500 videos).
    case full
    /// Add-on code that does not match its record's SHA-256.
    case digest
    /// A block list this build does not have.
    case unknown
}

/// What a restore did, or would do, to one section.
public struct SectionReport: Equatable, Sendable {
    /// Items the file brought in.
    public var added = 0
    /// Settings whose value changed; add-ons whose switches changed.
    public var changed = 0
    /// Items here that Replace took away.
    public var removed = 0
    /// Items the file has that were here already and stayed as they were (Merge).
    public var kept = 0
    /// Add-ons whose record came back without their code: Settings offers Install Again.
    public var needsReinstall = 0
    public var skipped: [SkipReason: Int] = [:]

    public init() {}

    mutating func skip(_ reason: SkipReason, _ count: Int = 1) {
        if count > 0 { skipped[reason, default: 0] += count }
    }

    /// For the phone: every count above 0, the skip reasons by their names.
    public var fields: [String: Int] {
        var out: [String: Int] = [:]
        for (key, value) in [
            ("added", added), ("changed", changed), ("removed", removed), ("kept", kept),
            ("needsReinstall", needsReinstall),
        ] where value > 0 {
            out[key] = value
        }
        for (reason, count) in skipped where count > 0 { out[reason.rawValue] = count }
        return out
    }
}

/// What the build knows that a file is checked against.
public struct RestoreContext: Sendable {
    /// The block lists of this build's catalogs; a choice for another is skipped as unknown. Nil
    /// takes any well-formed id.
    public var blockLists: Set<String>?
    /// Set when the file came from a paired phone (a restore, `PhoneBackup`): which lines of My
    /// Filters call a `trusted-` scriptlet (`ScriptletTrust`). Those the profile does not run
    /// already wait for the TV's question (`MyFilters.received`), as a save from the phone does.
    /// Nil for a copy between the TV's profiles and iCloud, which take them as they ran there.
    public var trustedRule: (@Sendable (Substring) -> Bool)?

    public init(blockLists: Set<String>? = nil, trustedRule: (@Sendable (Substring) -> Bool)? = nil) {
        self.blockLists = blockLists
        self.trustedRule = trustedRule
    }
}

/// Everything a restore will write, section by section (nil for a section it leaves alone), and
/// what it did with each item of the file.
public struct RestorePlan: Sendable {
    public var mode: RestoreMode
    /// The profile's settings afterwards: every key of `BackupSettings.rules` not in it is removed.
    public var settings: [String: BackupValue]?
    public var bookmarks: [BackupBookmark]?
    /// Save for Later afterwards; nil leaves it as it is (a file made before it, a unit of iCloud
    /// that holds only the bookmarks).
    public var savedPages: [SavedPage]?
    public var website: BackupWebsite?
    public var blockLists: [String: Bool]?
    /// My Filters and the lists added by address afterwards; nil leaves them as they are.
    public var myFilters: MyFilters?
    public var customLists: CustomBlocklists?
    public var addOns: AddOnWrite?
    public var tabs: TabWrite?
    public var history: StoreWrite<BackupVisit>?
    /// Recent Searches, in the history section; nil for a file made before they were kept, which
    /// leaves them as they are.
    public var searches: StoreWrite<RecentSearch>?
    public var video: VideoWrite?
    public var report: [BackupSection: SectionReport] = [:]
    /// The block lists' choice, My Filters or the lists added by address changed, so they convert
    /// and compile again.
    public var blockListsChanged = false

    init(mode: RestoreMode) {
        self.mode = mode
    }

    public var sections: Set<BackupSection> { Set(report.keys) }
}

/// How much one section of a profile or a file holds, for the Back Up sheet and the preview.
public struct SectionSummary: Equatable, Sendable {
    public var count: Int
    /// What the section takes in a file.
    public var bytes: Int
    /// The count's parts (`favorites`, `userscripts`, …), for the panel's line.
    public var parts: [String: Int]

    public init(count: Int, bytes: Int, parts: [String: Int]) {
        self.count = count
        self.bytes = bytes
        self.parts = parts
    }
}

/// Per section of a file: what it holds, what the profile holds now, and what each mode would do.
public struct SectionPreview: Equatable, Sendable {
    public var file: SectionSummary
    public var here: SectionSummary
    public var merge: SectionReport
    public var replace: SectionReport
}

/// What a backup over `ProfileBackup.maxFileBytes` left out to fit.
public struct LeftOut: Equatable, Sendable {
    /// Add-ons, by name, largest first.
    public var addOns: [String] = []
    /// The oldest pages of history.
    public var history = 0

    public var isEmpty: Bool { addOns.isEmpty && history == 0 }
}

extension ProfileBackup {
    /// At most this many tabs come back; the store kept 500 before it lost its limit.
    public static let maxTabs = 500

    // MARK: Reading a profile

    /// The chosen sections of the profile `source` reads. Only the keys of `BackupKeys` and
    /// `BackupSettings.rules`, the files the add-on records name, the extensions' `local:` and
    /// `sync:` values and the store's tabs, history and video positions are asked for.
    @MainActor public static func contents(of source: some BackupSource, sections: Set<BackupSection>)
        -> BackupContents
    {
        func stored<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
            ListJSON.decode(T.self, from: source.storedValue(forKey: key) as? Data)
        }
        var contents = BackupContents()
        if sections.contains(.settings) {
            var settings: [String: BackupValue] = [:]
            for (key, rule) in BackupSettings.rules {
                if let value = BackupSettings.value(fromStored: source.storedValue(forKey: key), rule) {
                    settings[key] = value
                }
            }
            contents.settings = settings
        }
        if sections.contains(.bookmarks) {
            contents.bookmarks = BookmarkRows.decode(source.storedValue(forKey: BackupKeys.bookmarks) as? Data) ?? []
            contents.savedPages =
                SavedPageRows.decode(source.storedValue(forKey: BackupKeys.savedPages) as? Data) ?? []
        }
        if sections.contains(.website) {
            contents.website = BackupWebsite(
                zooms: stored(BackupKeys.siteZooms, SiteZooms.self)?.entries ?? [],
                preferences: stored(BackupKeys.sitePreferences, SitePreferenceList.self)?.entries ?? [],
                blockingOff: stored(BackupKeys.blockingOff, BlockingOffSites.self)?.hosts ?? [],
                cookieBannersOff: stored(BackupKeys.cookieBannersOff, CookieBannerOffSites.self)?.hosts ?? [],
                trackingKept: stored(BackupKeys.trackingKept, TrackingParameterSites.self)?.hosts ?? [])
        }
        if sections.contains(.blockLists) {
            contents.blockLists = stored(BackupKeys.blockLists, BlocklistChoices.self)?.overrides ?? [:]
            let mine = stored(BackupKeys.myFilters, MyFilters.self) ?? MyFilters()
            // Never a rule that waits for the TV's question: it did not run here.
            contents.myFilters = BackupMyFilters(text: mine.textInUse, isEnabled: mine.isEnabled)
            contents.customLists = stored(BackupKeys.customLists, CustomBlocklists.self)?.lists ?? []
        }
        if sections.contains(.addOns) {
            let nonEmpty = { (values: [String: String]) in values.isEmpty ? nil : values }
            let scripts = (stored(BackupKeys.userscripts, [InstalledUserscript].self) ?? [])
                .filter { AddOnPaths.isUserscriptID($0.id) }
                .map { record in
                    BackupUserscript(
                        record: record, files: userscriptFiles(record, source),
                        storage: nonEmpty(source.scriptValues(owner: AddOnPaths.owner(userscript: record.id))),
                        connect: nonEmpty(source.scriptValues(owner: AddOnPaths.connectOwner(userscript: record.id))))
                }
            let extensions = (stored(BackupKeys.extensions, [InstalledExtension].self) ?? [])
                .filter { ExtensionID.isValid($0.id) }
                .map { record in
                    BackupExtension(
                        record: record, file: source.addOnFile(AddOnPaths.extensionFile(record.id)),
                        storage: source.scriptValues(owner: AddOnPaths.owner(extension: record.id))
                            .filter { $0.key.hasPrefix("local:") || $0.key.hasPrefix("sync:") },
                        host: source.scriptValues(owner: AddOnPaths.hostOwner(extension: record.id))
                            .filter { AddOnPaths.hostKeys.contains($0.key) },
                        rules: nonEmpty(
                            source.scriptValues(owner: AddOnPaths.rulesOwner(extension: record.id))
                                .filter { AddOnPaths.ruleKeys.contains($0.key) }))
                }
            contents.addOns = BackupAddOns(
                userscripts: scripts, extensions: extensions,
                siteRules: stored(BackupKeys.siteRules, SiteStyleRules.self)?.rules ?? [])
        }
        if sections.contains(.tabs) { contents.tabs = source.openTabs() }
        if sections.contains(.history) {
            contents.history = source.history()
            contents.searches = source.recentSearches()
        }
        if sections.contains(.video) {
            contents.video = BackupVideo(positions: source.videoPositions(), subtitleDelays: source.subtitleDelays())
        }
        return contents
    }

    /// A script's files as the library wrote them; a built-in script's code is the app's own.
    @MainActor private static func userscriptFiles(_ record: InstalledUserscript, _ source: some BackupSource)
        -> [String: Data]
    {
        guard !record.isBuiltIn else { return [:] }
        var names = ["script.user.js"] + record.requires.indices.map { "require-\($0).js" }
        if record.resourcesSHA256 != nil { names.append("resources.json") }
        var files: [String: Data] = [:]
        for name in names {
            if let data = source.addOnFile(AddOnPaths.userscriptFile(record.id, name)) { files[name] = data }
        }
        if let manifest = files["resources.json"],
            let pins = try? JSONDecoder().decode([PinnedResource].self, from: manifest)
        {
            for index in pins.indices {
                let name = "resource-\(index)"
                if let data = source.addOnFile(AddOnPaths.userscriptFile(record.id, name)) { files[name] = data }
            }
        }
        return files
    }

    // MARK: Sizes

    /// How much each section of `contents` holds.
    public static func summary(of contents: BackupContents) -> [BackupSection: SectionSummary] {
        let encoder = JSONEncoder()
        func bytes(_ section: BackupSection) -> Int {
            (try? encoder.encode(contents.only([section])).count).map { max(0, $0 - 2) } ?? 0
        }
        var out: [BackupSection: SectionSummary] = [:]
        func put(_ section: BackupSection, _ parts: [String: Int]) {
            out[section] = SectionSummary(count: parts.values.reduce(0, +), bytes: bytes(section), parts: parts)
        }
        if let settings = contents.settings { put(.settings, ["settings": settings.count]) }
        if contents.bookmarks != nil || contents.savedPages != nil {
            let bookmarks = contents.bookmarks ?? []
            let favorites = bookmarks.filter(\.isFavorite).count
            put(
                .bookmarks,
                [
                    "favorites": favorites, "bookmarks": bookmarks.count - favorites,
                    "savedPages": contents.savedPages?.count ?? 0,
                ])
        }
        if let website = contents.website {
            put(
                .website,
                [
                    "zooms": website.zooms.count, "preferences": website.preferences.count,
                    "blockingOff": website.blockingOff.count, "cookieBannersOff": website.cookieBannersOff.count,
                    "trackingKept": website.trackingKept.count,
                ])
        }
        if contents.blockLists != nil || contents.myFilters != nil || contents.customLists != nil {
            let lists = contents.blockLists ?? [:]
            put(
                .blockLists,
                [
                    "on": lists.values.filter { $0 }.count, "off": lists.values.filter { !$0 }.count,
                    "rules": contents.myFilters.map { FilterListText.ruleCount(in: $0.text) } ?? 0,
                    "customLists": contents.customLists?.count ?? 0,
                ])
        }
        if let addOns = contents.addOns {
            put(
                .addOns,
                [
                    "userscripts": addOns.userscripts.filter { !$0.record.isBuiltIn }.count,
                    "extensions": addOns.extensions.count, "siteRules": addOns.siteRules.count,
                ])
        }
        if let tabs = contents.tabs { put(.tabs, ["tabs": tabs.count]) }
        if let history = contents.history { put(.history, ["pages": history.count]) }
        if let video = contents.video {
            put(.video, ["positions": video.positions.count, "subtitleDelays": video.subtitleDelays.count])
        }
        return out
    }

    /// `contents` cut to fit `cap` once wrapped in a file by `encode`: the add-ons with the
    /// largest files go first, then the oldest pages of history. What went is in `LeftOut`.
    public static func fitted(
        _ contents: BackupContents, cap: Int = maxFileBytes, encode: (BackupContents) -> Data
    ) -> (BackupContents, LeftOut) {
        var contents = contents
        var left = LeftOut()
        let encoder = JSONEncoder()
        func size(_ value: some Encodable) -> Int { ((try? encoder.encode(value).count) ?? 0) + 1 }
        var total = encode(contents).count
        guard total > cap else { return (contents, left) }
        if var addOns = contents.addOns {
            enum Item {
                case script(String)
                case ext(String)
            }
            var items: [(item: Item, name: String, bytes: Int)] =
                addOns.userscripts.map { (.script($0.record.id), $0.record.name, size($0)) }
                + addOns.extensions.map { (.ext($0.record.id), $0.record.name, size($0)) }
            items.sort { $0.bytes > $1.bytes }
            for entry in items where total > cap {
                switch entry.item {
                case .script(let id): addOns.userscripts.removeAll { $0.record.id == id }
                case .ext(let id): addOns.extensions.removeAll { $0.record.id == id }
                }
                left.addOns.append(entry.name)
                total -= entry.bytes
            }
            contents.addOns = addOns
        }
        if total > cap, var history = contents.history {
            history.sort { $0.lastVisited > $1.lastVisited }
            while total > cap, let oldest = history.popLast() {
                total -= size(oldest)
                left.history += 1
            }
            contents.history = history
        }
        // The estimate leaves out a comma or two; check the real thing.
        if encode(contents).count > cap, contents.history?.isEmpty == false {
            let (smaller, more) = fitted(contents, cap: cap, encode: encode)
            left.addOns += more.addOns
            left.history += more.history
            return (smaller, left)
        }
        return (contents, left)
    }

    // MARK: Planning a restore

    /// What restoring `sections` of `file` into the profile now holding `current` would do in
    /// `mode`. Nothing is written; `write(_:to:)` writes the plan.
    public static func plan(
        _ file: BackupContents, current: BackupContents, sections: Set<BackupSection>, mode: RestoreMode,
        context: RestoreContext = RestoreContext()
    ) -> RestorePlan {
        var plan = RestorePlan(mode: mode)
        let replace = mode == .replace
        for section in sections.intersection(file.sections).sorted() {
            var report = SectionReport()
            report.skip(.invalid, file.unreadable[section] ?? 0)
            switch section {
            case .settings:
                plan.settings = planSettings(
                    file.settings ?? [:], current.settings ?? [:], replace: replace, &report)
            case .bookmarks:
                // A unit or file with only the saved pages leaves the bookmarks alone, and one
                // with only the bookmarks (made before Save for Later) leaves the saved pages.
                if file.bookmarks != nil || file.savedPages == nil {
                    plan.bookmarks = planBookmarks(
                        file.bookmarks ?? [], current.bookmarks ?? [], replace: replace, &report)
                }
                if let saved = file.savedPages {
                    plan.savedPages = planSavedPages(saved, current.savedPages ?? [], replace: replace, &report)
                }
            case .website:
                plan.website = planWebsite(
                    file.website ?? BackupWebsite(), current.website ?? BackupWebsite(), replace: replace, &report)
            case .blockLists:
                let lists = planBlockLists(
                    file.blockLists ?? [:], current.blockLists ?? [:], replace: replace, context, &report)
                plan.blockLists = lists
                plan.blockListsChanged = lists != (current.blockLists ?? [:])
                if let mine = file.myFilters {
                    plan.myFilters = planMyFilters(mine, current.myFilters, replace: replace, &report)
                    if let trustedRule = context.trustedRule, let planned = plan.myFilters {
                        var held = MyFilters(text: current.myFilters?.text ?? "", isEnabled: planned.isEnabled)
                            .received(planned.text, trustedRule: trustedRule)
                        // The rules that wait take room too; past the share they are left out.
                        if !held.fits() { held = held.refusing(held.waiting ?? []) }
                        plan.myFilters = held
                    }
                    plan.blockListsChanged =
                        plan.blockListsChanged || plan.myFilters.map { $0.text != current.myFilters?.text } ?? false
                        || plan.myFilters.map { $0.isEnabled != current.myFilters?.isEnabled } ?? false
                }
                if let custom = file.customLists {
                    let lists = planCustomLists(custom, current.customLists ?? [], replace: replace, &report)
                    plan.customLists = lists
                    plan.blockListsChanged = plan.blockListsChanged || lists.lists != (current.customLists ?? [])
                }
            case .addOns:
                plan.addOns = planAddOns(
                    file.addOns ?? BackupAddOns(), current.addOns ?? BackupAddOns(), replace: replace, &report)
            case .tabs:
                plan.tabs = planTabs(file.tabs ?? [], current.tabs ?? [], replace: replace, &report)
            case .history:
                plan.history = planHistory(file.history ?? [], current.history ?? [], replace: replace, &report)
                // Not counted in the report: the panel's line for the section counts pages.
                plan.searches = file.searches.map { StoreWrite(clear: replace, add: $0) }
            case .video:
                plan.video = planVideo(
                    file.video ?? BackupVideo(), current.video ?? BackupVideo(), replace: replace, &report)
            }
            plan.report[section] = report
        }
        return plan
    }

    /// Per section of `file`, what it holds, what is here, and what Merge and Replace would do.
    public static func preview(_ file: BackupContents, current: BackupContents, context: RestoreContext)
        -> [BackupSection: SectionPreview]
    {
        let sections = file.sections
        let merge = plan(file, current: current, sections: sections, mode: .merge, context: context)
        let replace = plan(file, current: current, sections: sections, mode: .replace, context: context)
        let inFile = summary(of: file)
        let here = summary(of: current)
        let empty = SectionSummary(count: 0, bytes: 0, parts: [:])
        var out: [BackupSection: SectionPreview] = [:]
        for section in sections {
            out[section] = SectionPreview(
                file: inFile[section] ?? empty, here: here[section] ?? empty,
                merge: merge.report[section] ?? SectionReport(), replace: replace.report[section] ?? SectionReport())
        }
        return out
    }

    private static func planSettings(
        _ file: [String: BackupValue], _ current: [String: BackupValue], replace: Bool, _ report: inout SectionReport
    ) -> [String: BackupValue] {
        var result = replace ? [:] : current
        for key in file.keys.sorted() {
            // A setting this build does not have is ignored, as an unknown key is.
            guard let rule = BackupSettings.rules[key], let value = file[key] else { continue }
            guard let valid = BackupSettings.validated(value, rule) else {
                report.skip(.invalid)
                continue
            }
            result[key] = valid
        }
        for key in Set(result.keys).union(current.keys) where result[key] != current[key] {
            if result[key] == nil { report.removed += 1 } else { report.changed += 1 }
        }
        return result
    }

    private static func planBookmarks(
        _ file: [BackupBookmark], _ current: [BackupBookmark], replace: Bool, _ report: inout SectionReport
    ) -> [BackupBookmark] {
        var seen = Set((replace ? [] : current).map { $0.url.normalizedForComparison })
        var ids = Set((replace ? [] : current).map(\.id))
        var candidates: [BackupBookmark] = []
        for bookmark in file {
            guard let url = BookmarkFile.webURL(bookmark.url.absoluteString) else {
                report.skip(.invalid)
                continue
            }
            guard seen.insert(url.normalizedForComparison).inserted else {
                // Here already (Merge), or twice in the file.
                if !replace, current.contains(where: { $0.url.normalizedForComparison == url.normalizedForComparison })
                {
                    report.kept += 1
                } else {
                    report.skip(.invalid)
                }
                continue
            }
            var clean = bookmark
            clean.url = url
            clean.title = BookmarkFile.cleanTitle(bookmark.title, url: url)
            if let icon = clean.icon, !validIcon(icon) { clean.icon = nil }
            if !ids.insert(clean.id).inserted { clean.id = UUID() }
            candidates.append(clean)
        }
        let base = replace ? [] : current
        let (result, added, full) = appendFitting(candidates, to: base, share: DefaultsBudget.bookmarks)
        report.added = added
        report.skip(.full, full)
        if replace { report.removed = current.count }
        return result
    }

    /// Save for Later: a page by its address, as a bookmark; the file's read mark comes with it.
    /// Merge keeps what is here, read marks too, and adds the file's other pages after them.
    private static func planSavedPages(
        _ file: [SavedPage], _ current: [SavedPage], replace: Bool, _ report: inout SectionReport
    ) -> [SavedPage] {
        let base = replace ? [] : current
        var seen = Set(base.map { $0.url.normalizedForComparison })
        var ids = Set(base.map(\.id))
        var candidates: [SavedPage] = []
        for page in file {
            guard let url = BookmarkFile.webURL(page.url.absoluteString) else {
                report.skip(.invalid)
                continue
            }
            guard seen.insert(url.normalizedForComparison).inserted else {
                if !replace, current.contains(where: { $0.url.normalizedForComparison == url.normalizedForComparison })
                {
                    report.kept += 1
                } else {
                    report.skip(.invalid)
                }
                continue
            }
            var clean = page
            clean.url = url
            clean.title = BookmarkFile.cleanTitle(page.title, url: url)
            if !ids.insert(clean.id).inserted { clean.id = UUID() }
            candidates.append(clean)
        }
        let (result, added, full) = appendFitting(candidates, to: base, share: DefaultsBudget.savedPages)
        report.added += added
        report.skip(.full, full)
        if replace { report.removed += current.count }
        return result
    }

    private static func validIcon(_ icon: FavoriteIcon) -> Bool {
        icon.file.count == 16 && icon.file.allSatisfy(\.isHexDigit)
            && (icon.color.map { $0.count == 7 && $0.first == "#" && $0.dropFirst().allSatisfy(\.isHexDigit) } ?? true)
            && (icon.name.map { $0.count <= FavoriteIcon.maxNameLength } ?? true)
    }

    /// A site as the per-site lists keep it: a lowercase host of letters, digits, dots, hyphens.
    static func isSite(_ text: String) -> Bool {
        (1...253).contains(text.count)
            && text.unicodeScalars.allSatisfy {
                ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-" || $0 == "_"
            }
    }

    private static func planWebsite(
        _ file: BackupWebsite, _ current: BackupWebsite, replace: Bool, _ report: inout SectionReport
    ) -> BackupWebsite {
        var result = BackupWebsite()

        let zooms = file.zooms.filter { entry in
            let ok = isSite(entry.host) && entry.zoom.isFinite && ZoomSteps.range.contains(entry.zoom)
            if !ok { report.skip(.invalid) }
            return ok
        }
        result.zooms = merged(
            zooms, current.zooms, replace: replace, key: \.host, &report,
            fit: { SiteZooms(entries: $0).entries })

        let preferences = file.preferences.map(\.normalized).filter { entry in
            let ok =
                isSite(entry.site) && !entry.isEmpty
                && (entry.minimumFontSize.map(ReadingScale.minimumFontSizes.contains) ?? true)
                && (entry.textSize.map(ReadingScale.textSizes.contains) ?? true)
            if !ok { report.skip(.invalid) }
            return ok
        }
        result.preferences = merged(
            preferences, current.preferences, replace: replace, key: \.site, &report,
            fit: { SitePreferenceList(entries: $0).entries })

        func sites(_ hosts: [String], _ here: [String], fit: ([String]) -> [String]) -> [String] {
            let valid = hosts.filter { host in
                let ok = isSite(host)
                if !ok { report.skip(.invalid) }
                return ok
            }
            return merged(valid, here, replace: replace, key: \.self, &report, fit: fit)
        }
        result.blockingOff = sites(file.blockingOff, current.blockingOff) { BlockingOffSites(hosts: $0).hosts }
        result.cookieBannersOff = sites(file.cookieBannersOff, current.cookieBannersOff) {
            CookieBannerOffSites(hosts: $0).hosts
        }
        result.trackingKept = sites(file.trackingKept, current.trackingKept) {
            TrackingParameterSites(hosts: $0).hosts
        }
        return result
    }

    /// One per-site list: what is here first (Merge) and the file's other sites after it, cut to
    /// the list's share by its own type (`fit`), which lets the last ones go.
    private static func merged<Item, Key: Hashable>(
        _ file: [Item], _ current: [Item], replace: Bool, key: (Item) -> Key, _ report: inout SectionReport,
        fit: ([Item]) -> [Item]
    ) -> [Item] {
        let here = Set((replace ? [] : current).map(key))
        var seen = Set<Key>()
        var list = replace ? [] : current
        let base = list.count
        for item in file {
            if here.contains(key(item)) {
                report.kept += 1
                continue
            }
            // Twice in the file: the first one counts.
            guard seen.insert(key(item)).inserted else {
                report.skip(.invalid)
                continue
            }
            list.append(item)
        }
        let kept = fit(list)
        let added = max(0, kept.count - (replace ? 0 : min(base, kept.count)))
        report.added += added
        report.skip(.full, list.count - kept.count)
        if replace { report.removed += current.count }
        return kept
    }

    private static func planBlockLists(
        _ file: [String: Bool], _ current: [String: Bool], replace: Bool, _ context: RestoreContext,
        _ report: inout SectionReport
    ) -> [String: Bool] {
        var result = replace ? [:] : current
        for id in file.keys.sorted() {
            guard let on = file[id] else { continue }
            guard (1...64).contains(id.count),
                id.unicodeScalars.allSatisfy({
                    $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_.:".unicodeScalars.contains($0))
                })
            else {
                report.skip(.invalid)
                continue
            }
            if let known = context.blockLists, !known.contains(id) {
                report.skip(.unknown)
                continue
            }
            if !replace, current[id] != nil {
                report.kept += 1
                continue
            }
            var next = result
            next[id] = on
            // A profile's choices are never trimmed (`BlocklistChoices.fits`): one past the share is
            // refused.
            guard BlocklistChoices(overrides: next).fits() else {
                report.skip(.full)
                continue
            }
            result = next
            report.added += 1
        }
        if replace { report.removed = current.keys.filter { result[$0] != current[$0] }.count }
        return result
    }

    /// My Filters from a file, through the checks a save makes: the text as a save normalizes it,
    /// within the share. Replace takes the file's text and switch; Merge keeps this profile's
    /// rules and switch and adds each line of the file's it lacks, while they fit. Either way
    /// nothing is marked converted: the restore converts the text.
    private static func planMyFilters(
        _ file: BackupMyFilters, _ current: BackupMyFilters?, replace: Bool, _ report: inout SectionReport
    ) -> MyFilters? {
        let text = MyFilters.normalized(file.text)
        let here = current.map { MyFilters.normalized($0.text) } ?? ""
        let fileLines = text.split(whereSeparator: \.isNewline).map(String.init).filter {
            !$0.trimmingCharacters(in: .whitespaces).isEmpty
        }
        if replace || here.isEmpty {
            let mine = MyFilters(text: text, isEnabled: replace ? file.isEnabled : current?.isEnabled ?? file.isEnabled)
            guard mine.fits() else {
                report.skip(.full)
                return nil
            }
            report.added += fileLines.count
            if replace { report.removed += FilterListText.ruleCount(in: here) }
            return mine
        }
        var lines = here.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let present = Set(lines)
        for line in fileLines {
            guard !present.contains(line) else {
                report.kept += 1
                continue
            }
            let next = MyFilters(text: (lines + [line]).joined(separator: "\n"), isEnabled: current?.isEnabled ?? true)
            guard next.fits() else {
                report.skip(.full)
                continue
            }
            lines.append(line)
            report.added += 1
        }
        return MyFilters(text: lines.joined(separator: "\n"), isEnabled: current?.isEnabled ?? true)
    }

    /// The lists added by address from a file, each through the checks an add makes
    /// (`CustomBlocklists.valid`). Merge adds the ones missing here; Replace takes the file's.
    private static func planCustomLists(
        _ file: [CustomBlocklist], _ current: [CustomBlocklist], replace: Bool, _ report: inout SectionReport
    ) -> CustomBlocklists {
        let valid = CustomBlocklists.valid(file)
        report.skip(.invalid, file.count - valid.count)
        var lists = replace ? [] : current
        for list in valid {
            if !replace, current.contains(where: { $0.id == list.id }) {
                report.kept += 1
                continue
            }
            let next = CustomBlocklists.valid(lists + [list])
            guard next.count == lists.count + 1 else {
                report.skip(.full)
                continue
            }
            lists = next
            report.added += 1
        }
        if replace { report.removed += current.filter { list in !lists.contains { $0.id == list.id } }.count }
        // The TV's answer about a list's trusted rules never comes from a file: a list keeps the
        // one it has here, and a list new to the profile is asked about again.
        for index in lists.indices {
            lists[index].trustedRules = current.first { $0.id == lists[index].id }?.trustedRules
        }
        return CustomBlocklists(lists: lists)
    }

    static func isDigest(_ text: String) -> Bool { text.count == 64 && text.allSatisfy(\.isHexDigit) }

    /// Whether a script's files are all there and each matches its record's digest: `.ok`, or
    /// `.noCode` when its own file or one it needs is missing (the record comes back without code),
    /// or `.digest` when a file does not match.
    private enum Code { case ok, noCode, digest, invalid }

    private static func checkCode(_ script: BackupUserscript) -> Code {
        let record = script.record
        guard script.files.keys.allSatisfy(AddOnPaths.isUserscriptFileName) else { return .invalid }
        guard let source = script.files["script.user.js"] else { return .noCode }
        guard RuleListIdentifier.sha256(source) == record.sha256 else { return .digest }
        for (index, pin) in record.requires.enumerated() {
            guard let data = script.files["require-\(index).js"] else { return .noCode }
            guard RuleListIdentifier.sha256(data) == pin.sha256 else { return .digest }
        }
        if let digest = record.resourcesSHA256 {
            guard let manifest = script.files["resources.json"] else { return .noCode }
            guard RuleListIdentifier.sha256(manifest) == digest,
                let pins = try? JSONDecoder().decode([PinnedResource].self, from: manifest)
            else { return .digest }
            for (index, pin) in pins.enumerated() {
                guard let data = script.files["resource-\(index)"] else { return .noCode }
                guard RuleListIdentifier.sha256(data) == pin.file.sha256 else { return .digest }
            }
        }
        return .ok
    }

    /// Whether the records fit the add-ons' share together, as the libraries count it.
    static func addOnsFit(_ scripts: [InstalledUserscript], _ extensions: [InstalledExtension]) -> Bool {
        let encoder = JSONEncoder()
        let share = DefaultsBudget.addOns
        guard let mine = try? encoder.encode(scripts), let theirs = try? encoder.encode(extensions) else {
            return false
        }
        let items =
            scripts.compactMap { try? encoder.encode($0).count }
            + extensions.compactMap {
                try? encoder.encode($0).count
            }
        return mine.count + theirs.count <= share.maxBytes && scripts.count + extensions.count <= share.maxItems
            && items.allSatisfy { $0 <= share.maxItemBytes }
    }

    /// A userscript's values and hosts from the file, each through the checks the app makes when a
    /// script stores one: values are JSON within `ScriptStorageBudget`; a host is a site with the
    /// answer `true` or `false`. The rest is skipped as not valid, or past the budget as no room.
    private static func scriptValues(
        _ script: BackupUserscript, id: String, into write: inout AddOnWrite, _ report: inout SectionReport
    ) {
        var values: [String: String] = [:]
        for key in (script.storage ?? [:]).keys.sorted() {
            guard let value = script.storage?[key] else { continue }
            guard isJSON(value) else {
                report.skip(.invalid)
                continue
            }
            if ScriptStorageBudget.allows(setting: key, to: value, in: values) {
                values[key] = value
            } else {
                report.skip(.full)
            }
        }
        var hosts: [String: String] = [:]
        for host in (script.connect ?? [:]).keys.sorted() {
            guard let answer = script.connect?[host], isSite(host), answer == "true" || answer == "false" else {
                report.skip(.invalid)
                continue
            }
            if ScriptStorageBudget.allows(setting: host, to: answer, in: hosts) {
                hosts[host] = answer
            } else {
                report.skip(.full)
            }
        }
        write.values[AddOnPaths.owner(userscript: id)] = values
        write.values[AddOnPaths.connectOwner(userscript: id)] = hosts
    }

    /// An extension's network rules from the file: `dynamic` a list of rules and `rulesets` the
    /// choices object, as `ExtensionRules` writes them, within `ScriptStorageBudget`.
    private static func checkedRules(_ rules: [String: String], _ report: inout SectionReport) -> [String: String] {
        var kept: [String: String] = [:]
        for key in rules.keys.sorted() {
            guard let value = rules[key], AddOnPaths.ruleKeys.contains(key) else {
                report.skip(.invalid)
                continue
            }
            let data = Data(value.utf8)
            let valid =
                key == "dynamic"
                ? DeclarativeNetRequest.rules(in: data) != nil
                : ((try? JSONSerialization.jsonObject(with: data)) as? [String: [String]]).map {
                    Set($0.keys).isSubset(of: ["enabled", "disabled"])
                } ?? false
            guard valid else {
                report.skip(.invalid)
                continue
            }
            if ScriptStorageBudget.allows(setting: key, to: value, in: kept) {
                kept[key] = value
            } else {
                report.skip(.full)
            }
        }
        return kept
    }

    /// A file's name as a record keeps it: one line, at most `UserscriptEdit.maxFileName` characters.
    static func cleanFileName(_ name: String) -> String {
        String(
            name.filter { !$0.isNewline && $0.unicodeScalars.allSatisfy { $0.value >= 32 } }
                .prefix(UserscriptEdit.maxFileName))
    }

    private static func isJSON(_ text: String) -> Bool {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)) != nil
    }

    private static func planAddOns(
        _ file: BackupAddOns, _ current: BackupAddOns, replace: Bool, _ report: inout SectionReport
    ) -> AddOnWrite {
        var write = AddOnWrite()
        let hereScripts = current.userscripts.map(\.record)
        let hereExtensions = current.extensions.map(\.record)
        // Built-in scripts ship with the app: only their switches are the profile's.
        var scripts = hereScripts.filter(\.isBuiltIn)
        var extensions: [InstalledExtension] = []
        if replace {
            write.removedUserscripts = hereScripts.filter { !$0.isBuiltIn }.map(\.id)
            write.removedExtensions = hereExtensions.map(\.id)
            report.removed = write.removedUserscripts.count + write.removedExtensions.count + current.siteRules.count
        } else {
            scripts = hereScripts
            extensions = hereExtensions
        }
        var seenScripts = Set<String>()
        for script in file.userscripts {
            var record = RestoredAddOns.arriving(script.record)
            guard AddOnPaths.isUserscriptID(record.id), seenScripts.insert(record.id).inserted,
                record.isBuiltIn == record.id.hasPrefix("builtin.")
            else {
                report.skip(.invalid)
                continue
            }
            if record.isBuiltIn {
                guard let index = scripts.firstIndex(where: { $0.id == record.id }) else {
                    // A built-in script this build does not ship: the library drops its record.
                    continue
                }
                if replace {
                    let before = scripts[index]
                    scripts[index].isEnabled = record.isEnabled
                    scripts[index].runsInPrivateTabs = record.runsInPrivateTabs
                    if scripts[index] != before { report.changed += 1 }
                    scriptValues(script, id: record.id, into: &write, &report)
                } else {
                    report.kept += 1
                }
                continue
            }
            if !replace, scripts.contains(where: { $0.id == record.id }) {
                report.kept += 1
                continue
            }
            guard isDigest(record.sha256), record.requires.allSatisfy({ isDigest($0.sha256) }),
                record.resourcesSHA256.map(isDigest) ?? true
            else {
                report.skip(.invalid)
                continue
            }
            let code = checkCode(script)
            switch code {
            case .invalid:
                report.skip(.invalid)
                continue
            case .digest:
                report.skip(.digest)
                continue
            case .ok, .noCode:
                break
            }
            record.sourceURL = record.sourceURL.flatMap { BookmarkFile.webURL($0)?.absoluteString }
            record.fileName = record.fileName.map(cleanFileName)
            // Its code waits for the TV's Install, and so does a record without its code: the next
            // launch fetches that code from the record's address and writes it when it matches the
            // record's digests (`AddOnRefetch`), and both came from the file, so the match proves
            // nothing. Held, the code is asked about on the TV once it is here.
            record = RestoredAddOns.hold(record)
            guard addOnsFit(scripts + [record], extensions) else {
                report.skip(.full)
                continue
            }
            scripts.append(record)
            report.added += 1
            if code == .ok {
                write.writtenUserscripts.append(BackupUserscript(record: record, files: script.files))
            } else {
                report.needsReinstall += 1
            }
            scriptValues(script, id: record.id, into: &write, &report)
        }
        var seenExtensions = Set<String>()
        for item in file.extensions {
            var record = item.record
            record.fileName = record.fileName.map(cleanFileName)
            guard ExtensionID.isValid(record.id), seenExtensions.insert(record.id).inserted, isDigest(record.sha256)
            else {
                report.skip(.invalid)
                continue
            }
            if !replace, extensions.contains(where: { $0.id == record.id }) {
                report.kept += 1
                continue
            }
            if let data = item.file, RuleListIdentifier.sha256(data) != record.sha256 {
                report.skip(.digest)
                continue
            }
            // Held with or without its file, as a userscript is.
            record = RestoredAddOns.hold(record)
            guard addOnsFit(scripts, extensions + [record]) else {
                report.skip(.full)
                continue
            }
            extensions.append(record)
            report.added += 1
            if item.file == nil { report.needsReinstall += 1 }
            // What it stored, value by value within `ScriptStorageBudget`.
            var storage: [String: String] = [:]
            for key in item.storage.keys.sorted() where key.hasPrefix("local:") || key.hasPrefix("sync:") {
                guard let value = item.storage[key] else { continue }
                if ScriptStorageBudget.allows(setting: key, to: value, in: storage) {
                    storage[key] = value
                } else {
                    report.skip(.full)
                }
            }
            var host: [String: String] = [:]
            for key in item.host.keys.sorted() where AddOnPaths.hostKeys.contains(key) {
                guard let value = item.host[key] else { continue }
                if ScriptStorageBudget.allows(setting: key, to: value, in: host) {
                    host[key] = value
                } else {
                    report.skip(.full)
                }
            }
            write.writtenExtensions.append(
                BackupExtension(record: record, file: item.file, storage: storage, host: host))
            write.values[AddOnPaths.rulesOwner(extension: record.id)] = checkedRules(item.rules ?? [:], &report)
        }
        // Site rules: each checked as Hide an Element and per-site CSS check it.
        var rules = SiteStyleRules(rules: replace ? [] : current.siteRules)
        var appended: [SiteStyleRule] = []
        for rule in file.siteRules {
            var probe = SiteStyleRules()
            guard isSite(rule.site), probe.add(rule) == .added, let clean = probe.rules.first else {
                report.skip(.invalid)
                continue
            }
            if rules.rules.contains(where: { $0.site == clean.site && $0.kind == clean.kind && $0.text == clean.text })
                || appended.contains(where: { $0.site == clean.site && $0.kind == clean.kind && $0.text == clean.text })
            {
                if !replace { report.kept += 1 } else { report.skip(.invalid) }
                continue
            }
            appended.append(clean)
        }
        let (fitted, added, full) = appendFitting(appended, to: rules.rules, share: DefaultsBudget.siteRules)
        rules = SiteStyleRules(rules: fitted)
        report.added += added
        report.skip(.full, full)
        write.userscripts = scripts
        write.extensions = extensions
        write.siteRules = rules.rules
        return write
    }

    private static func planTabs(
        _ file: [BackupTab], _ current: [BackupTab], replace: Bool, _ report: inout SectionReport
    ) -> TabWrite {
        var open: [BackupTab] = []
        var seen = Set((replace ? [] : current).compactMap { $0.url?.normalizedForComparison })
        let room = maxTabs - (replace ? 0 : current.count)
        for tab in file {
            var clean = tab
            if let url = tab.url {
                guard let web = BookmarkFile.webURL(url.absoluteString) else {
                    report.skip(.invalid)
                    continue
                }
                clean.url = web
                clean.title = BookmarkFile.cleanTitle(tab.title, url: web)
                guard seen.insert(web.normalizedForComparison).inserted else {
                    if !replace { report.kept += 1 } else { report.skip(.invalid) }
                    continue
                }
            } else {
                // A start-page tab: one is enough, and Merge has its own.
                guard replace, !open.contains(where: { $0.url == nil }) else {
                    report.kept += 1
                    continue
                }
                clean.title = ""
            }
            guard open.count < room else {
                report.skip(.full)
                continue
            }
            open.append(clean)
        }
        report.added = open.count
        if replace { report.removed = current.count }
        return TabWrite(closeAll: replace, open: open)
    }

    private static func planHistory(
        _ file: [BackupVisit], _ current: [BackupVisit], replace: Bool, _ report: inout SectionReport
    ) -> StoreWrite<BackupVisit> {
        let here = Set(current.map { $0.url.normalizedForComparison })
        var seen = Set<String>()
        var add: [BackupVisit] = []
        for visit in file.sorted(by: { $0.lastVisited > $1.lastVisited }) {
            guard let url = BookmarkFile.webURL(visit.url.absoluteString),
                (1...1_000_000_000).contains(visit.visitCount)
            else {
                report.skip(.invalid)
                continue
            }
            let key = url.normalizedForComparison
            guard seen.insert(key).inserted else {
                report.skip(.invalid)
                continue
            }
            if !replace, here.contains(key) {
                report.kept += 1
                continue
            }
            var clean = visit
            clean.url = url
            clean.title = String(BookmarkFile.collapse(visit.title).prefix(1_000))
            add.append(clean)
        }
        report.added = add.count
        if replace { report.removed = current.count }
        return StoreWrite(clear: replace, add: add)
    }

    private static func planVideo(
        _ file: BackupVideo, _ current: BackupVideo, replace: Bool, _ report: inout SectionReport
    ) -> VideoWrite {
        func validKey(_ key: String) -> Bool { (1...4_096).contains(key.utf8.count) }
        let positions = file.positions.filter { item in
            let ok =
                validKey(item.key) && item.position.isFinite && item.position >= 0 && item.duration.isFinite
                && item.duration >= 0 && item.page.count <= BookmarkFile.maxURL
                && (item.page.isEmpty || BookmarkFile.webURL(item.page) != nil) && item.title.count <= 1_000
            if !ok { report.skip(.invalid) }
            return ok
        }
        let delays = file.subtitleDelays.filter { item in
            let ok = validKey(item.key) && item.delay != 0 && SubtitleDelay.clamped(item.delay) == item.delay
            if !ok { report.skip(.invalid) }
            return ok
        }
        func newest<T>(_ items: [T], here: [T], key: (T) -> String, updated: (T) -> Date, max: Int) -> [T] {
            let hereKeys = Set((replace ? [] : here).map(key))
            var seen = Set<String>()
            var room = max - (replace ? 0 : here.count)
            var out: [T] = []
            for item in items.sorted(by: { updated($0) > updated($1) }) {
                guard seen.insert(key(item)).inserted else {
                    report.skip(.invalid)
                    continue
                }
                if hereKeys.contains(key(item)) {
                    report.kept += 1
                    continue
                }
                guard room > 0 else {
                    report.skip(.full)
                    continue
                }
                room -= 1
                out.append(item)
            }
            return out
        }
        let addedPositions = newest(
            positions, here: current.positions, key: \.key, updated: \.updated, max: PlaybackResume.maxEntries)
        let addedDelays = newest(
            delays, here: current.subtitleDelays, key: \.key, updated: \.updated, max: SubtitleDelay.maxEntries)
        report.added = addedPositions.count + addedDelays.count
        if replace { report.removed = current.positions.count + current.subtitleDelays.count }
        return VideoWrite(clear: replace, positions: addedPositions, subtitleDelays: addedDelays)
    }

    /// `base`, then `candidates` while the whole stays within `share`, as the app counts it (one
    /// JSON array, `JSONEncoder`'s default output). Returns the list, how many were added and how
    /// many did not fit.
    static func appendFitting<Item: Encodable>(_ candidates: [Item], to base: [Item], share: DefaultsBudget.Share)
        -> ([Item], Int, Int)
    {
        let (result, added) = DefaultsBudget.appending(candidates, to: base, in: share)
        return (result, added.count, candidates.count - added.count)
    }

    // MARK: Writing a restore

    /// Writes `plan` through `sink`: each section's keys in the profile's suite, add-on files and
    /// values, and the store's tabs, history and videos. Files go before the records that name them.
    @MainActor public static func write(_ plan: RestorePlan, to sink: some BackupSink) {
        let encoder = JSONEncoder()
        func set(_ value: some Encodable, _ key: String) {
            sink.setStoredValue(try? encoder.encode(value), forKey: key)
        }
        if let settings = plan.settings {
            for (key, rule) in BackupSettings.rules {
                sink.setStoredValue(settings[key].map { BackupSettings.storedObject($0, rule) }, forKey: key)
            }
        }
        if let bookmarks = plan.bookmarks {
            sink.setStoredValue(BookmarkRows.encode(bookmarks), forKey: BackupKeys.bookmarks)
        }
        if let saved = plan.savedPages {
            sink.setStoredValue(SavedPageRows.encode(saved), forKey: BackupKeys.savedPages)
        }
        // The per-site lists are kept compressed, as the app writes them.
        func setCompact(_ value: some Encodable, _ key: String) {
            sink.setStoredValue(ListJSON.encode(value), forKey: key)
        }
        if let website = plan.website {
            setCompact(SiteZooms(entries: website.zooms), BackupKeys.siteZooms)
            setCompact(SitePreferenceList(entries: website.preferences), BackupKeys.sitePreferences)
            setCompact(BlockingOffSites(hosts: website.blockingOff), BackupKeys.blockingOff)
            setCompact(CookieBannerOffSites(hosts: website.cookieBannersOff), BackupKeys.cookieBannersOff)
            setCompact(TrackingParameterSites(hosts: website.trackingKept), BackupKeys.trackingKept)
        }
        if let lists = plan.blockLists { set(BlocklistChoices(overrides: lists), BackupKeys.blockLists) }
        if let mine = plan.myFilters { set(mine, BackupKeys.myFilters) }
        if let custom = plan.customLists { set(custom, BackupKeys.customLists) }
        if let addOns = plan.addOns {
            for id in addOns.removedUserscripts {
                sink.removeAddOnFiles(at: AddOnPaths.userscriptFolder(id))
                for owner in [AddOnPaths.owner(userscript: id)] + AddOnPaths.otherOwners(userscript: id) {
                    sink.replaceScriptValues([:], owner: owner)
                }
            }
            for id in addOns.removedExtensions {
                sink.removeAddOnFiles(at: AddOnPaths.extensionFile(id))
                for owner in [AddOnPaths.owner(extension: id), AddOnPaths.hostOwner(extension: id)]
                    + AddOnPaths.otherOwners(extension: id)
                {
                    sink.replaceScriptValues([:], owner: owner)
                }
            }
            for script in addOns.writtenUserscripts {
                let id = script.record.id
                sink.removeAddOnFiles(at: AddOnPaths.userscriptFolder(id))
                for name in script.files.keys.sorted() where AddOnPaths.isUserscriptFileName(name) {
                    if let data = script.files[name] {
                        sink.writeAddOnFile(data, to: AddOnPaths.userscriptFile(id, name))
                    }
                }
            }
            for item in addOns.writtenExtensions {
                let id = item.record.id
                sink.removeAddOnFiles(at: AddOnPaths.extensionFile(id))
                if let data = item.file { sink.writeAddOnFile(data, to: AddOnPaths.extensionFile(id)) }
                sink.replaceScriptValues(item.storage, owner: AddOnPaths.owner(extension: id))
                sink.replaceScriptValues(
                    item.host.filter { AddOnPaths.hostKeys.contains($0.key) },
                    owner: AddOnPaths.hostOwner(extension: id))
                for owner in AddOnPaths.otherOwners(extension: id) { sink.replaceScriptValues([:], owner: owner) }
            }
            for owner in addOns.values.keys.sorted() {
                sink.replaceScriptValues(addOns.values[owner] ?? [:], owner: owner)
            }
            set(addOns.userscripts, BackupKeys.userscripts)
            set(addOns.extensions, BackupKeys.extensions)
            set(SiteStyleRules(rules: addOns.siteRules), BackupKeys.siteRules)
        }
        if let tabs = plan.tabs { sink.restoreTabs(tabs) }
        if let history = plan.history { sink.restoreHistory(history) }
        if let searches = plan.searches { sink.restoreSearches(searches) }
        if let video = plan.video { sink.restoreVideo(video) }
    }
}
