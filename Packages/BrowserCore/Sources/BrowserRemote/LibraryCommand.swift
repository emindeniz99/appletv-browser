//
//  LibraryCommand.swift
//  BrowserRemote
//
//  The phone's Library (docs/remote.md, The Library on the phone): what it reads (`lib`, answered
//  to that phone only) and the edits of bookmarks (`bm`), Save for Later (`saved`), history
//  (`hist`) and Website Settings (`web`). An edit of many items is one command with a list of ids, applied together on the TV.
//  Everything is checked here, as in `RemoteCommand`: ids are UUIDs, lists have a length limit,
//  text is one line.
//

import Foundation

public enum LibraryCommand: Sendable, Equatable {
    /// Every bookmark, in the TV's order (`lib` with `op: bookmarks`).
    case bookmarks
    /// `count` entries of history, newest first, from entry `from`, matching `query` when it is
    /// not empty (`lib` with `op: history`; `count` is `historyPage` unless the phone asks again
    /// for the pages it shows, at most `maxHistory`). The TV searches. Not `n`: every phone message
    /// carries its counter under that name.
    case history(query: String, from: Int, count: Int)
    /// Every site with a setting of its own (`lib` with `op: websites`).
    case websites
    /// Every page of Save for Later, newest saved first (`lib` with `op: saved`).
    case savedPages

    /// Delete pages from Save for Later (`saved` with `op: delete`).
    case deleteSaved([UUID])
    /// Mark as Read (`on`) or Mark as Unread (`saved` with `op: read`).
    case markSaved([UUID], read: Bool)

    /// A typed address as a bookmark, or a favourite (`bm` with `op: add`); the TV reads the
    /// address as the address bar does, and an empty title becomes the site's name.
    case addBookmark(address: String, title: String, favorite: Bool)
    /// What the phone changed of a bookmark (`bm` with `op: edit`): its title, its address, a
    /// favourite's Open as App (C32), one or more of them. A field the message leaves out stays as
    /// the TV has it, so a phone whose copy of the list is older than the TV's sends back nothing
    /// it did not change (docs/bugs/2026-12-18-phone-edit-sends-stale-bookmark.md).
    case editBookmark(UUID, title: String?, address: String?, opensAsApp: Bool?)
    case deleteBookmarks([UUID])
    /// Make Favorite (`on`) or Remove from Favorites (`bm` with `op: favorite`).
    case favorite([UUID], on: Bool)
    /// Sort A–Z: the favourites' order by title (`bm` with `op: sort`).
    case sortFavorites
    /// Delete All: the favourites only, or every bookmark (`bm` with `op: deleteAll`).
    case deleteAllBookmarks(favoritesOnly: Bool)

    case deleteHistory([UUID])
    /// Delete All from This Site: every entry of the site of entry `id` (`hist` with `op: site`).
    case deleteHistorySite(UUID)
    case clearHistory(HistoryRange)

    /// Reset whole sites (`web` with `op: reset` and `sites`).
    case resetSites([String])
    /// One setting of one site back to Default (`web` with `op: reset`, `site` and `kind`, a
    /// `WebsiteSettingsIndex.Kind` name the TV checks).
    case resetSetting(site: String, kind: String)

    /// The parts of history Clear takes; BrowserCore's `HistoryClearRange` has the same names
    /// (a test holds them together).
    public enum HistoryRange: String, Sendable, CaseIterable {
        case hour, today, yesterday, all
    }

    /// The most ids one command carries: 300 UUIDs are about 12 KB of JSON, within the 16 KB a
    /// phone's message may hold. The panel sends a larger selection in commands of this size.
    public static let maxIDs = 300
    /// History comes in pages of this many entries.
    public static let historyPage = 50
    /// The most entries one answer carries: a page open on the phone asks again for what it
    /// shows when history changes.
    public static let maxHistory = 500
    /// The farthest entry a page of history may start at.
    public static let maxOffset = 1_000_000
    /// A site is a host: at most 253 characters.
    public static let maxSite = 253
    public static let maxSites = 200

