//
//  LibraryEdits.swift
//  BrowserCore
//
//  The rules behind the phone's Library (docs/remote.md, The Library on the phone): many-item
//  edits of the bookmarks applied together, the ranges Clear History takes, which history entries
//  belong to a site, and Website Settings' values and single-setting resets. The app applies them
//  to its stores; everything that decides what changes is here, so it is tested without the app.
//

import Foundation

/// A bookmark as the edits below see it. The app's `Bookmark` is one; favourites are the
/// bookmarks marked so, in the bookmarks' own order (`FavoriteOrder`).
public protocol LibraryBookmark: Identifiable, Encodable where ID == UUID {
    var title: String { get set }
    var url: URL { get set }
    var isFavorite: Bool { get set }
    /// Open as App (C32): true or nil (`BackupBookmark.opensAsApp`).
    var opensAsApp: Bool? { get set }
}

public enum BookmarkBatch {
    public enum Change<Record>: Equatable where Record: Equatable {
        case done([Record])
        /// No bookmark has that id (any more).
        case gone
        /// Another bookmark has that address already.
        case exists
        /// The change would leave the bookmarks' share of the defaults budget.
        case full
    }

    /// The bookmark to add for a typed address: a full `http` or `https` address, or a host typed
    /// without a scheme ("example.com/news", https first as the address bar does). Nil for
    /// anything the address bar would search for, and for any other scheme.
    public static func address(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = BookmarkFile.webURL(trimmed) { return url }
        let engine = SearchEngine.default
        let resolved = URLResolver.resolve(trimmed, engine: engine).url
        guard resolved != engine.searchURL(for: trimmed) else { return nil }
        return BookmarkFile.webURL(resolved.absoluteString)
    }

    /// `records` with every one whose id is in `ids` removed; `.gone` when none of them is there,
    /// so a list the phone had not refreshed changes nothing it did not mean.
    public static func deleting<Record: LibraryBookmark & Equatable>(_ records: [Record], ids: Set<UUID>)
        -> Change<Record>
    {
        let kept = records.filter { !ids.contains($0.id) }
        return kept.count == records.count ? .gone : .done(kept)
    }

    /// Make Favorite (`on`) or Remove from Favorites for every bookmark in `ids`. Each keeps its
    /// place among the bookmarks, so a new favourite takes the place among the favourites that its
    /// bookmark has. `.gone` when none of them is there.
    public static func favoriting<Record: LibraryBookmark & Equatable>(
        _ records: [Record], ids: Set<UUID>, on: Bool
    ) -> Change<Record> {
        var changed = records
        var found = false
        for index in changed.indices where ids.contains(changed[index].id) {
            found = true
            changed[index].isFavorite = on
        }
        return found ? .done(changed) : .gone
    }

    /// Delete All: every bookmark, or only the favourites (whose bookmarks go, as Delete does).
    public static func deletingAll<Record: LibraryBookmark>(_ records: [Record], favoritesOnly: Bool) -> [Record] {
        favoritesOnly ? records.filter { !$0.isFavorite } : []
    }

    /// Sort A–Z: the favourites in their titles' order within their own places, so every other
    /// bookmark keeps its place. Titles compare as Finder does (case, accents and numbers as a
    /// person reads them); equal titles keep their order.
    public static func sortingFavorites<Record: LibraryBookmark>(_ records: [Record], locale: Locale = .current)
        -> [Record]
    {
        let slots = records.indices.filter { records[$0].isFavorite }
        let sorted = slots.map { records[$0] }.enumerated().sorted { a, b in
            let order = a.element.title.compare(
                b.element.title, options: [.caseInsensitive, .diacriticInsensitive, .numeric], locale: locale)
            return order == .orderedSame ? a.offset < b.offset : order == .orderedAscending
        }
        var result = records
        for (slot, entry) in zip(slots, sorted) { result[slot] = entry.element }
        return result
    }

    /// What an edit changes of a bookmark: its title, its address, Open as App's new state; nil
    /// leaves that field as the bookmark has it, so an edit made from an older copy of the list
    /// writes back only what it changed. The address must stay unique among the bookmarks (by
    /// `URL.normalizedForComparison`, as the TV's Favorite compares); a change that makes the
    /// bookmarks larger must still fit `share`. Only a favourite takes `opensAsApp`, as only a
    /// favourite opens as an app. An empty title becomes the site's name.
    public static func editing<Record: LibraryBookmark & Equatable>(
        _ records: [Record], id: UUID, title: String? = nil, url: URL? = nil, opensAsApp: Bool? = nil,
        share: DefaultsBudget.Share = DefaultsBudget.bookmarks
    ) -> Change<Record> {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return .gone }
        var changed = records
        if let url {
            let key = url.normalizedForComparison
            if records.contains(where: { $0.id != id && $0.url.normalizedForComparison == key }) { return .exists }
            changed[index].url = url
        }
        if let title { changed[index].title = BookmarkFile.cleanTitle(title, url: changed[index].url) }
        if let opensAsApp, changed[index].isFavorite { changed[index].opensAsApp = opensAsApp ? true : nil }
        let grew = sizeOf(changed[index]) > sizeOf(records[index])
        if grew, !DefaultsBudget.fits(changed, in: share) { return .full }
        return .done(changed)
    }

    /// A typed address as a bookmark, first, as the TV's own Favorite puts a new one. An address
    /// the profile has already: `.exists`, unless `favorite` asks for a favourite and it is not
    /// one yet, which it then becomes in its place.
    public static func adding<Record: LibraryBookmark & Equatable>(
        _ new: Record, to records: [Record], share: DefaultsBudget.Share = DefaultsBudget.bookmarks
    ) -> Change<Record> {
        let key = new.url.normalizedForComparison
        if let index = records.firstIndex(where: { $0.url.normalizedForComparison == key }) {
            guard new.isFavorite, !records[index].isFavorite else { return .exists }
            var changed = records
            changed[index].isFavorite = true
            return .done(changed)
        }
        guard DefaultsBudget.canAdd(new, to: records, in: share) else { return .full }
        return .done([new] + records)
    }

    private static func sizeOf<Record: Encodable>(_ record: Record) -> Int {
        (try? JSONEncoder().encode(record).count) ?? Int.max
    }
}

