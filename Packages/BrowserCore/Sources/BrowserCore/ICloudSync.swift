//
//  ICloudSync.swift
//  BrowserCore
//
//  A copy of each profile's keep data in the TV user's iCloud key-value store (docs/storage.md,
//  iCloud; owner, 2026-11-12). The keep suite stays the source of truth: iCloud is a convenience
//  copy, so nothing here is needed for the app to work, and nothing written automatically ever
//  replaces a value in iCloud this build cannot read.
//
//  Each profile has seven keys under the app's one top-level name, `webbrowser.`: its record (name
//  and picture) and six units, the keep sections a backup carries without anything a backup puts
//  beside them (no add-on code, nothing add-ons store). Each value is a `CompactBlob` with its key
//  in the checksum; inside, `{"v":1,"t":<written>,"d":<digest of c>,"c":<the unit>}`.
//
//  A pass compares, per key, this TV's unit, iCloud's, and what both were when last the same
//  (`ICloudSyncState`): only this TV changed it, it is written; only iCloud changed it, it is
//  applied as a restore's Replace of that section; both, the later change wins; nothing
//  remembered (first contact), a restore's Merge, then written back. Changes for the open profile
//  wait for its next opening, since its libraries hold it in memory.
//
//  A profile deleted on this TV leaves a marker at its record's key (`deleted`), so every other TV
//  that syncs deletes it too (owner, 2026-11-13); this TV keeps its data under Recently Deleted
//  (`RecentlyDeleted`), and a Restore there takes the marker away so the profile syncs again.
//

import Foundation

// MARK: - Keys and units

/// What one key holds. The order is the budget's: what goes first when iCloud is nearly full.
public enum ICloudUnit: String, CaseIterable, Sendable, Codable {
    /// The profile's name and picture.
    case profile
    case settings
    case blockLists
    case website
    case addOns
    case bookmarks
    /// Save for Later, in a key of its own beside the bookmarks: a build from before it does not
    /// know the key (`ICloudKeys.parse`) and leaves it alone, where a field added to the bookmarks'
    /// unit would be dropped by such a build each time it wrote its own change.
    case savedPages

    /// The backup section the unit is, for the restore that applies it.
    public var section: BackupSection? {
        switch self {
        case .profile: nil
        case .settings: .settings
        case .blockLists: .blockLists
        case .website: .website
        case .addOns: .addOns
        case .bookmarks, .savedPages: .bookmarks
        }
    }

    /// The keep suite's keys the unit reads. One of them unreadable on this TV (damaged, or written
    /// by a newer build) keeps the whole unit out of iCloud, in both directions.
    public var keepKeys: [String] {
        switch self {
        case .profile: []
        case .settings: BackupSettings.rules.keys.sorted()
        case .blockLists: [BackupKeys.blockLists, BackupKeys.myFilters, BackupKeys.customLists]
        case .website:
            [
                BackupKeys.siteZooms, BackupKeys.sitePreferences, BackupKeys.blockingOff,
                BackupKeys.cookieBannersOff, BackupKeys.trackingKept,
            ]
        case .addOns: [BackupKeys.userscripts, BackupKeys.extensions, BackupKeys.siteRules]
        case .bookmarks: [BackupKeys.bookmarks]
        case .savedPages: [BackupKeys.savedPages]
        }
    }
}

public enum ICloudKeys {
    /// The app's one top-level name in the store (owner, 2026-11-12): another app given the same
    /// App ID later keeps its keys elsewhere. Nothing outside it is read or written.
    public static let prefix = "webbrowser."

    /// Whether profile `id` may have keys: the default profile and the others, never Guest.
    public static func isSyncable(_ id: String) -> Bool { id == Profile.defaultID || ProfileList.isValidID(id) }

    /// `webbrowser.p.<id>` for the profile's record, `webbrowser.p.<id>.<unit>` for a unit; nil for
    /// an id that has no keys (Guest).
    public static func key(_ id: String, _ unit: ICloudUnit) -> String? {
        guard isSyncable(id) else { return nil }
        return unit == .profile ? "\(prefix)p.\(id)" : "\(prefix)p.\(id).\(unit.rawValue)"
    }

    /// The profile and unit a key of ours names; nil for any other key.
    public static func parse(_ key: String) -> (id: String, unit: ICloudUnit)? {
        guard key.hasPrefix(prefix + "p.") else { return nil }
        let parts = key.dropFirst((prefix + "p.").count).split(separator: ".", omittingEmptySubsequences: false)
        guard let id = parts.first.map(String.init), isSyncable(id) else { return nil }
        switch parts.count {
        case 1: return (id, .profile)
        case 2:
            guard let unit = ICloudUnit(rawValue: String(parts[1])), unit != .profile else { return nil }
            return (id, unit)
        default: return nil
        }
    }

    public static func isOurs(_ key: String) -> Bool { key.hasPrefix(prefix) }
}

// MARK: - What a value holds

/// A profile's record in iCloud. `locked` is never written by this build (a profile with a PIN
/// sends nothing); a record that says it anyway is never made into a profile.
public struct ICloudProfileRecord: Codable, Equatable, Sendable {
    public var name: String
    public var avatar: ProfileAvatar
    public var locked: Bool?

    public init(name: String, avatar: ProfileAvatar, locked: Bool? = nil) {
        self.name = name
        self.avatar = avatar
        self.locked = locked
    }
}