    public init?(_ message: [String: Any]) {
        let op = message["op"] as? String
        switch message["t"] as? String {
        case "lib":
            switch op {
            case "bookmarks": self = .bookmarks
            case "websites": self = .websites
            case "saved": self = .savedPages
            case "history":
                let query = message["q"] == nil ? "" : RemoteCommand.text(message["q"])
                let from = message["from"] == nil ? 0 : Self.integer(message["from"])
                let count = message["count"] == nil ? Self.historyPage : Self.integer(message["count"])
                guard let query, let from, (0...Self.maxOffset).contains(from), let count,
                    (1...Self.maxHistory).contains(count)
                else { return nil }
                self = .history(query: Self.oneLine(query), from: from, count: count)
            default: return nil
            }
        case "bm":
            switch op {
            case "add":
                guard let address = RemoteCommand.text(message["url"]), !address.isEmpty,
                    let title = Self.optionalTitle(message["title"])
                else { return nil }
                self = .addBookmark(address: Self.oneLine(address), title: title, favorite: Self.isTrue(message["fav"]))
            case "edit":
                guard let id = Self.uuid(message["id"]) else { return nil }
                // A field that is there must be well formed, and one must be there.
                var title: String?
                if message["title"] != nil {
                    guard let text = Self.optionalTitle(message["title"]) else { return nil }
                    title = text
                }
                var address: String?
                if let url = message["url"] {
                    guard let text = RemoteCommand.text(url), !text.isEmpty else { return nil }
                    address = Self.oneLine(text)
                }
                var opensAsApp: Bool?
                if let app = message["app"] {
                    guard let on = Self.bool(app) else { return nil }
                    opensAsApp = on
                }
                guard title != nil || address != nil || opensAsApp != nil else { return nil }
                self = .editBookmark(id, title: title, address: address, opensAsApp: opensAsApp)
            case "delete":
                guard let ids = Self.ids(message["ids"]) else { return nil }
                self = .deleteBookmarks(ids)
            case "favorite":
                guard let ids = Self.ids(message["ids"]), let on = Self.bool(message["on"]) else { return nil }
                self = .favorite(ids, on: on)
            case "sort": self = .sortFavorites
            case "deleteAll":
                switch message["scope"] as? String {
                case "favorites": self = .deleteAllBookmarks(favoritesOnly: true)
                case "all": self = .deleteAllBookmarks(favoritesOnly: false)
                default: return nil
                }
            default: return nil
            }
        case "saved":
            switch op {
            case "delete":
                guard let ids = Self.ids(message["ids"]) else { return nil }
                self = .deleteSaved(ids)
            case "read":
                guard let ids = Self.ids(message["ids"]), let on = Self.bool(message["on"]) else { return nil }
                self = .markSaved(ids, read: on)
            default: return nil
            }
        case "hist":
            switch op {
            case "delete":
                guard let ids = Self.ids(message["ids"]) else { return nil }
                self = .deleteHistory(ids)
            case "site":
                guard let id = Self.uuid(message["id"]) else { return nil }
                self = .deleteHistorySite(id)
            case "clear":
                guard let range = (message["range"] as? String).flatMap(HistoryRange.init(rawValue:)) else {
                    return nil
                }
                self = .clearHistory(range)
            default: return nil
            }
        case "web":
            guard op == "reset" else { return nil }
            if let sites = message["sites"] {
                guard message["site"] == nil, message["kind"] == nil, let list = sites as? [Any],
                    (1...Self.maxSites).contains(list.count)
                else { return nil }
                let names = list.compactMap(Self.site)
                guard names.count == list.count else { return nil }
                self = .resetSites(Self.unique(names))
            } else {
                guard let site = Self.site(message["site"]), let kind = message["kind"] as? String,
                    (1...32).contains(kind.count), kind.allSatisfy({ $0.isASCII && $0.isLetter })
                else { return nil }
                self = .resetSetting(site: site, kind: kind)
            }
        default:
            return nil
        }
    }

