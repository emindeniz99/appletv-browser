//
//  Records.swift
//  BrowserStore
//
//  What the store keeps, as SwiftData models over `CompactDataStore` (compressed columns in
//  UserDefaults; docs/storage.md, The store). There are no relationships and nothing is
//  `@Attribute(.unique)`: uniqueness (one visit record per page, one tab record per tab) is kept by
//  the code that writes them. The data store keeps no index; it holds every record in memory.
//

import Foundation
import SwiftData

/// A visited page; one per `URL.normalizedForComparison`.
@Model final class VisitRecord {
    /// The page's number, given in order and never stored twice (`BrowserStore.nextVisitNumber`):
    /// what `HistoryEntry.id` is made from (`VisitID`), and which history segment holds the page.
    var number = 0
    /// `URL.normalizedForComparison` of `address`; not stored, made again from it at load.
    var key = ""
    /// The URL as visited last, `absoluteString`.
    var address = ""
    var title = ""
    var lastVisited = Date.distantPast
    var visitCount = 0

    init(number: Int, key: String, address: String, title: String, lastVisited: Date, visitCount: Int) {
        self.number = number
        self.key = key
        self.address = address
        self.title = title
        self.lastVisited = lastVisited
        self.visitCount = visitCount
    }
}

/// A normal tab of the saved session; private tabs never get one.
@Model final class TabRecord {
    var id = UUID()
    /// Nil for a tab on the start page.
    var address: String?
    var title = ""
    var opened = 0
    /// The tab's place in the tab strip.
    var position = 0
    var isSelected = false
    /// `TabHistory`: WebKit's back and forward list, archived; nil when not kept.
    var historyState: Data?
    /// The WebKit build that wrote `historyState`.
    var historyWebKit = ""
    /// The tab's session storage as WebKit serialised it, or nil.
    var sessionStorage: Data?
    /// Tab History's tree (`NavigationTree`), encoded; nil when not kept.
    var historyTree: Data?

    init(id: UUID) {
        self.id = id
    }
}

/// Where the native player stopped in one video on one page (`PlaybackResume.key`); normal tabs
/// only. At most `PlaybackResume.maxEntries`, the newest.
@Model final class ResumeRecord {
    var key = ""
    var position = 0.0
    var updated = Date.distantPast
    /// The page the video plays on, as it was opened (`absoluteString`), for Continue Watching;
    /// empty for a position saved before it was kept.
    var pageAddress = ""
    /// The page's or the video's title.
    var title = ""
    /// The video's length in seconds; 0 while unknown.
    var duration = 0.0

    init(key: String, position: Double, updated: Date) {
        self.key = key
        self.position = position
        self.updated = updated
    }
}

/// The subtitle delay chosen for one video (`SubtitleDelay.key`, the same identity as
/// `ResumeRecord`); normal tabs only, and only a delay other than 0. At most
/// `SubtitleDelay.maxEntries`, the newest.
@Model final class SubtitleDelayRecord {
    var key = ""
    var delay = 0.0
    var updated = Date.distantPast

    init(key: String, delay: Double, updated: Date) {
        self.key = key
        self.delay = delay
        self.updated = updated
    }
}

/// A subtitle file sent from the phone for one video (`PlaybackResume.key`, as `ResumeRecord`):
/// its name and its cues, encoded (`SubtitleFile.Entry`); normal tabs only. At most
/// `SubtitleFile.maxEntries`, the newest, and `SubtitleFile.maxStoredBytes` of `size` in all.
@Model final class SubtitleFileRecord {
    var key = ""
    var name = ""
    var cues = Data()
    /// `SubtitleFile.Entry.size`, for the cap without reading the cues.
    var size = 0
    var updated = Date.distantPast

    init(key: String, name: String, cues: Data, size: Int, updated: Date) {
        self.key = key
        self.name = name
        self.cues = cues
        self.size = size
        self.updated = updated
    }
}

/// One value a userscript (`GM_setValue`) or an extension (`storage.local`) stored. `owner` is
/// `userscript:<id>` or `extension:<id>`, `value` the JSON text. Within `ScriptStorageBudget` per
/// owner.
@Model final class ScriptValueRecord {
    var owner = ""
    var key = ""
    var value = ""

    init(owner: String, key: String, value: String) {
        self.owner = owner
        self.key = key
        self.value = value
    }
}

/// A visit's `HistoryEntry.id`: its number in the last eight bytes of a fixed UUID, so the id stays
/// the same across launches with nothing more stored.
enum VisitID {
    private static let prefix: [UInt8] = [0x57, 0x42, 0x56, 0x49, 0x53, 0x49, 0x54, 0x00]

    static func uuid(_ number: Int) -> UUID {
        let value = UInt64(bitPattern: Int64(number)).bigEndian
        let bytes = prefix + withUnsafeBytes(of: value) { Array($0) }
        return UUID(
            uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9],
                bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            ))
    }

    static func number(_ id: UUID) -> Int? {
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        guard Array(bytes[0..<8]) == prefix else { return nil }
        return Int(Int64(bitPattern: bytes[8..<16].reduce(0) { $0 << 8 | UInt64($1) }))
    }
}

/// One value of what UserDefaults held before (docs/storage.md, Preferences): a setting, a
/// per-site list, the bookmarks, the add-on records, keyed as the app named them in UserDefaults;
/// `value` is the value as a binary property list (`StoreDefaults`). Every profile's store has
/// them, and so does the device's store.
@Model final class PreferenceRecord {
    var key = ""
    var value = Data()

    init(key: String, value: Data) {
        self.key = key
        self.value = value
    }
}