/// One unit, in the shapes the keep suite and a backup use. Each list is read item by item: one
/// that does not decode is dropped and counted (`unreadable`), never the unit.
public struct ICloudContent: Codable, Sendable {
    public var profile: ICloudProfileRecord?
    /// The marker a deleted profile leaves at its record's key: every TV that has the profile
    /// deletes it. It holds nothing else, not even the name.
    public var deleted: Bool?
    public var settings: [String: BackupValue]?
    /// The keep suite's own rows (`BookmarkRows`), read row by row.
    var bookmarks: StoredList<BookmarkRows.Row>?
    /// Save for Later's rows (`SavedPageRows`), read row by row.
    var savedPages: StoredList<SavedPageRows.Row>?
    public var website: BackupWebsite?
    public var lists: [String: Bool]?
    public var myFilters: BackupMyFilters?
    public var customLists: [CustomBlocklist]?
    public var userscripts: [InstalledUserscript]?
    public var extensions: [InstalledExtension]?
    public var siteRules: [SiteStyleRule]?
    /// Items the decoder dropped; not coded.
    public var unreadable = 0

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case profile, deleted, settings, bookmarks, website, lists, myFilters, customLists, userscripts, extensions
        case siteRules, savedPages
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var dropped = 0
        func list<T: Decodable>(_ key: CodingKeys, _ type: T.Type) throws -> [T]? {
            guard let read = try container.decodeIfPresent(Lossy<T>.self, forKey: key) else { return nil }
            dropped += read.dropped
            return read.values
        }
        func dictionary<T: Decodable>(_ key: CodingKeys, _ type: T.Type) throws -> [String: T]? {
            guard let read = try container.decodeIfPresent(LossyDictionary<T>.self, forKey: key) else { return nil }
            dropped += read.dropped
            return read.values
        }
        profile = try container.decodeIfPresent(ICloudProfileRecord.self, forKey: .profile)
        deleted = try container.decodeIfPresent(Bool.self, forKey: .deleted)
        settings = try dictionary(.settings, BackupValue.self)
        bookmarks = try container.decodeIfPresent(StoredList<BookmarkRows.Row>.self, forKey: .bookmarks)
        dropped += bookmarks?.dropped ?? 0
        savedPages = try container.decodeIfPresent(StoredList<SavedPageRows.Row>.self, forKey: .savedPages)
        dropped += savedPages?.dropped ?? 0
        website = try container.decodeIfPresent(BackupWebsite.self, forKey: .website)
        dropped += website?.unreadable ?? 0
        lists = try dictionary(.lists, Bool.self)
        myFilters = try container.decodeIfPresent(BackupMyFilters.self, forKey: .myFilters)
        customLists = try list(.customLists, CustomBlocklist.self)
        userscripts = try list(.userscripts, InstalledUserscript.self)
        extensions = try list(.extensions, InstalledExtension.self)
        siteRules = try list(.siteRules, SiteStyleRule.self)
        unreadable = dropped
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(profile, forKey: .profile)
        try container.encodeIfPresent(deleted, forKey: .deleted)
        try container.encodeIfPresent(settings, forKey: .settings)
        try container.encodeIfPresent(bookmarks, forKey: .bookmarks)
        try container.encodeIfPresent(savedPages, forKey: .savedPages)
        try container.encodeIfPresent(website, forKey: .website)
        try container.encodeIfPresent(lists, forKey: .lists)
        try container.encodeIfPresent(myFilters, forKey: .myFilters)
        try container.encodeIfPresent(customLists, forKey: .customLists)
        try container.encodeIfPresent(userscripts, forKey: .userscripts)
        try container.encodeIfPresent(extensions, forKey: .extensions)
        try container.encodeIfPresent(siteRules, forKey: .siteRules)
    }

    /// The bookmarks the rows hold.
    public var bookmarkList: [BackupBookmark]? {
        guard let bookmarks, let json = try? StoredList.json(bookmarks.r, version: bookmarks.v) else { return nil }
        return BookmarkRows.decode(json)
    }

    /// The saved pages the rows hold.
    public var savedPageList: [SavedPage]? {
        savedPages.map { SavedPageRows.pages($0.r) }
    }

    /// The bytes the digest is taken over: keys sorted, so the same unit always gives the same.
    public var canonical: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)) ?? Data()
    }

    public var digest: String { RuleListIdentifier.sha256(canonical) }

    /// The unit as a backup file's sections, for the restore that applies it.
    func backupContents(_ unit: ICloudUnit) -> BackupContents {
        var contents = BackupContents()
        switch unit {
        case .profile, .addOns: break
        case .settings: contents.settings = settings ?? [:]
        case .bookmarks: contents.bookmarks = bookmarkList ?? []
        case .savedPages: contents.savedPages = savedPageList ?? []
        case .website: contents.website = website ?? BackupWebsite()
        case .blockLists:
            contents.blockLists = lists ?? [:]
            contents.myFilters = myFilters ?? BackupMyFilters(text: "", isEnabled: true)
            contents.customLists = customLists ?? []
        }
        if let section = unit.section, unreadable > 0 { contents.unreadable[section] = unreadable }
        return contents
    }
}

/// A value as it is stored: `v`, when it was written (`t`, seconds since 1970), the digest of `c`.
public struct ICloudRecord: Codable, Sendable {
    public var v: Int
    public var t: Int
    public var d: String
    public var c: ICloudContent
}

/// Why a value in iCloud is not used.
public enum ICloudProblem: String, Error, Equatable, Sendable {
    /// Its header, length, checksum or JSON does not read, or it lacks what its key says it holds.
    case damaged
    /// A blob version, codec or `v` this build does not know: a newer build may read it.
    case newer
}

public enum ICloudRecords {
    /// The record format this build writes and the newest it reads.
    public static let version = 1
    /// How an older record reaches `version` before it is read (docs/storage.md, Migrations): one
    /// step per change, none yet. A step keeps `d`, the digest of `c` as the other TV wrote it.
    public static let format = JSONFormat(key: "v", current: version, steps: [])

    public static func encode(_ content: ICloudContent, key: String, time: Int) -> Data {
        let record = ICloudRecord(v: version, t: time, d: content.digest, c: content)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return CompactBlob.encode((try? encoder.encode(record)) ?? Data(), codec: .lzma, key: key)
    }