    // MARK: Reading the fields

    private static func uuid(_ value: Any?) -> UUID? { (value as? String).flatMap(UUID.init(uuidString:)) }

    /// 1 to `maxIDs` UUIDs; repeats count once. A list with anything else in it is refused whole.
    private static func ids(_ value: Any?) -> [UUID]? {
        guard let list = value as? [Any], (1...maxIDs).contains(list.count) else { return nil }
        let ids = list.compactMap(uuid)
        return ids.count == list.count ? unique(ids) : nil
    }

    private static func unique<Item: Hashable>(_ items: [Item]) -> [Item] {
        var seen = Set<Item>()
        return items.filter { seen.insert($0).inserted }
    }

    /// A host as the per-site lists keep it: lowercased, ASCII, no space, slash or control character.
    private static func site(_ value: Any?) -> String? {
        guard let text = value as? String, (1...maxSite).contains(text.count),
            text.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 32 && $0.value < 127 && $0 != "/" })
        else { return nil }
        return text.lowercased()
    }

    /// A title that may be left out or empty (the TV then uses the site's name); one line, at
    /// most `RemoteCommand.maxTitle` characters once white space is collapsed.
    private static func optionalTitle(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return "" }
        guard let text = value as? String else { return nil }
        if text.allSatisfy(\.isWhitespace) { return "" }
        return RemoteCommand.title(text)
    }

    private static func oneLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\t", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        guard double.isFinite, double == double.rounded(), abs(double) < 1e9 else { return nil }
        return Int(double)
    }

    /// A JSON boolean, not a number.
    private static func bool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    private static func isTrue(_ value: Any?) -> Bool { bool(value) == true }
}

/// When each of the Library's lists last changed on the TV, in the state (`library`): a page open
/// on the phone asks for its list again when its number changes, whoever changed it (the TV, this
/// phone or another). The numbers only change; they say nothing about what is in the lists.
public struct LibraryRevisions: Codable, Sendable, Equatable {
    public var bookmarks: Int
    public var history: Int
    public var websites: Int
    /// The add-ons and site rules (`AddOnCommand.list`).
    public var addOns: Int
    /// Save for Later.
    public var saved: Int

    public init(bookmarks: Int, history: Int, websites: Int, addOns: Int = 0, saved: Int = 0) {
        self.bookmarks = bookmarks
        self.history = history
        self.websites = websites
        self.addOns = addOns
        self.saved = saved
    }
}

/// The notices the Library's commands answer with (docs/remote.md); the done ones go with
/// `warn: false`. The panel has a sentence for each (`PanelStringsTests`).
public enum LibraryNotice {
    /// Done: a typed address is a bookmark now (a favourite answers `BookmarkNotice.added`).
    public static let bookmarkAdded = "bookmark-added"
    /// No bookmark has the id (any more): another phone or the TV changed the list first.
    public static let bookmarkGone = "bookmark-gone"
    /// Another bookmark has that address already.
    public static let bookmarkExists = "bookmark-exists"
    /// The typed text is not a web address the TV keeps.
    public static let bookmarkInvalid = "bookmark-invalid"
    /// None of the saved pages named is there any more.
    public static let savedGone = "saved-gone"
    /// None of the history entries named is there any more.
    public static let historyGone = "history-gone"
    /// Done: Clear took what it said.
    public static let historyCleared = "history-cleared"
    /// None of the sites named has a setting of its own any more.
    public static let siteGone = "site-gone"
    /// Done: the sites follow Settings again.
    public static let websitesReset = "websites-reset"
    /// Guest keeps no history and no website settings.
    public static let guest = "guest-library"

    public static let done: Set<String> = [bookmarkAdded, historyCleared, websitesReset, BookmarkNotice.added]
    public static let all = [
        bookmarkAdded, bookmarkGone, bookmarkExists, bookmarkInvalid, savedGone, historyGone, historyCleared,
        siteGone, websitesReset, guest,
    ]
}
