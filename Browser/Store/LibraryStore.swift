//
//  LibraryStore.swift
//  Browser
//
//  Bookmarks, favourites, Save for Later and history. Bookmarks and the saved pages live in the profile's keep suite as rows
//  (`BookmarkRows`), inside their share of it (docs/storage.md, The keep suite's shares); a write
//  the suite refuses puts the list back to what is stored. The saved pages are `SavedPages` in
//  BrowserCore, in their own share beside the bookmarks (docs/storage.md, What lives where). History lives in the store's churn
//  and hot suites (BrowserStore), at most 5,000 pages; until something needs more, only hot's
//  newest pages are in memory (docs/storage.md, History: hot and cold).
//

import BrowserCore
import BrowserStore
import Foundation
import Observation

struct Bookmark: Codable, Identifiable, Hashable, LibraryBookmark {
    var id = UUID()
    var title: String
    var url: URL
    var isFavorite: Bool
    var dateAdded = Date()
    /// The site's large icon, colour and short name from its manifest (`FavoriteIconStore`);
    /// nil until the site is visited in a normal tab, and not written while nil.
    var icon: FavoriteIcon?
    /// Open as App (C32): true or nil, as `BackupBookmark` keeps it. Only a favourite opens as an
    /// app (`isWebApp`).
    var opensAsApp: Bool?

    /// What the tile shows: the site's short name when its manifest gives one, else the title.
    var tileTitle: String { icon?.name ?? title }

    /// A favourite that opens full screen in a tab of its own (`WebApp`).
    var isWebApp: Bool { isFavorite && opensAsApp == true }

    /// As the keep suite keeps it (`BookmarkRows`).
    var stored: BackupBookmark {
        BackupBookmark(
            id: id, title: title, url: url, isFavorite: isFavorite, dateAdded: dateAdded, icon: icon,
            opensAsApp: opensAsApp == true)
    }
}

extension Bookmark {
    init(_ stored: BackupBookmark) {
        self.init(
            id: stored.id, title: stored.title, url: stored.url, isFavorite: stored.isFavorite,
            dateAdded: stored.dateAdded, icon: stored.icon, opensAsApp: stored.opensAsApp)
    }
}

@Observable
final class LibraryStore {
    /// The active profile's (`ProfileContext`).
    static var shared: LibraryStore { ProfileContext.current.library }

    private(set) var bookmarks: [Bookmark] = [] {
        didSet { bookmarksRevision &+= 1 }
    }
    /// Bumped whenever the bookmarks change, so the phone's Library asks for them again.
    @ObservationIgnored private(set) var bookmarksRevision = 0
    /// Save for Later, newest saved first.
    private(set) var savedPages = SavedPages() {
        didSet { savedPagesRevision &+= 1 }
    }
    /// Bumped whenever the saved pages change, so the phone's Library asks for them again.
    @ObservationIgnored private(set) var savedPagesRevision = 0
    /// The saved pages as last written: what a refused write goes back to.
    @ObservationIgnored private var storedSaved = SavedPages()
    /// Bumped whenever history changes, so a view showing part of it fetches again.
    private(set) var historyRevision = 0
    /// The start page's "Frequently Visited", fetched again when history changes.
    private(set) var topSites: [HistoryEntry] = []
    /// Recent Searches, newest first: the search screen's list before anything is typed.
    private(set) var recentSearches: [RecentSearch] = []
    /// The pages a phone sent, newest first: the start page's From Your Phone.
    private(set) var sentPages: [SentPage] = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let store: BrowserStore
    /// What follows a write a quiet second later (`followUp`).
    @ObservationIgnored private var followUpItem: DispatchWorkItem?
    /// The write of Move's steps not yet dropped (`writeMove`).
    @ObservationIgnored private var carriedWrite: DispatchWorkItem?
    /// The bookmarks as last written: what a refused write goes back to.
    @ObservationIgnored private var stored: [Bookmark] = []

    private enum Keys {
        static let bookmarks = "library.bookmarks"
        static let seeded = "library.seeded"
        /// Written by the iCloud bookmark sync, which is gone; deleted at launch.
        static let removedBookmarksModified = "library.bookmarksModified"
        /// History before it moved to the store; deleted at launch, not moved (owner, 2026-11-07).
        static let removedHistory = "library.history"
    }