    /// The record stored under `key`, checked as a keep blob is (docs/storage.md, Missing, damaged,
    /// newer).
    /// The marker a profile deleted on some TV leaves at its record's key.
    public static func tombstone(key: String, time: Int) -> Data {
        var content = ICloudContent()
        content.deleted = true
        return encode(content, key: key, time: time)
    }

    public static func decode(_ data: Data, key: String, format: JSONFormat = ICloudRecords.format)
        -> Result<ICloudRecord, ICloudProblem>
    {
        let stored: Data
        do throws(CompactBlob.Failure) {
            stored = try CompactBlob.decode(data, key: key)
        } catch {
            return .failure(error.mayBeNewer ? .newer : .damaged)
        }
        let payload: Data
        switch format.upgrade(stored) {
        case .success(let upgraded): payload = upgraded
        case .failure(.newer): return .failure(.newer)
        case .failure: return .failure(.damaged)
        }
        guard let record = try? JSONDecoder().decode(ICloudRecord.self, from: payload) else {
            return .failure(.damaged)
        }
        if let rows = record.c.bookmarks, rows.v > BookmarkRows.version { return .failure(.newer) }
        if let rows = record.c.savedPages, rows.v > SavedPageRows.version { return .failure(.newer) }
        guard let unit = ICloudKeys.parse(key)?.unit, record.c.holds(unit) else { return .failure(.damaged) }
        return .success(record)
    }
}

extension ICloudContent {
    /// Whether this has the part `unit` is made of.
    func holds(_ unit: ICloudUnit) -> Bool {
        switch unit {
        case .profile: profile != nil || deleted == true
        case .settings: settings != nil
        case .bookmarks: bookmarks != nil
        case .savedPages: savedPages != nil
        case .website: website != nil
        case .blockLists: lists != nil
        case .addOns: userscripts != nil && extensions != nil
        }
    }
}

// MARK: - Reading a profile's units

extension ICloudContent {
    /// Unit `unit` of the profile `source` reads, through the backup's allowlist: only the unit's
    /// keys, never a suite whole. Add-ons are their records alone: no code, nothing they store.
    @MainActor public static func read(_ unit: ICloudUnit, of source: some BackupSource, profile: Profile)
        -> ICloudContent
    {
        var content = ICloudContent()
        switch unit {
        case .profile:
            content.profile = ICloudProfileRecord(name: profile.name, avatar: profile.avatar)
        case .settings:
            content.settings = ProfileBackup.contents(of: source, sections: [.settings]).settings ?? [:]
        case .bookmarks:
            let marks = BookmarkRows.decode(source.storedValue(forKey: BackupKeys.bookmarks) as? Data) ?? []
            content.bookmarks = BookmarkRows.encode(marks).flatMap {
                try? JSONDecoder().decode(StoredList<BookmarkRows.Row>.self, from: $0)
            }
        case .savedPages:
            let pages = SavedPageRows.decode(source.storedValue(forKey: BackupKeys.savedPages) as? Data) ?? []
            content.savedPages = SavedPageRows.encode(pages).flatMap {
                try? JSONDecoder().decode(StoredList<SavedPageRows.Row>.self, from: $0)
            }
        case .website:
            var website = ProfileBackup.contents(of: source, sections: [.website]).website ?? BackupWebsite()
            website.unreadable = 0
            content.website = website
        case .blockLists:
            let lists = ProfileBackup.contents(of: source, sections: [.blockLists])
            content.lists = lists.blockLists ?? [:]
            content.myFilters = lists.myFilters ?? BackupMyFilters(text: "", isEnabled: true)
            // A list's trusted-rules answer is this TV's: a restore never brings it either.
            content.customLists = (lists.customLists ?? []).map { list in
                var list = list
                list.trustedRules = nil
                return list
            }
        case .addOns:
            let records = ICloudAddOns.records(of: source)
            content.userscripts = records.userscripts
            content.extensions = records.extensions
            content.siteRules = records.siteRules
        }
        return content
    }
}

// MARK: - Budget

public enum ICloudBudget {
    /// Apple allows 1 MB of values and 1,024 keys per app and user (NSUbiquitousKeyValueStore.h,
    /// tvOS 27.2 SDK); the app keeps under these, so a count a little different from Apple's
    /// never reaches the quota.
    public static let maxBytes = 900 * 1024
    public static let maxKeys = 1_000

    /// Whether `bytes` under `key` fit with every other value under the app's name.
    public static func fits(key: String, bytes: Int, in store: some ICloudStore) -> Bool {
        let others = store.keys.filter { ICloudKeys.isOurs($0) && $0 != key }
        return used(by: others, in: store) + bytes <= maxBytes && others.count + 1 <= maxKeys
    }

    /// The bytes every value under the app's name takes.
    public static func used(in store: some ICloudStore) -> Int {
        used(by: store.keys.filter(ICloudKeys.isOurs), in: store)
    }

    private static func used(by keys: [String], in store: some ICloudStore) -> Int {
        keys.reduce(0) { $0 + (store.data(forKey: $1)?.count ?? 0) }
    }
}

// MARK: - Add-ons from iCloud

/// The add-on records after a unit from iCloud is applied, and what goes with it. Records only
/// travel, so a record new here, or with new code, arrives held for the TV's Install
/// (`RestoredAddOns`) and without its code (Needs Reinstalling until it is fetched again).
public struct ICloudAddOnWrite: Equatable, Sendable {
    public var userscripts: [InstalledUserscript] = []
    public var extensions: [InstalledExtension] = []
    public var siteRules: [SiteStyleRule] = []
    /// Gone from iCloud's list: removed here with their code and what they stored, as Delete.
    public var removedUserscripts: [String] = []
    public var removedExtensions: [String] = []
    /// Updated on the other TV: their old code goes; what they stored stays.
    public var newCodeUserscripts: [String] = []
    public var newCodeExtensions: [String] = []
    public var report = SectionReport()
}

