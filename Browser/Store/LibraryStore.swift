//
//  LibraryStore.swift
//  Browser
//
//  Bookmarks, favourites and history. Bookmarks must survive, so they stay in UserDefaults as
//  compact JSON, inside their share of the defaults budget. History may be lost, has no count
//  limit, and lives in the store in Caches (BrowserStore); nothing here holds all of it.
//

import BrowserCore
import BrowserStore
import Foundation
import Observation

struct Bookmark: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var url: URL
    var isFavorite: Bool
    var dateAdded = Date()
    /// The site's large icon, colour and short name from its manifest (`FavoriteIconStore`);
    /// nil until the site is visited in a normal tab, and not written while nil.
    var icon: FavoriteIcon?

    /// What the tile shows: the site's short name when its manifest gives one, else the title.
    var tileTitle: String { icon?.name ?? title }
}

@Observable
final class LibraryStore {
    /// The active profile's (`ProfileContext`).
    static var shared: LibraryStore { ProfileContext.current.library }

    private(set) var bookmarks: [Bookmark] = []
    /// Bumped whenever history changes, so a view showing part of it fetches again.
    private(set) var historyRevision = 0
    /// The start page's "Frequently Visited", fetched again when history changes.
    private(set) var topSites: [HistoryEntry] = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let store: BrowserStore
    @ObservationIgnored private var saveWorkItem: DispatchWorkItem?

    private enum Keys {
        static let bookmarks = "library.bookmarks"
        static let seeded = "library.seeded"
        /// Written by the iCloud bookmark sync, which is gone; deleted at launch.
        static let removedBookmarksModified = "library.bookmarksModified"
        /// History before it moved to the store; deleted at launch, not moved (owner, 2026-11-07).
        static let removedHistory = "library.history"
    }

    init(defaults: UserDefaults, store: BrowserStore) {
        self.defaults = defaults
        self.store = store
        bookmarks = Self.decode([Bookmark].self, from: defaults.data(forKey: Keys.bookmarks)) ?? []
        topSites = store.topSites(limit: Self.topSiteCount)
        defaults.removeObject(forKey: Keys.removedBookmarksModified)
        defaults.removeObject(forKey: Keys.removedHistory)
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

    /// Gives `icon` to every bookmark on `page`'s origin (`FavoriteIcon.applies`). Returns false
    /// when none changed for lack of room: the bookmarks would leave their share of the defaults
    /// budget, and an icon never pushes out a bookmark.
    @discardableResult
    func setIcon(_ icon: FavoriteIcon, forPage page: URL) -> Bool {
        var changed = bookmarks
        for index in changed.indices where FavoriteIcon.applies(to: changed[index].url, page: page) {
            changed[index].icon = icon
        }
        guard changed != bookmarks else { return true }
        guard DefaultsBudget.fits(changed, in: DefaultsBudget.bookmarks) else { return false }
        bookmarks = changed
        scheduleSave()
        return true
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
        store.recordVisit(title: title, url: url)
        historyChanged()
    }

    func updateTitle(_ title: String, for url: URL) {
        if store.updateTitle(title, for: url) { historyChanged() }
    }

    func remove(_ entry: HistoryEntry) {
        store.removeVisit(id: entry.id)
        historyChanged()
    }

    func clearHistory() {
        store.clearHistory()
        historyChanged()
    }

    /// The newest `limit` visits, for the History panel.
    func history(limit: Int) -> [HistoryEntry] {
        store.recentHistory(limit: limit)
    }

    private static let topSiteCount = 12

    private func historyChanged() {
        historyRevision += 1
        let sites = store.topSites(limit: Self.topSiteCount)
        if sites != topSites { topSites = sites }
    }

    /// Local matches used by the address bar: bookmarks first, then the newest visits. The store
    /// filters history itself, so this stays quick however long history gets.
    func matches(for query: String, limit: Int = 8) -> [HistoryEntry] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.recentHistory(limit: limit) }
        let bookmarkHits =
            bookmarks
            .filter { $0.title.lowercased().contains(q) || $0.url.absoluteString.lowercased().contains(q) }
            .prefix(limit)
            .map { HistoryEntry(id: $0.id, title: $0.title, url: $0.url, lastVisited: $0.dateAdded, visitCount: 1_000) }
        let historyHits = store.historyMatches(q, limit: limit + bookmarkHits.count)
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
        // Bookmarks are written whole: a new one is refused at the budget (`toggleBookmark`),
        // and none the user saved is ever dropped, even from a list an older build let grow.
        // History is saved by the store as it changes.
        if let data = try? JSONEncoder().encode(bookmarks) { defaults.set(data, forKey: Keys.bookmarks) }
        // Icon files of removed favourites, or replaced icons, go with them.
        FavoriteIconStore.shared.prune(keeping: Set(bookmarks.compactMap(\.icon?.file)))
        // Siri listens for favourites' names (`FavoriteEntity`) and must learn changed ones.
        BrowserShortcuts.updateAppShortcutParameters()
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