    /// `isGuest`: Guest keeps no favourites, so it gets no starters; its start page shows them all
    /// as Suggested Sites instead.
    init(defaults: UserDefaults, store: BrowserStore, isGuest: Bool = false) {
        self.defaults = defaults
        self.store = store
        // A list this build cannot read stays as it is, read-only for the run (`storedList`).
        bookmarks = (defaults.storedList(forKey: Keys.bookmarks, decode: BookmarkRows.decode) ?? []).map(Bookmark.init)
        stored = bookmarks
        savedPages = defaults.storedSavedPages() ?? SavedPages()
        storedSaved = savedPages
        recentSearches = store.recentSearches()
        sentPages = store.sentPages()
        // History loads in the background; the start page shows Frequently Visited once it has.
        if store.isHistoryLoaded { topSites = store.topSites(limit: Self.topSiteCount) }
        store.whenHistoryLoaded { [weak self] in self?.historyChanged() }
        // The rest of history arrives when something reads it: the views showing part of it fetch
        // again, and Frequently Visited is counted from every page.
        store.whenAllHistoryLoaded { [weak self] in self?.historyChanged() }
        defaults.removeObject(forKey: Keys.removedBookmarksModified)
        defaults.removeObject(forKey: Keys.removedHistory)
        // A new profile's favourites, once (`SuggestedSites.seedsStarters`). A library that already
        // holds bookmarks (a restored backup, an iCloud copy) keeps them as they are; one seeded here
        // and then merged with an iCloud copy of the same starters keeps one of each, since a
        // restore's Merge skips an address the profile has (`BackupRestore.planBookmarks`).
        let seeded = defaults.bool(forKey: Keys.seeded)
        if SuggestedSites.seedsStarters(alreadySeeded: seeded, hasBookmarks: !bookmarks.isEmpty, isGuest: isGuest) {
            bookmarks = Self.starterFavorites
            saveNow()
        }
        if !seeded, !isGuest { defaults.set(true, forKey: Keys.seeded) }
    }

    // MARK: Bookmarks

    var favorites: [Bookmark] { bookmarks.filter(\.isFavorite) }

    /// The favourites that open as apps, in the favourites' order: On Launch's choices.
    var apps: [Bookmark] { bookmarks.filter(\.isWebApp) }

    /// The app favourite `id`, while it is one.
    func app(_ id: UUID) -> Bookmark? { bookmarks.first { $0.id == id && $0.isWebApp } }

    /// The app favourite whose address is `url`: what a Top Shelf tile made for an app opens.
    func app(at url: URL) -> Bookmark? {
        bookmarks.first { $0.isWebApp && $0.url.normalizedForComparison == url.normalizedForComparison }
    }

    /// Open as App on the start page's tile (C32). Nothing for a bookmark that is gone or no
    /// favourite: only a favourite opens as an app.
    func setOpensAsApp(_ on: Bool, for id: UUID) {
        guard let index = bookmarks.firstIndex(where: { $0.id == id && $0.isFavorite }),
            bookmarks[index].isWebApp != on
        else { return }
        bookmarks[index].opensAsApp = on ? true : nil
        commit()
    }

    func isBookmarked(_ url: URL?) -> Bool {
        guard let url else { return false }
        return bookmarks.contains { $0.url.normalizedForComparison == url.normalizedForComparison }
    }

    /// `notSaved`: the keep suite refused the write, the list is as stored, and its `writeRefused`
    /// made the TV say it could not save, so the caller says nothing more.
    enum BookmarkChange { case added, removed, full, notSaved }

    /// Adds the page as a favourite, or removes it when it is one. A new bookmark is refused
    /// once the list has used its share of the defaults budget (`DefaultsBudget.bookmarks`).
    func toggleBookmark(title: String, url: URL) -> BookmarkChange {
        if let index = bookmarks.firstIndex(where: { $0.url.normalizedForComparison == url.normalizedForComparison }) {
            bookmarks.remove(at: index)
            return commit() ? .removed : .notSaved
        }
        let bookmark = Bookmark(title: title.isEmpty ? URLResolver.displayHost(url) : title, url: url, isFavorite: true)
        guard DefaultsBudget.canAdd(bookmark, to: bookmarks, in: DefaultsBudget.bookmarks) else { return .full }
        bookmarks.insert(bookmark, at: 0)
        return commit() ? .added : .notSaved
    }