public enum ICloudAddOns {
    public struct Records: Equatable, Sendable {
        public var userscripts: [InstalledUserscript]
        public var extensions: [InstalledExtension]
        public var siteRules: [SiteStyleRule]
    }

    /// The profile's add-on records as stored, the ones a backup reads.
    @MainActor public static func records(of source: some BackupSource) -> Records {
        func stored<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
            ListJSON.decode(T.self, from: source.storedValue(forKey: key) as? Data)
        }
        return Records(
            userscripts: (stored(BackupKeys.userscripts, [InstalledUserscript].self) ?? [])
                .filter { AddOnPaths.isUserscriptID($0.id) },
            extensions: (stored(BackupKeys.extensions, [InstalledExtension].self) ?? [])
                .filter { ExtensionID.isValid($0.id) },
            siteRules: stored(BackupKeys.siteRules, SiteStyleRules.self)?.rules ?? [])
    }

    /// What applying iCloud's records to the ones here does. At first contact nothing here is
    /// removed or changed (a Merge); after it, iCloud's list is the list (a Replace), keeping the
    /// code of every record whose digests did not change. Nil when the result would not fit the
    /// records' share in the keep suite.
    public static func plan(_ remote: ICloudContent, here: Records, firstContact: Bool) -> ICloudAddOnWrite? {
        var write = ICloudAddOnWrite()
        var report = SectionReport()
        report.skip(.invalid, remote.unreadable)
        let remoteScripts = remote.userscripts ?? []
        let remoteExtensions = remote.extensions ?? []

        // Userscripts. Built-in ones ship with the app: only their switches are the profile's.
        var scripts: [InstalledUserscript] = []
        for local in here.userscripts where local.isBuiltIn {
            var record = local
            if !firstContact, let theirs = remoteScripts.first(where: { $0.isBuiltIn && $0.id == local.id }) {
                record.isEnabled = theirs.isEnabled
                record.runsInPrivateTabs = theirs.runsInPrivateTabs
                if record != local { report.changed += 1 }
            }
            scripts.append(record)
        }
        let localScripts = Dictionary(
            here.userscripts.filter { !$0.isBuiltIn }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        for theirs in remoteScripts where !theirs.isBuiltIn {
            guard AddOnPaths.isUserscriptID(theirs.id), !theirs.id.hasPrefix("builtin."),
                seen.insert(theirs.id).inserted, ProfileBackup.isDigest(theirs.sha256),
                theirs.requires.allSatisfy({ ProfileBackup.isDigest($0.sha256) }),
                theirs.resourcesSHA256.map(ProfileBackup.isDigest) ?? true
            else {
                report.skip(.invalid)
                continue
            }
            if let mine = localScripts[theirs.id] {
                if firstContact {
                    scripts.append(mine)
                    report.kept += 1
                } else if sameCode(mine, theirs) {
                    var record = mine
                    let wanted = theirs.held ?? theirs.isEnabled
                    if record.held != nil { record.held = wanted } else { record.isEnabled = wanted }
                    record.runsInPrivateTabs = theirs.runsInPrivateTabs
                    if record != mine { report.changed += 1 }
                    scripts.append(record)
                } else {
                    scripts.append(arriving(theirs))
                    write.newCodeUserscripts.append(theirs.id)
                    report.changed += 1
                    report.needsReinstall += 1
                }
            } else {
                scripts.append(arriving(theirs))
                report.added += 1
                report.needsReinstall += 1
            }
        }
        for mine in here.userscripts where !mine.isBuiltIn && !seen.contains(mine.id) {
            if firstContact {
                scripts.append(mine)
            } else {
                write.removedUserscripts.append(mine.id)
                report.removed += 1
            }
        }

        // Extensions.
        var extensions: [InstalledExtension] = []
        let localExtensions = Dictionary(here.extensions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seenExtensions = Set<String>()
        for theirs in remoteExtensions {
            guard ExtensionID.isValid(theirs.id), seenExtensions.insert(theirs.id).inserted,
                ProfileBackup.isDigest(theirs.sha256)
            else {
                report.skip(.invalid)
                continue
            }
            if let mine = localExtensions[theirs.id] {
                if firstContact {
                    extensions.append(mine)
                    report.kept += 1
                } else if mine.sha256 == theirs.sha256 {
                    var record = mine
                    let wanted = theirs.held ?? theirs.isEnabled
                    if record.held != nil { record.held = wanted } else { record.isEnabled = wanted }
                    record.runsInPrivateTabs = theirs.runsInPrivateTabs
                    if record != mine { report.changed += 1 }
                    extensions.append(record)
                } else {
                    extensions.append(arriving(theirs))
                    write.newCodeExtensions.append(theirs.id)
                    report.changed += 1
                    report.needsReinstall += 1
                }
            } else {
                extensions.append(arriving(theirs))
                report.added += 1
                report.needsReinstall += 1
            }
        }
        for mine in here.extensions where !seenExtensions.contains(mine.id) {
            if firstContact {
                extensions.append(mine)
            } else {
                write.removedExtensions.append(mine.id)
                report.removed += 1
            }
        }
        guard ProfileBackup.addOnsFit(scripts, extensions) else { return nil }

        // Site rules, each checked as Hide an Element and per-site CSS check it.
        var rules = firstContact ? here.siteRules : []
        var candidates: [SiteStyleRule] = []
        for rule in remote.siteRules ?? [] {
            var probe = SiteStyleRules()
            guard ProfileBackup.isSite(rule.site), probe.add(rule) == .added, let clean = probe.rules.first else {
                report.skip(.invalid)
                continue
            }
            let same = { (other: SiteStyleRule) in
                other.site == clean.site && other.kind == clean.kind && other.text == clean.text
            }
            guard !rules.contains(where: same), !candidates.contains(where: same) else { continue }
            candidates.append(clean)
        }
        let (fitted, _, full) = ProfileBackup.appendFitting(candidates, to: rules, share: DefaultsBudget.siteRules)
        rules = fitted
        report.skip(.full, full)

        write.userscripts = scripts
        write.extensions = extensions
        write.siteRules = rules
        write.report = report
        return write
    }

    /// Writes `write` as a restore writes add-ons, without touching what kept add-ons stored.
    @MainActor public static func write(_ write: ICloudAddOnWrite, to sink: some BackupSink) {
        for id in write.removedUserscripts {
            sink.removeAddOnFiles(at: AddOnPaths.userscriptFolder(id))
            for owner in [AddOnPaths.owner(userscript: id)] + AddOnPaths.otherOwners(userscript: id) {
                sink.replaceScriptValues([:], owner: owner)
            }
        }
        for id in write.removedExtensions {
            sink.removeAddOnFiles(at: AddOnPaths.extensionFile(id))
            for owner in [AddOnPaths.owner(extension: id), AddOnPaths.hostOwner(extension: id)]
                + AddOnPaths.otherOwners(extension: id)
            {
                sink.replaceScriptValues([:], owner: owner)
            }
        }
        for id in write.newCodeUserscripts { sink.removeAddOnFiles(at: AddOnPaths.userscriptFolder(id)) }
        for id in write.newCodeExtensions { sink.removeAddOnFiles(at: AddOnPaths.extensionFile(id)) }
        let encoder = JSONEncoder()
        sink.setStoredValue(try? encoder.encode(write.userscripts), forKey: BackupKeys.userscripts)
        sink.setStoredValue(try? encoder.encode(write.extensions), forKey: BackupKeys.extensions)
        sink.setStoredValue(try? encoder.encode(SiteStyleRules(rules: write.siteRules)), forKey: BackupKeys.siteRules)
    }

    private static func sameCode(_ a: InstalledUserscript, _ b: InstalledUserscript) -> Bool {
        a.sha256 == b.sha256 && a.requires.map(\.sha256) == b.requires.map(\.sha256)
            && a.resourcesSHA256 == b.resourcesSHA256
    }

    /// A record from iCloud as it lands: held for the TV's Install, with the other TV's switch
    /// kept beside it, whatever that switch was. Nothing of it runs before the TV says Install.
    static func arriving(_ record: InstalledUserscript) -> InstalledUserscript {
        var record = record
        record.sourceURL = record.sourceURL.flatMap { BookmarkFile.webURL($0)?.absoluteString }
        record.fileName = record.fileName.map(ProfileBackup.cleanFileName)
        return RestoredAddOns.hold(record)
    }

    static func arriving(_ record: InstalledExtension) -> InstalledExtension {
        var record = record
        record.fileName = record.fileName.map(ProfileBackup.cleanFileName)
        return RestoredAddOns.hold(record)
    }
}

// MARK: - Applying a unit

extension ICloudContent {
    /// Writes unit `unit` of this into the profile `target` holds: a restore's Merge at first
    /// contact, its Replace after, with every check and budget of a restore. Nil when nothing
    /// was written (the add-ons would not fit their share).
    @MainActor public func apply(
        _ unit: ICloudUnit, to target: some BackupSource & BackupSink, firstContact: Bool, context: RestoreContext
    ) -> SectionReport? {
        switch unit {
        case .profile:
            return nil
        case .addOns:
            guard
                let write = ICloudAddOns.plan(self, here: ICloudAddOns.records(of: target), firstContact: firstContact)
            else { return nil }
            ICloudAddOns.write(write, to: target)
            return write.report
        case .settings, .blockLists, .website, .bookmarks, .savedPages:
            guard let section = unit.section else { return nil }
            let current = ProfileBackup.contents(of: target, sections: [section])
            let plan = ProfileBackup.plan(
                backupContents(unit), current: current, sections: [section], mode: firstContact ? .merge : .replace,
                context: context)
            ProfileBackup.write(plan, to: target)
            return plan.report[section] ?? SectionReport()
        }
    }
}

// MARK: - The engine

/// The key-value store, as the engine uses it (`NSUbiquitousKeyValueStore` in the app, memory in
/// the tests).
public protocol ICloudStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data, forKey key: String)
    func remove(forKey key: String)
    /// Every key the store holds.
    var keys: [String] { get }
}