/// Clear History's ranges on the phone: the last hour, today, today and yesterday, or everything.
/// History keeps one record per page with its latest visit, so a range takes the pages last
/// visited in it, as a whole.
public enum HistoryClearRange: String, CaseIterable, Sendable {
    case hour, today, yesterday, all

    /// The earliest visit the range takes, on `calendar`'s days; nil for everything.
    public func start(now: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .hour: return now.addingTimeInterval(-3_600)
        case .today: return calendar.startOfDay(for: now)
        case .yesterday:
            let today = calendar.startOfDay(for: now)
            return calendar.date(byAdding: .day, value: -1, to: today) ?? today.addingTimeInterval(-86_400)
        case .all: return nil
        }
    }
}

/// Delete All from This Site: a site is a host without "www." and covers its subdomains, as the
/// per-site lists count it (`SiteList.site(of:)`).
public enum HistorySite {
    public static func site(of url: URL?) -> String? { BlockingOffSites.site(of: url) }

    /// Whether the page at `url` is on `site` or one of its subdomains.
    public static func contains(_ url: URL, site: String) -> Bool {
        guard let own = Self.site(of: url) else { return false }
        let site = site.lowercased()
        return own == site || own.hasSuffix("." + site)
    }
}

// MARK: Website Settings on the phone

extension WebsiteSettingsIndex.Kind {
    /// A field of the site's own record (`SitePreferences`), rather than a list of its own.
    public var isRecordField: Bool { Self.recordFields.contains(self) }

    private static let recordFields: Set<Self> = [
        .requestAs, .dark, .minimumFontSize, .textSize, .boldText, .hideStickyBars, .pointer, .autoplay, .popups,
        .javaScript, .strict, .referrer, .tabSwitch, .fullScreen, .videoStart, .likeIPhone, .clickThrough, .redirects,
        .reader, .thirdParty,
    ]

    /// What the site's own record holds for this kind, as the protocol names it: `on` and `off`
    /// for a switch, a choice's name (`desktop`, `block`, `keepPlaying`…), a number as digits.
    /// Nil for a kind the record does not hold, or holds nothing for.
    public func value(in record: SitePreferences) -> String? {
        func word(_ on: Bool?) -> String? { on.map { $0 ? "on" : "off" } }
        switch self {
        case .requestAs: return record.requestAs?.rawValue
        case .dark: return record.dark?.rawValue
        case .pointer: return record.pointer?.rawValue
        case .autoplay: return record.autoplay.map { $0 ? "allow" : "block" }
        case .popups: return record.popups?.rawValue
        case .javaScript: return word(record.javaScript)
        case .minimumFontSize: return record.minimumFontSize.map(String.init)
        case .textSize: return record.textSize.map(String.init)
        case .boldText: return word(record.boldText)
        case .hideStickyBars: return word(record.hideStickyBars)
        case .strict: return word(record.strict)
        case .referrer: return record.referrer?.rawValue
        case .tabSwitch: return record.tabSwitch?.rawValue
        case .fullScreen: return record.fullScreen?.rawValue
        case .videoStart: return record.videoStart?.rawValue
        case .likeIPhone: return word(record.likeIPhone)
        case .clickThrough: return word(record.clickThrough)
        case .redirects: return record.redirects?.rawValue
        case .reader: return word(record.reader)
        case .thirdParty: return record.thirdParty?.rawValue
        case .zoom, .blockingOff, .bannersOff, .parametersKept, .siteRules: return nil
        }
    }

    /// The record with this kind back at Default; nil for a kind that is not a field of it.
    public func cleared(in record: SitePreferences) -> SitePreferences? {
        var copy = record
        switch self {
        case .requestAs: copy.requestAs = nil
        case .dark: copy.dark = nil
        case .pointer: copy.pointer = nil
        case .autoplay: copy.autoplay = nil
        case .popups: copy.popups = nil
        case .javaScript: copy.javaScript = nil
        case .minimumFontSize: copy.minimumFontSize = nil
        case .textSize: copy.textSize = nil
        case .boldText: copy.boldText = nil
        case .hideStickyBars: copy.hideStickyBars = nil
        case .strict: copy.strict = nil
        case .referrer: copy.referrer = nil
        case .tabSwitch: copy.tabSwitch = nil
        case .fullScreen: copy.fullScreen = nil
        case .videoStart: copy.videoStart = nil
        case .likeIPhone: copy.likeIPhone = nil
        case .clickThrough: copy.clickThrough = nil
        case .redirects: copy.redirects = nil
        case .reader: copy.reader = nil
        case .thirdParty:
            copy.thirdParty = nil
            copy.allowedHosts = nil
        case .zoom, .blockingOff, .bannersOff, .parametersKept, .siteRules: return nil
        }
        return copy
    }
}