    /// Adds the page as a bookmark that is not a favourite (Share's Add Bookmark); nothing when it is
    /// one already (nil). Refused past the bookmarks' share of the defaults budget.
    func addBookmark(title: String, url: URL) -> BookmarkChange? {
        guard !isBookmarked(url) else { return nil }
        let bookmark = Bookmark(
            title: title.isEmpty ? URLResolver.displayHost(url) : title, url: url, isFavorite: false)
        guard DefaultsBudget.canAdd(bookmark, to: bookmarks, in: DefaultsBudget.bookmarks) else { return .full }
        bookmarks.insert(bookmark, at: 0)
        return commit() ? .added : .notSaved
    }

    func toggleFavorite(_ bookmark: Bookmark) {
        guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        bookmarks[index].isFavorite.toggle()
        commit()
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
        return commit()
    }

    func remove(_ bookmark: Bookmark) {
        bookmarks.removeAll { $0.id == bookmark.id }
        commit()
    }

    /// Moves a bookmark that is not a favourite to place `to` among those (Bookmarks' own section);
    /// the favourites keep their places (`FavoriteOrder`). False when it is gone or a favourite.
    /// `carrying`: a step of the TV's Move, written when the tile is dropped (`dropped`).
    func moveBookmark(_ id: UUID, to place: Int, carrying: Bool = false) -> Bool {
        guard let moved = FavoriteOrder.moved(bookmarks, isFavorite: { !$0.isFavorite }, id: id, to: place) else {
            return false
        }
        bookmarks = moved
        writeMove(carrying: carrying)
        return true
    }

    /// A move is written at once, as every change is, except a step of the TV's Move: each step
    /// would compress the whole list again (50 ms for 1,500 bookmarks, 480 ms for 10,000 on a Mac,
    /// 2026-11-16), and the move is done only when the tile is dropped. The steps are then written
    /// by `dropped`, or a quiet second after the last one if no drop comes, and when the app
    /// leaves the front (`saveNow`).
    private func writeMove(carrying: Bool) {
        guard carrying else {
            commit()
            return
        }
        carriedWrite?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.dropped() }
        carriedWrite = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    /// Move dropped its tile (`TileCarry`): the steps it carried are written now.
    func dropped() {
        guard carriedWrite != nil else { return }
        commit()
    }

    // MARK: From the phone (PhoneBookmarks)

    enum FavoriteAdd { case added, madeFavorite, exists, full, notSaved }
    enum FavoriteChange { case done, gone, full, notSaved }

    /// The page as a favourite, put first as the TV's own Favorite does: a new bookmark, or the
    /// page's bookmark marked as a favourite. Refused past the bookmarks' share.
    func addFavorite(title: String, url: URL) -> FavoriteAdd {
        if let index = bookmarks.firstIndex(where: { $0.url.normalizedForComparison == url.normalizedForComparison }) {
            guard !bookmarks[index].isFavorite else { return .exists }
            bookmarks[index].isFavorite = true
            return commit() ? .madeFavorite : .notSaved
        }
        let bookmark = Bookmark(title: BookmarkFile.cleanTitle(title, url: url), url: url, isFavorite: true)
        guard DefaultsBudget.canAdd(bookmark, to: bookmarks, in: DefaultsBudget.bookmarks) else { return .full }
        bookmarks.insert(bookmark, at: 0)
        return commit() ? .added : .notSaved
    }

    /// A favourite's new title. The tile showed the site's short name over the title; it shows
    /// the new title from now on. A longer title is refused when it would leave the share.
    func renameFavorite(_ id: UUID, to title: String) -> FavoriteChange {
        guard let index = bookmarks.firstIndex(where: { $0.id == id && $0.isFavorite }) else { return .gone }
        var changed = bookmarks
        changed[index].title = title
        changed[index].icon?.name = nil
        if title.utf8.count > bookmarks[index].title.utf8.count,
            !DefaultsBudget.fits(changed, in: DefaultsBudget.bookmarks)
        {
            return .full
        }
        bookmarks = changed
        return commit() ? .done : .notSaved
    }

    /// Moves a favourite to place `to` among the favourites (`FavoriteOrder`); false when it is gone.
    /// `carrying`: a step of the TV's Move, written when the tile is dropped (`dropped`).
    func moveFavorite(_ id: UUID, to place: Int, carrying: Bool = false) -> Bool {
        guard let moved = FavoriteOrder.moved(bookmarks, isFavorite: \.isFavorite, id: id, to: place) else {
            return false
        }
        bookmarks = moved
        writeMove(carrying: carrying)
        return true
    }