/// The app's side: the TV's profiles and the places of each.
@MainActor public protocol ICloudSyncHost: AnyObject {
    /// The TV's profiles, the default one first.
    var profiles: [Profile] { get }
    /// The open profile, whose libraries hold it in memory; nil while none is open.
    var openProfileID: String? { get }
    /// Profile `id`'s keep suite and add-on folders, to read and write.
    func target(for id: String) -> any BackupSource & BackupSink
    /// Keys of profile `id`'s keep suite that do not read on this TV (damaged, newer).
    func unreadableKeys(of id: String) -> Set<String>
    var restoreContext: RestoreContext { get }
    /// Makes a profile from iCloud's record; false when the list has no room.
    func addProfile(_ id: String, name: String, avatar: ProfileAvatar) -> Bool
    func updateProfile(_ id: String, name: String, avatar: ProfileAvatar)
    /// A unit from iCloud was written into profile `id`.
    func didApply(_ unit: ICloudUnit, to id: String, report: SectionReport?)
    /// The open profile has iCloud's data for the first time: open it again so it reads it.
    func reopenOpenProfile()
    /// Profiles deleted on this TV whose data it keeps (Recently Deleted).
    var recentlyDeleted: [DeletedProfile] { get }
    /// Another TV deleted profile `id`: it goes here too, for good, keeping nothing (the TV that
    /// deleted it keeps the data). The open profile is left for another first.
    func deleteProfile(_ id: String)
    func loadState() -> ICloudSyncState
    func saveState(_ state: ICloudSyncState)
    func log(_ line: String)
}

