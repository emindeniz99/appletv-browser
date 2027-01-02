//
//  StoreRows.swift
//  BrowserStore
//
//  The rows of the churn and add-on data suites (docs/storage.md, Blobs). Each list is a
//  `StoredList` of these under its own key. The coding keys are short and never renamed; a field
//  added later is optional or has a default, so an older blob still reads. Dates are whole seconds
//  (`StoredTime`).
//

import BrowserCore
import CryptoKit
import Foundation

/// The lists of the churn suite: each one's key and share of the suite's cap.
public enum ChurnList: String, CaseIterable, Sendable {
    case history, tabs, positions, delays, subtitles, searches, sent

    /// The bytes the list may take as stored, compressed: together 438 KB of the suite's 450 KB,
    /// the rest for the plist's own bytes (docs/storage.md, The churn suite, from its Measured).
    /// Recent Searches took 2 KB of that rest, five searches of at most 200 characters, and the pages
    /// sent from a phone 4 KB: six addresses, which are seldom long.
    public var share: Int {
        switch self {
        case .history: 220 * 1024
        case .tabs: 120 * 1024
        case .positions: 32 * 1024
        case .delays: 12 * 1024
        case .subtitles: 48 * 1024
        case .searches: 2 * 1024
        case .sent: 4 * 1024
        }
    }

    /// The rows' own format version (`StoredList.v`).
    static let version = 1

    public static let cap = 450 * 1024
}

/// The keys of history's hot suite (docs/storage.md, History: hot and cold): the pages visited
/// since the last merge with copies of the newest, and Frequently Visited as of that merge.
public enum HotList: String, CaseIterable, Sendable {
    case hot, top

    /// The bytes each may take as stored: together 60 KB of the suite's 64 KB.
    public var share: Int {
        switch self {
        case .hot: 56 * 1024
        case .top: 4 * 1024
        }
    }

    public static let cap = 64 * 1024
    /// Fast rather than small: a visit writes hot a second later, at about a millisecond for 250
    /// pages (docs/storage.md, Measured).
    static let codec = CompactBlob.Codec.lzfse
}

/// One page of history.
struct VisitRow: Codable, Sendable, Equatable {
    /// The address as visited last.
    var u: String
    var t: String
    /// The last visit, `StoredTime` seconds: shown, and what "since a moment" deletes by.
    var d: Int
    /// Visits counted: the page's whole count, or with `delta` the visits since the last merge.
    var c: Int
    /// True when `c` counts only the visits since the last merge of a page that may also be in
    /// cold, whose count was not known (stored as `p` in place of `c`); reading cold adds them.
    var delta = false
    /// `lastVisitSequence`: the profile's visit counter at this page's last visit. Newest and
    /// oldest go by it, never by the clock.
    var s: Int

    /// `URL.normalizedForComparison` of `u`, made at load; one row per key.
    var key = ""
    /// `HistoryEntry.id` (`VisitID`), made from the key.
    var id = UUID()
    /// Title and address folded for search (case and diacritics), made when either changes.
    var folded = ""

    private enum CodingKeys: String, CodingKey { case u, t, d, c, p, s }

    init(address: String, title: String, seconds: Int, count: Int, sequence: Int) {
        u = address
        t = title
        d = seconds
        c = count
        s = sequence
        refresh()
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        u = try container.decode(String.self, forKey: .u)
        t = try container.decodeIfPresent(String.self, forKey: .t) ?? ""
        d = try container.decode(Int.self, forKey: .d)
        // `c` is a whole count and `p` the visits since the merge; a row with both is not ours.
        switch (
            try container.decodeIfPresent(Int.self, forKey: .c), try container.decodeIfPresent(Int.self, forKey: .p)
        ) {
        case (.some, .some):
            throw DecodingError.dataCorruptedError(forKey: .p, in: container, debugDescription: "both c and p")
        case (nil, .some(let visits)):
            c = visits
            delta = true
        case (let count, nil):
            c = count ?? 1
        }
        s = try container.decode(Int.self, forKey: .s)
        refresh()
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(u, forKey: .u)
        if !t.isEmpty { try container.encode(t, forKey: .t) }
        try container.encode(d, forKey: .d)
        try container.encode(c, forKey: delta ? .p : .c)
        try container.encode(s, forKey: .s)
    }