    /// Deletes a favourite's bookmark, as Delete in Bookmarks does; false when it is gone.
    func deleteFavorite(_ id: UUID) -> Bool {
        guard bookmarks.contains(where: { $0.id == id && $0.isFavorite }) else { return false }
        bookmarks.removeAll { $0.id == id }
        commit()
        return true
    }

    /// What importing `parsed` would add now (`BookmarkImport`), changing nothing.
    func importPreview(_ parsed: BookmarkFile.Parsed) -> BookmarkImport.Report {
        BookmarkImport.merge(parsed, into: bookmarks, url: \.url, make: Self.bookmark).report
    }

    /// Adds `parsed` after the bookmarks there are, and saves at once.
    func importBookmarks(_ parsed: BookmarkFile.Parsed) -> BookmarkImport.Report {
        let (merged, report) = BookmarkImport.merge(parsed, into: bookmarks, url: \.url, make: Self.bookmark)
        if report.added > 0 {
            bookmarks = merged
            saveNow()
        }
        return report
    }

    /// Every bookmark as a Netscape bookmark file, the favourites in the bar's folder.
    func exportFile() -> String {
        BookmarkFile.html(
            bookmarks.map {
                BookmarkEntry(title: $0.title, url: $0.url, isFavorite: $0.isFavorite, added: $0.dateAdded)
            },
            favoritesFolder: String(localized: "Favorites"))
    }

    /// An edit from the phone's Library (`BookmarkBatch`), made against `bookmarks` as they are
    /// now: applied as one change, so the start page shows it at once, and saved at once.
    func apply(_ change: BookmarkBatch.Change<Bookmark>) -> BookmarkBatch.Change<Bookmark> {
        guard case .done(let records) = change else { return change }
        if records != bookmarks {
            bookmarks = records
            saveNow()
        }
        return change
    }

    private static func bookmark(_ entry: BookmarkEntry) -> Bookmark {
        Bookmark(title: entry.title, url: entry.url, isFavorite: entry.isFavorite, dateAdded: entry.added ?? Date())
    }

    // MARK: Save for Later

    func isSaved(_ url: URL?) -> Bool { savedPages.contains(url) }

    /// Saves the page first in Save for Later (Share's row, a held menu's), and writes at once: a
    /// refusal must reach the toast, and the list is small. Nil when the keep suite refused the
    /// write (`writeRefused` then says so).
    func saveForLater(title: String, url: URL) -> SavedPages.Saved? {
        var list = savedPages
        let result = list.save(title: title, url: url)
        guard result == .added || result == .again else { return result }
        return setSaved(list) ? result : nil
    }

    /// Removes the page from Save for Later (Share's Remove from Save for Later).
    func removeFromSaved(_ url: URL) {
        var list = savedPages
        guard list.remove(url: url) else { return }
        setSaved(list)
    }

    @discardableResult
    func removeSaved(ids: Set<UUID>) -> Int {
        var list = savedPages
        let count = list.remove(ids: ids)
        if count > 0 { setSaved(list) }
        return count
    }

    @discardableResult
    func setSavedRead(_ read: Bool, id: UUID) -> Bool {
        var list = savedPages
        guard list.setRead(read, id: id) else { return false }
        return setSaved(list)
    }

    /// Mark as Read or Unread for many pages at once (the phone's Select), written once; how many
    /// changed.
    @discardableResult
    func setSavedRead(_ read: Bool, ids: Set<UUID>) -> Int {
        var list = savedPages
        let count = ids.filter { list.setRead(read, id: $0) }.count
        if count > 0 { setSaved(list) }
        return count
    }

    /// A saved page was opened from the list or the shelf: it is read now, as in Safari.
    func openedSaved(_ url: URL) {
        var list = savedPages
        if list.opened(url) { setSaved(list) }
    }

    /// Writes `list`; a refusal puts the stored list back and the suite's `writeRefused` makes the
    /// TV say it could not save.
    @discardableResult
    private func setSaved(_ list: SavedPages) -> Bool {
        guard defaults.storeSavedPages(list) else {
            savedPages = storedSaved
            return false
        }
        savedPages = list
        storedSaved = list
        return true
    }

    // MARK: History