/// What the engine remembers between passes, in the device's suite (`icloud.state`).
public struct ICloudSyncState: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        /// The digest of this TV's unit and of iCloud's when the two were last the same.
        public var local: String?
        public var remote: String?
        /// This TV's unit as the last pass saw it, and when that changed (seconds since 1970).
        public var seen: String?
        public var changed: Int?
    }

    public var entries: [String: Entry] = [:]
    /// Profiles another TV removed from iCloud: kept here, copied no more until sync is turned
    /// off and on.
    public var localOnly: Set<String> = []
    /// Profiles restored from Recently Deleted here whose marker in iCloud the next pass takes
    /// away. Kept when sync is off or the account changes, so the marker can never delete a
    /// profile the person just brought back.
    public var restored: Set<String> = []

    public init() {}

    private enum CodingKeys: String, CodingKey { case entries, localOnly, restored }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = try container.decodeIfPresent([String: Entry].self, forKey: .entries) ?? [:]
        localOnly = try container.decodeIfPresent(Set<String>.self, forKey: .localOnly) ?? []
        restored = try container.decodeIfPresent(Set<String>.self, forKey: .restored) ?? []
    }

    func hasEntries(of id: String) -> Bool { entries.keys.contains { ICloudKeys.parse($0)?.id == id } }

    mutating func forget(_ id: String) { entries = entries.filter { ICloudKeys.parse($0.key)?.id != id } }
}

/// What the last pass found, for Settings > iCloud.
public struct ICloudStatus: Equatable, Sendable {
    public struct Item: Hashable, Sendable {
        public var profile: String
        public var unit: ICloudUnit
    }

    /// Units not written for lack of room (their copy in iCloud, if any, is out of date).
    public var noRoom: [Item] = []
    /// Units in iCloud this build does not read, or keep data this TV does not read.
    public var unreadable: [Item] = []
    /// The open profile's units with a change from iCloud waiting for its next opening.
    public var waiting: [ICloudUnit] = []
    /// Profiles in iCloud the TV's list has no room for.
    public var profilesWaiting = 0
    public var localOnly: [String] = []

    public init() {}
}

/// Whether iCloud can be used at all. Anything but `available` reads and writes nothing, and the
/// app works on this TV alone.
public enum ICloudAvailability: String, Sendable {
    case available
    /// No iCloud account for this Apple TV user (`ubiquityIdentityToken` is nil).
    case noAccount
    /// A build without the key-value store's entitlement (`synchronize()` says false).
    case noEntitlement

    public static func check(hasAccount: Bool, storeAnswers: Bool) -> ICloudAvailability {
        guard hasAccount else { return .noAccount }
        return storeAnswers ? .available : .noEntitlement
    }
}

/// The value Settings' iCloud row shows. Sync with iCloud on and no account signed in read "On",
/// though nothing was copied (first-time walkthrough, 2026-12-16).
public enum ICloudRowValue: Equatable, Sendable {
    case on
    case off
    /// On, with no iCloud account for this Apple TV user.
    case notSignedIn
    /// On, in a build without the store's entitlement.
    case unavailable

    public init(isOn: Bool, availability: ICloudAvailability) {
        guard isOn else {
            self = .off
            return
        }
        switch availability {
        case .available: self = .on
        case .noAccount: self = .notSignedIn
        case .noEntitlement: self = .unavailable
        }
    }
}

@MainActor public final class ICloudSync {
    private let store: any ICloudStore
    private let host: any ICloudSyncHost
    private var state: ICloudSyncState
    /// Seconds since 1970; a test sets its own clock.
    public var now: () -> Int = { Int(Date().timeIntervalSince1970) }
    public private(set) var status = ICloudStatus()
    /// Log lines already written this run: each finding is logged once, not at every pass.
    private var said: Set<String> = []
    /// Set by the app from the account and the store; a pass does nothing unless `available`.
    public var availability = ICloudAvailability.available

    public init(store: any ICloudStore, host: any ICloudSyncHost) {
        self.store = store
        self.host = host
        state = host.loadState()
    }

    // MARK: Passes

    /// Compares every unit of every profile with iCloud. `opening`: the profile about to open,
    /// whose changes from iCloud land now, before anything of it is read.
    @discardableResult
    public func sync(opening: String? = nil) -> ICloudStatus {
        guard availability == .available else {
            say(
                availability == .noAccount
                    ? "iCloud: no iCloud account for this Apple TV user; nothing is copied, the app works on this TV alone"
                    : "iCloud: this build has no key-value store entitlement; nothing is copied")
            status = ICloudStatus()
            return status
        }
        var status = ICloudStatus()
        var reopen = false
        clearRestoredMarkers()
        // Deleted on this TV: their copy in iCloud goes with them, before anything arrives, or
        // the copy would make the profile again, and the marker left in its place deletes it on
        // the other TVs.
        deletedHere()
        // Deleted on another TV: it goes here too.
        let deletedElsewhere = deletionsFromElsewhere()
        arrivals(&status)
        let profiles = host.profiles
        let here = Set(profiles.map(\.id))
        state.localOnly.formIntersection(here)
        for profile in profiles {
            let id = profile.id
            guard ICloudKeys.isSyncable(id), !state.localOnly.contains(id), !deletedElsewhere.contains(id) else {
                continue
            }
            if profile.hasPIN {
                if state.hasEntries(of: id) { removeKeys(of: id, why: "it has a PIN now") }
                continue
            }
            if let header = ICloudKeys.key(id, .profile), store.data(forKey: header) == nil,
                state.entries[header]?.remote != nil
            {
                state.forget(id)
                state.localOnly.insert(id)
                say(
                    "iCloud: profile \(place(of: id)) was removed from iCloud on another TV; it stays here, on this TV only"
                )
                continue
            }
            let mayApply = id != host.openProfileID || id == opening
            let target = host.target(for: id)
            let unreadable = host.unreadableKeys(of: id)
            for unit in ICloudUnit.allCases {
                guard unit.keepKeys.allSatisfy({ !unreadable.contains($0) }) else {
                    status.unreadable.append(.init(profile: id, unit: unit))
                    say("iCloud: profile \(place(of: id)) \(unit.rawValue) does not read on this TV; not copied")
                    continue
                }
                switch reconcile(unit, of: profile, target: target, mayApply: mayApply, &status) {
                case .waiting(let first):
                    status.waiting.append(unit)
                    if first { reopen = true }
                default: break
                }
            }
        }
        status.localOnly = state.localOnly.sorted()
        host.saveState(state)
        self.status = status
        if reopen { host.reopenOpenProfile() }
        return status
    }

