//
//  LibraryStore.swift
//  Browser
//
//  Bookmarks, favourites and history. Persisted as compact JSON in
//  UserDefaults (the persistent store available to tvOS apps).
//

import BrowserCore
import Foundation
import Observation

struct Bookmark: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var url: URL
    var isFavorite: Bool
    var dateAdded = Date()
}

struct HistoryEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var url: URL
    var lastVisited: Date
    var visitCount: Int
}

@Observable
final class LibraryStore {
    static let shared = LibraryStore()

    private(set) var bookmarks: [Bookmark] = []
    private(set) var history: [HistoryEntry] = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var saveWorkItem: DispatchWorkItem?

    private enum Keys {
        static let bookmarks = "library.bookmarks"
        static let history = "library.history"
        static let seeded = "library.seeded"
        /// Written by the iCloud bookmark sync, which is gone; deleted at launch.
        static let removedBookmarksModified = "library.bookmarksModified"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        bookmarks = Self.decode([Bookmark].self, from: defaults.data(forKey: Keys.bookmarks)) ?? []
        history = Self.decode([HistoryEntry].self, from: defaults.data(forKey: Keys.history)) ?? []
        defaults.removeObject(forKey: Keys.removedBookmarksModified)
        if !defaults.bool(forKey: Keys.seeded) {
            defaults.set(true, forKey: Keys.seeded)
            if bookmarks.isEmpty {
                bookmarks = Self.starterFavorites
                saveNow()
            }
        }
    }

    // MARK: Bookmarks

    var favorites: [Bookmark] { bookmarks.filter(\.isFavorite) }

    func isBookmarked(_ url: URL?) -> Bool {
        guard let url else { return false }
        return bookmarks.contains { $0.url.normalizedForComparison == url.normalizedForComparison }
    }

    enum BookmarkChange { case added, removed, full }

    /// Adds the page as a favourite, or removes it when it is one. A new bookmark is refused
    /// once the list has used its share of the defaults budget (`DefaultsBudget.bookmarks`).
    func toggleBookmark(title: String, url: URL) -> BookmarkChange {
        if let index = bookmarks.firstIndex(where: { $0.url.normalizedForComparison == url.normalizedForComparison }) {
            bookmarks.remove(at: index)
            scheduleSave()
            return .removed
        }
        let bookmark = Bookmark(title: title.isEmpty ? URLResolver.displayHost(url) : title, url: url, isFavorite: true)
        guard DefaultsBudget.canAdd(bookmark, to: bookmarks, in: DefaultsBudget.bookmarks) else { return .full }
        bookmarks.insert(bookmark, at: 0)
        scheduleSave()
        return .added
    }

    func toggleFavorite(_ bookmark: Bookmark) {
        guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        bookmarks[index].isFavorite.toggle()
        scheduleSave()
    }

    func remove(_ bookmark: Bookmark) {
        bookmarks.removeAll { $0.id == bookmark.id }
        scheduleSave()
    }

    func moveToFront(_ bookmark: Bookmark) {
        guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        let item = bookmarks.remove(at: index)
        bookmarks.insert(item, at: 0)
        scheduleSave()
    }

    // MARK: History

    func recordVisit(title: String, url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        let key = url.normalizedForComparison
        if let index = history.firstIndex(where: { $0.url.normalizedForComparison == key }) {
            var entry = history.remove(at: index)
            entry.lastVisited = Date()
            entry.visitCount += 1
            if !title.isEmpty { entry.title = title }
            entry.url = url
            history.insert(entry, at: 0)
        } else {
            history.insert(HistoryEntry(title: title, url: url, lastVisited: Date(), visitCount: 1), at: 0)
        }
        scheduleSave()
    }

    func updateTitle(_ title: String, for url: URL) {
        guard !title.isEmpty,
            let index = history.firstIndex(where: { $0.url.normalizedForComparison == url.normalizedForComparison }),
            history[index].title != title
        else { return }
        history[index].title = title
        scheduleSave()
    }

    func remove(_ entry: HistoryEntry) {
        history.removeAll { $0.id == entry.id }
        scheduleSave()
    }

    func clearHistory() {
        history.removeAll()
        saveNow()
    }

    /// Most-visited sites, used for the start page's "Frequently Visited" row.
    var topSites: [HistoryEntry] {
        var seenHosts = Set<String>()
        return
            history
            .sorted { $0.visitCount == $1.visitCount ? $0.lastVisited > $1.lastVisited : $0.visitCount > $1.visitCount }
            .filter { seenHosts.insert($0.url.host ?? $0.url.absoluteString).inserted }
            .prefix(12)
            .map { $0 }
    }

    /// Local matches used by the address bar.
    func matches(for query: String, limit: Int = 8) -> [HistoryEntry] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return Array(history.prefix(limit)) }
        let bookmarkHits =
            bookmarks
            .filter { $0.title.lowercased().contains(q) || $0.url.absoluteString.lowercased().contains(q) }
            .map { HistoryEntry(id: $0.id, title: $0.title, url: $0.url, lastVisited: $0.dateAdded, visitCount: 1_000) }
        let historyHits = history.filter {
            $0.title.lowercased().contains(q) || $0.url.absoluteString.lowercased().contains(q)
        }
        var seen = Set<String>()
        return (bookmarkHits + historyHits)
            .filter { seen.insert($0.url.normalizedForComparison).inserted }
            .prefix(limit)
            .map { $0 }
    }

    // MARK: Persistence

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    func saveNow() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        let encoder = JSONEncoder()
        // New bookmarks stop at their share; this only trims a list an older build let grow.
        let keptBookmarks = DefaultsBudget.trimmed(bookmarks, to: DefaultsBudget.bookmarks)
        if keptBookmarks.count != bookmarks.count { bookmarks = keptBookmarks }
        if let data = try? encoder.encode(bookmarks) { defaults.set(data, forKey: Keys.bookmarks) }
        // History keeps to its share of the defaults budget: the oldest visits go first.
        let trimmed = DefaultsBudget.trimmed(history, to: DefaultsBudget.history)
        if trimmed.count != history.count { history = trimmed }
        if let data = try? encoder.encode(history) { defaults.set(data, forKey: Keys.history) }
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static let starterFavorites: [Bookmark] = [
        ("Google", "https://www.google.com"),
        ("YouTube", "https://www.youtube.com"),
        ("Wikipedia", "https://en.wikipedia.org"),
        ("Reddit", "https://www.reddit.com"),
        ("Hacker News", "https://news.ycombinator.com"),
        ("GitHub", "https://github.com"),
        ("BBC News", "https://www.bbc.com/news"),
        ("The Verge", "https://www.theverge.com"),
        ("Apple", "https://www.apple.com"),
        ("Weather", "https://weather.com"),
    ].compactMap { title, string in
        URL(string: string).map { Bookmark(title: title, url: $0, isFavorite: true) }
    }
}