    func recordVisit(title: String, url: URL, at date: Date = Date()) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        store.recordVisit(title: title, url: url, at: date)
        historyChanged()
    }

    func updateTitle(_ title: String, for url: URL) {
        if store.updateTitle(title, for: url) { historyChanged() }
        let sent = store.sentPages()
        if sent != sentPages { sentPages = sent }
    }

    func remove(_ entry: HistoryEntry) {
        store.removeVisit(id: entry.id)
        historyChanged()
    }

    func clearHistory() {
        store.clearHistory()
        historyChanged()
    }

    /// The address of every bookmark and favourite of every profile: the active one's as they are
    /// now, the others' read from their keep suites without opening them. The site icons kept when
    /// history is cleared (`FaviconStore.removeAll(keeping:)`): the icon folder is shared by every
    /// profile. Guest keeps no bookmarks and is not in the list.
    static func everyProfilesBookmarkedPages() -> [URL] {
        var pages = shared.bookmarks.map(\.url)
        for profile in Profiles.shared.list.profiles where profile.id != ProfileStorage.current.id {
            let suite = ProfilePaths(id: profile.id).keepSuiteName(bundleID: ProfileStorage.bundleID)
            let rows = KeepDefaults.storedValues(inSuite: suite)[Keys.bookmarks] as? Data
            pages += (BookmarkRows.decode(rows) ?? []).map(\.url)
        }
        return pages
    }

    // MARK: Pages sent from a phone

    /// The page a phone sent has opened in a normal tab: right after `recordVisit` keeps it.
    func recordSent(title: String, url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        store.recordSent(title: title, url: url)
        sentPages = store.sentPages()
    }

    /// Takes `page` off From Your Phone, or every page (nil). They stay in history.
    func removeSent(_ page: SentPage? = nil) {
        store.removeSent(page)
        sentPages = store.sentPages()
    }

    // MARK: Recent Searches

    /// Keeps `input`, submitted on the search screen, when it is a search from a normal tab
    /// (`RecentSearches.adding`); `isPrivate` is true for a private tab and for Guest.
    func recordSearch(_ input: String, engines: SearchEngines, isPrivate: Bool) {
        guard !isPrivate else { return }
        store.recordSearch(input, engines: engines, isPrivate: isPrivate)
        recentSearches = store.recentSearches()
    }

    /// The search screen's Clear Recent Searches.
    func clearRecentSearches() {
        store.clearRecentSearches()
        recentSearches = []
    }

    /// The newest `limit` visits, for the History panel: those in memory, hot's newest until the
    /// rest is read (`loadAllHistory`).
    func history(limit: Int) -> [HistoryEntry] {
        store.recentHistory(limit: limit)
    }

    /// Whether every page is in memory; until then the History panel shows hot's newest.
    var isAllHistoryLoaded: Bool { store.isAllHistoryLoaded }

    /// Reads the rest of history in the background (the History panel scrolled down); the panel
    /// fetches again through `historyRevision` when it arrives.
    func loadAllHistory() {
        store.loadAllHistory(reason: "History panel")
    }

    // MARK: History from the phone (PhoneLibrary)

    /// One page of history, searched by the store, given to `reply` once every page is in.
    func historyPage(matching query: String, offset: Int, limit: Int, reply: @escaping ([HistoryEntry]) -> Void) {
        store.historyPage(matching: query, offset: offset, limit: limit, reply: reply)
    }

    func historyEntry(_ id: UUID) -> HistoryEntry? { store.visit(id: id) }

    @discardableResult
    func removeHistory(ids: [UUID]) -> Int {
        let count = store.removeVisits(ids: ids)
        historyChanged()
        return count
    }

    @discardableResult
    func removeHistory(onSite site: String) -> Int {
        let count = store.removeVisits(onSite: site)
        historyChanged()
        return count
    }

    @discardableResult
    func removeHistory(since start: Date) -> Int {
        let count = store.removeVisits(since: start)
        historyChanged()
        return count
    }

    private static let topSiteCount = 12

    /// Remove History Items took pages away (`BrowserStore.onHistoryPruned`).
    func historyPruned() { historyChanged() }

    private func historyChanged() {
        historyRevision += 1
        // Clear History, Clear History On Exit and removing the history since a time take Recent
        // Searches and the pages sent from a phone too.
        let searches = store.recentSearches()
        if searches != recentSearches { recentSearches = searches }
        let sent = store.sentPages()
        if sent != sentPages { sentPages = sent }
        let sites = store.topSites(limit: Self.topSiteCount)
        if sites != topSites { topSites = sites }
    }

    /// Local matches used by the address bar: bookmarks first, then the newest visits. The store
    /// filters history itself, so this stays quick however long history gets. With nothing typed,
    /// the newest visits.
    func matches(for query: String, limit: Int = 8) -> [SiteMatch] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.recentHistory(limit: limit).map(Self.siteMatch) }
        let bookmarkHits =
            bookmarks
            .filter { $0.title.lowercased().contains(q) || $0.url.absoluteString.lowercased().contains(q) }
            .prefix(limit)
            .map { SiteMatch(id: $0.id, title: $0.title, url: $0.url, isBookmark: true) }
        let historyHits = store.historyMatches(q, limit: limit + bookmarkHits.count).map(Self.siteMatch)
        var seen = Set<String>()
        return (bookmarkHits + historyHits)
            .filter { seen.insert($0.url.normalizedForComparison).inserted }
            .prefix(limit)
            .map { $0 }
    }

    /// The search screen's completion for `query` (`AddressCompletion.best`), from this profile's
    /// bookmarks and history. It only reads them: a private tab gets it as it gets Bookmarks and
    /// History while typing, and writes nothing.
    func completion(for query: String, now: Date = Date()) -> SiteMatch? {
        guard let typed = AddressCompletion.typedAddress(query) else { return nil }
        let saved = bookmarks.filter { AddressCompletion.matches(key: $0.url.normalizedForComparison, typed: typed) }
            .map {
                AddressCompletion.Candidate(
                    id: $0.id, title: $0.title, url: $0.url, visitCount: 0, lastVisited: nil, isBookmark: true)
            }
        let visited = store.historyCompletions(typed).map(AddressCompletion.Candidate.init)
        return AddressCompletion.best(for: query, in: saved + visited, now: now)
    }

    private static func siteMatch(_ entry: HistoryEntry) -> SiteMatch {
        SiteMatch(id: entry.id, title: entry.title, url: entry.url, isBookmark: false)
    }

    // MARK: Persistence

    /// Writes the bookmarks at once, before the caller reports the change: a kill right after
    /// (tvOS ending the app in the background, a crash, a test's relaunch) must not take a bookmark
    /// the TV said was added, as Safari writes one at once. They waited a second here until
    /// 2026-11-16, longer while the main thread was busy, and a kill in that second lost them
    /// (docs/bugs/2026-11-16-favourites-lost-on-a-kill.md). What only follows the bookmarks waits a
    /// quiet second (`followUp`), so a Move's steps do not redo it at each step. False when the
    /// keep suite refused the write: the list is then as stored.
    @discardableResult
    private func commit() -> Bool {
        guard write() else { return false }
        followUpItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.followUp() }
        followUpItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
        return true
    }

    /// Writes the bookmarks now, and what follows them. False when the keep suite refused them (its
    /// cap, or a stored list this build cannot read): the list then goes back to what is stored,
    /// and the suite's `writeRefused` makes the TV say it could not save.
    @discardableResult
    func saveNow() -> Bool {
        guard write() else { return false }
        followUp()
        return true
    }

    private func write() -> Bool {
        carriedWrite?.cancel()
        carriedWrite = nil
        // Bookmarks are written whole: a new one is refused at the budget (`toggleBookmark`),
        // and none the user saved is ever dropped, even from a list an older build let grow.
        // History is saved by the store as it changes.
        guard let data = BookmarkRows.encode(bookmarks.map(\.stored)), defaults.trySet(data, forKey: Keys.bookmarks)
        else {
            bookmarks = stored
            return false
        }
        // A bookmark made this run takes the id the next launch reads back (`BookmarkRows.storedIDs`),
        // so On Launch's app and an app's tab still name it after a relaunch (C32).
        let ids = BookmarkRows.storedIDs(bookmarks.map(\.id))
        if ids != bookmarks.map(\.id) {
            for index in bookmarks.indices { bookmarks[index].id = ids[index] }
        }
        stored = bookmarks
        return true
    }

    private func followUp() {
        followUpItem?.cancel()
        followUpItem = nil
        // Icon files of removed favourites, or replaced icons, go with them.
        FavoriteIconStore.shared.prune(keeping: Set(bookmarks.compactMap(\.icon?.file)))
        // Siri listens for favourites' names (`FavoriteEntity`) and must learn changed ones.
        BrowserShortcuts.updateAppShortcutParameters()
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// A new profile's favourites: the first of the suggested sites, Wikipedia in the app's
    /// language (`SuggestedSites`; owner, 2026-12-06). They replaced the ten Webby seeded.
    static var starterFavorites: [Bookmark] {
        SuggestedSites.starters(language: Bundle.main.preferredLocalizations.first).map {
            Bookmark(title: $0.name, url: $0.url, isFavorite: true)
        }
    }
}