    private enum Outcome {
        case same, pushed, applied
        case waiting(first: Bool)
        case refused, unreadable, kept
    }

    private func reconcile(
        _ unit: ICloudUnit, of profile: Profile, target: any BackupSource & BackupSink, mayApply: Bool,
        _ status: inout ICloudStatus
    ) -> Outcome {
        let id = profile.id
        guard let key = ICloudKeys.key(id, unit) else { return .same }
        let local = ICloudContent.read(unit, of: target, profile: profile)
        let digest = local.digest
        var entry = state.entries[key] ?? .init()
        if entry.seen != digest {
            entry.seen = digest
            entry.changed = now()
        }
        defer { state.entries[key] = entry }
        guard let data = store.data(forKey: key) else {
            return push(local, digest: digest, key: key, unit: unit, of: id, &entry, &status) ? .pushed : .refused
        }
        let record: ICloudRecord
        switch ICloudRecords.decode(data, key: key) {
        case .failure(let problem):
            status.unreadable.append(.init(profile: id, unit: unit))
            say(
                "iCloud: profile \(place(of: id)) \(unit.rawValue) in iCloud is \(problem == .newer ? "from a newer build" : "damaged"); kept as it is, not used"
            )
            return .unreadable
        case .success(let read):
            record = read
        }
        if record.d == digest {
            entry.local = digest
            entry.remote = digest
            return .same
        }
        let first = entry.local == nil && entry.remote == nil
        let localChanged = entry.local != digest
        let remoteChanged = entry.remote != record.d
        if !first, !remoteChanged {
            guard localChanged else { return .same }
            return push(local, digest: digest, key: key, unit: unit, of: id, &entry, &status) ? .pushed : .refused
        }
        if !first, localChanged, (entry.changed ?? 0) > record.t {
            say("iCloud: profile \(place(of: id)) \(unit.rawValue) changed here after iCloud's change; this TV's wins")
            return push(local, digest: digest, key: key, unit: unit, of: id, &entry, &status) ? .pushed : .refused
        }
        guard mayApply || unit == .profile else { return .waiting(first: first) }
        let after: ICloudContent
        if unit == .profile {
            guard let theirs = record.c.profile else { return .unreadable }
            host.updateProfile(id, name: theirs.name, avatar: theirs.avatar)
            let updated = host.profiles.first { $0.id == id } ?? profile
            after = ICloudContent.read(.profile, of: target, profile: updated)
            entry.local = after.digest
            entry.remote = record.d
            entry.seen = after.digest
            return .applied
        }
        let report = record.c.apply(unit, to: target, firstContact: first, context: host.restoreContext)
        guard report != nil else {
            status.noRoom.append(.init(profile: id, unit: unit))
            say("iCloud: profile \(place(of: id)) \(unit.rawValue) from iCloud does not fit here; not applied")
            return .refused
        }
        host.didApply(unit, to: id, report: report)
        after = ICloudContent.read(unit, of: target, profile: profile)
        entry.remote = record.d
        entry.local = after.digest
        entry.seen = after.digest
        // A Merge holds what both had: written back, so the other TV gets this one's too. After a
        // Replace the unit is iCloud's, as this build reads it; nothing is written.
        if first, after.digest != record.d {
            _ = push(after, digest: after.digest, key: key, unit: unit, of: id, &entry, &status)
        }
        return .applied
    }

    /// Writes `content` under `key` when it fits the budget.
    private func push(
        _ content: ICloudContent, digest: String, key: String, unit: ICloudUnit, of id: String,
        _ entry: inout ICloudSyncState.Entry, _ status: inout ICloudStatus
    ) -> Bool {
        let value = ICloudRecords.encode(content, key: key, time: now())
        guard ICloudBudget.fits(key: key, bytes: value.count, in: store) else {
            status.noRoom.append(.init(profile: id, unit: unit))
            let used = ICloudBudget.used(in: store) - (store.data(forKey: key)?.count ?? 0)
            say(
                "iCloud: no room for profile \(place(of: id)) \(unit.rawValue) (\(kilobytes(value.count)) KB, \(kilobytes(used)) of \(ICloudBudget.maxBytes / 1024) KB in use)"
            )
            return false
        }
        store.set(value, forKey: key)
        entry.local = digest
        entry.remote = digest
        return true
    }