    /// Makes the key, id and folded text again from the address and title.
    mutating func refresh() {
        key = URL(string: u)?.normalizedForComparison ?? u
        id = VisitID.uuid(key)
        folded = Self.fold(t) + "\n" + Self.fold(u)
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    var entry: HistoryEntry? {
        URL(string: u).map {
            HistoryEntry(id: id, title: t, url: $0, lastVisited: StoredTime.date(d), visitCount: c)
        }
    }
}

/// A normal tab of the saved session, in tab order; private tabs never get one.
struct TabRow: Codable, Sendable, Equatable {
    var i: UUID
    /// Nil for a tab on the start page.
    var u: String?
    var t: String
    /// The tab's place in the opening order.
    var o: Int
    /// True for the selected tab; left out otherwise.
    var s: Bool?
    /// The WebKit build that wrote `h` (`TabHistory.webKit`).
    var w: String?
    /// `TabHistory.state`: WebKit's back and forward list, archived.
    var h: Data?
    /// `TabHistory.sessionStorage`.
    var x: Data?
    /// Tab History's tree (`NavigationTree`), encoded.
    var r: Data?
    /// The bookmark whose app the tab holds (C32, `WebApp`); left out for any other tab.
    var a: UUID?

    /// The tab without its Back and Forward list, session storage and tree: what is written for
    /// a tab opened long ago when the session passes its share.
    var withoutHistory: TabRow {
        var row = self
        row.w = nil
        row.h = nil
        row.x = nil
        row.r = nil
        return row
    }

    var hasHistory: Bool { h != nil || x != nil || r != nil }
}

/// Where the native player stopped in one video on one page (`PlaybackResume.key`).
struct PositionRow: Codable, Sendable, Equatable {
    var k: String
    var p: Double
    /// Updated, `StoredTime` seconds.
    var u: Int
    /// The page as it was opened, for Continue Watching; empty when unknown.
    var a = ""
    var t = ""
    /// The video's length in seconds; 0 while unknown.
    var d = 0.0

    private enum CodingKeys: String, CodingKey { case k, p, u, a, t, d }

    init(key: String, position: Double, seconds: Int) {
        k = key
        p = position
        u = seconds
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        k = try container.decode(String.self, forKey: .k)
        p = try container.decode(Double.self, forKey: .p)
        u = try container.decode(Int.self, forKey: .u)
        a = try container.decodeIfPresent(String.self, forKey: .a) ?? ""
        t = try container.decodeIfPresent(String.self, forKey: .t) ?? ""
        d = try container.decodeIfPresent(Double.self, forKey: .d) ?? 0
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(k, forKey: .k)
        try container.encode(p, forKey: .p)
        try container.encode(u, forKey: .u)
        if !a.isEmpty { try container.encode(a, forKey: .a) }
        if !t.isEmpty { try container.encode(t, forKey: .t) }
        if d > 0 { try container.encode(d, forKey: .d) }
    }
}

/// The subtitle delay chosen for one video (the same key as `PositionRow`), never 0.
struct DelayRow: Codable, Sendable, Equatable {
    var k: String
    var d: Double
    var u: Int
}

/// One of Recent Searches (`RecentSearch`): what was searched and when.
struct RecentSearchRow: Codable, Sendable, Equatable {
    var t: String
    var u: Int
}

/// One page a phone sent (`SentPage`): its address, its title and when it opened.
struct SentRow: Codable, Sendable, Equatable {
    var a: String
    var t: String
    var u: Int
}

/// A subtitle file sent from the phone for one video (`SubtitleFile.Entry`).
struct SubtitleRow: Codable, Sendable, Equatable {
    var k: String
    var n: String
    /// The cues' JSON (`SubtitleFile.Entry.encoded`) as text: as data it would be base64 in the
    /// row's JSON, a third larger before compression.
    var c: String
    /// `SubtitleFile.Entry.size`, for the cap without reading the cues.
    var s: Int
    var u: Int
}

/// One value an add-on stored: its key and its JSON text.
struct AddOnValueRow: Codable, Sendable, Equatable {
    var k: String
    var v: String
}

/// A page's `HistoryEntry.id`: the first 16 bytes of the SHA-256 of its key, so the id stays the
/// same across launches with nothing more stored, and the phone's Library can delete by it.
enum VisitID {
    static func uuid(_ key: String) -> UUID {
        let digest = Array(SHA256.hash(data: Data(key.utf8)))
        return UUID(
            uuid: (
                digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7], digest[8],
                digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]
            ))
    }
}
