//
//  Records.swift
//  BrowserStore
//
//  What the store keeps. Shaped so SwiftData can mirror it to CloudKit once the app has an
//  App ID: every property has a default, nothing is `@Attribute(.unique)` and there are no
//  relationships. Uniqueness (one visit record per page, one tab record per tab) is kept by the
//  code that writes them, not by the schema. CloudKit is not set up; the container uses
//  `cloudKitDatabase: .none`.
//

import Foundation
import SwiftData

/// A visited page; one per `URL.normalizedForComparison`.
@Model final class VisitRecord {
    var id = UUID()
    /// `URL.normalizedForComparison` of `address`.
    var key = ""
    /// The URL as visited last, `absoluteString`.
    var address = ""
    var title = ""
    var lastVisited = Date.distantPast
    var visitCount = 0

    #Index<VisitRecord>([\.key], [\.lastVisited], [\.visitCount, \.lastVisited])

    init(id: UUID, key: String, address: String, title: String, lastVisited: Date, visitCount: Int) {
        self.id = id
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

    #Index<ResumeRecord>([\.key], [\.updated])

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

    #Index<SubtitleDelayRecord>([\.key], [\.updated])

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

    #Index<SubtitleFileRecord>([\.key], [\.updated])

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
/// owner; fine to lose, like everything in this store.
@Model final class ScriptValueRecord {
    var owner = ""
    var key = ""
    var value = ""

    #Index<ScriptValueRecord>([\.owner], [\.owner, \.key])

    init(owner: String, key: String, value: String) {
        self.owner = owner
        self.key = key
        self.value = value
    }
}