    /// Profile records in iCloud whose id this TV lacks: made into profiles while the list has
    /// room. One that says it has a PIN never is, nor a deleted profile's marker, nor a profile
    /// this TV deleted and keeps.
    private func arrivals(_ status: inout ICloudStatus) {
        let kept = Set(host.recentlyDeleted.map(\.id))
        for key in store.keys.sorted() {
            guard let (id, unit) = ICloudKeys.parse(key), unit == .profile, id != Profile.defaultID,
                !host.profiles.contains(where: { $0.id == id }), !state.localOnly.contains(id),
                !kept.contains(id), let data = store.data(forKey: key)
            else { continue }
            let decoded = ICloudRecords.decode(data, key: key)
            if case .success(let record) = decoded, record.c.deleted == true { continue }
            guard case .success(let record) = decoded, let theirs = record.c.profile
            else {
                say("iCloud: a profile record does not read; not made here")
                continue
            }
            guard theirs.locked != true else {
                say("iCloud: a profile record says it has a PIN; not made here")
                continue
            }
            if host.addProfile(id, name: theirs.name, avatar: theirs.avatar) {
                host.log("iCloud: made profile \(place(of: id)) from iCloud")
            } else {
                status.profilesWaiting += 1
                say("iCloud: a profile in iCloud has no room in this TV's list; it waits")
            }
        }
    }

    // MARK: Deleting everywhere

    /// What iCloud holds at profile `id`'s record: nothing, its marker, or the live record.
    private enum Header {
        case none, tombstone
        case live(written: Int)
        case unreadable
    }

    private func header(of id: String) -> Header {
        guard let key = ICloudKeys.key(id, .profile), let data = store.data(forKey: key) else { return .none }
        guard case .success(let record) = ICloudRecords.decode(data, key: key) else { return .unreadable }
        return record.c.deleted == true ? .tombstone : .live(written: record.t)
    }

    /// A profile restored here takes its marker away, so the next comparison copies it again as
    /// a first contact and every other TV makes it again.
    private func clearRestoredMarkers() {
        guard !state.restored.isEmpty else { return }
        for id in state.restored.sorted() {
            guard case .tombstone = header(of: id), let key = ICloudKeys.key(id, .profile) else { continue }
            store.remove(forKey: key)
            state.forget(id)
            host.log("iCloud: a restored profile syncs again")
        }
        state.restored = []
    }

    /// Profiles deleted on this TV: the ones the last pass still compared, and the ones kept
    /// under Recently Deleted (deleted while sync was off, too). Each one's keys go and its record
    /// becomes the marker, unless iCloud's record was written after the deletion (another TV
    /// made it live again since) or the profile has a PIN (it never synced).
    private func deletedHere() {
        let kept = Dictionary(host.recentlyDeleted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let present = Set(host.profiles.map(\.id))
        let compared = Set(state.entries.keys.compactMap { ICloudKeys.parse($0)?.id }).subtracting(present)
        for id in compared.union(kept.keys).sorted() where ProfileList.isValidID(id) && !present.contains(id) {
            if let entry = kept[id], entry.profile.hasPIN {
                state.forget(id)
                continue
            }
            switch header(of: id) {
            case .tombstone, .unreadable:
                break
            case .none:
                if compared.contains(id) { removeKeys(of: id, why: "it was deleted on this TV") }
            case .live(let written):
                if let entry = kept[id], written > entry.deleted { break }
                writeTombstone(id)
            }
            state.forget(id)
        }
    }

    private func writeTombstone(_ id: String) {
        for unit in ICloudUnit.allCases where unit != .profile {
            if let key = ICloudKeys.key(id, unit) { store.remove(forKey: key) }
        }
        guard let key = ICloudKeys.key(id, .profile) else { return }
        store.set(ICloudRecords.tombstone(key: key, time: now()), forKey: key)
        host.log("iCloud: a profile deleted on this TV goes from every Apple TV that syncs")
    }

    /// Profiles here whose record in iCloud is a marker: another TV deleted them, so they go here
    /// too. Never the default profile (it is never deleted), a profile with a PIN (it never
    /// synced) or one this TV copies no more.
    private func deletionsFromElsewhere() -> Set<String> {
        var deleted = Set<String>()
        for profile in host.profiles where ProfileList.isValidID(profile.id) && !profile.hasPIN {
            guard !state.localOnly.contains(profile.id), case .tombstone = header(of: profile.id) else { continue }
            let place = place(of: profile.id)
            state.forget(profile.id)
            deleted.insert(profile.id)
            host.log("iCloud: profile \(place) was deleted on another TV; it goes here too")
            host.deleteProfile(profile.id)
        }
        return deleted
    }

    /// Restore brought profile `id` back from Recently Deleted: the next pass takes its marker
    /// away and copies it again.
    public func profileRestored(_ id: String) {
        guard ProfileList.isValidID(id) else { return }
        state.restored.insert(id)
        state.forget(id)
        host.saveState(state)
    }

    // MARK: Removing

    /// Removes profile `id`'s keys from iCloud and forgets them (deleted here, a PIN set).
    private func removeKeys(of id: String, why: String) {
        for unit in ICloudUnit.allCases {
            if let key = ICloudKeys.key(id, unit) { store.remove(forKey: key) }
        }
        state.forget(id)
        host.log("iCloud: removed a profile's copy from iCloud: \(why)")
    }

    /// Sync turned off, or another iCloud account: nothing is remembered, so the next pass is a
    /// first contact. Nothing in iCloud changes.
    public func forget() {
        let restored = state.restored
        state = ICloudSyncState()
        state.restored = restored
        said = []
        status = ICloudStatus()
        host.saveState(state)
    }

    /// Remove from iCloud: every key under the app's name, other TVs' profiles too. Asked for by
    /// the person; the only deletion of iCloud data beyond a profile deleted or given a PIN.
    public func removeAll() -> Int {
        let ours = store.keys.filter(ICloudKeys.isOurs)
        for key in ours { store.remove(forKey: key) }
        forget()
        host.log("iCloud: removed \(ours.count) keys from iCloud")
        return ours.count
    }

    // MARK: Log

    private func say(_ line: String) {
        guard said.insert(line).inserted else { return }
        host.log(line)
    }

    private func place(of id: String) -> Int {
        (host.profiles.firstIndex { $0.id == id } ?? -1) + 1
    }

    private func kilobytes(_ bytes: Int) -> Int { (bytes + 1023) / 1024 }
}
