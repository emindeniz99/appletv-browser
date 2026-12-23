//
//  PhoneLibrary.swift
//  Browser
//
//  The phone's Library (docs/remote.md, The Library on the phone): the active profile's
//  bookmarks, Save for Later, history and Website Settings, read by the phone a list at a time (answered to that
//  phone only, never in the broadcast state) and edited many items at once. An edit of many items
//  is one command, applied as one change (`BookmarkBatch` in BrowserCore), so the start page shows
//  it at once and the bookmarks stay within their share of the defaults budget.
//
//  Guest keeps no bookmarks, history or website settings, so nothing here runs in it. The locks
//  come before this: a locked session never gets here (`SessionLocks`), nor does any phone while
//  the profile waits for its PIN (`PhoneRemote.perform`). Private tabs write no history, so the
//  phone never sees them here either.
//
//  The diagnostics log gets counts only: never an address, a title or a site.
//

import BrowserCore
import BrowserRemote
import Foundation

final class PhoneLibrary {
    private typealias Notice = LibraryNotice

    /// Sends a message to one session.
    private let reply: ([String: any Sendable], Int) -> Void
    /// Runs Clear History as the TV's History panel does (every visit, the per-site lists, Recently
    /// Closed, the tabs' saved history).
    private let clearAllHistory: () -> Void
    /// The phone reset Website Settings: the open tabs follow, as after Settings > Website Settings.
    private let websitesChanged: () -> Void

    init(
        reply: @escaping ([String: any Sendable], Int) -> Void, clearAllHistory: @escaping () -> Void,
        websitesChanged: @escaping () -> Void
    ) {
        self.reply = reply
        self.clearAllHistory = clearAllHistory
        self.websitesChanged = websitesChanged
    }

    /// When each list last changed, for the state; nil in Guest, which keeps none of them.
    static func revisions() -> LibraryRevisions? {
        guard !Profiles.shared.isGuest else { return nil }
        let library = LibraryStore.shared
        return LibraryRevisions(
            bookmarks: library.bookmarksRevision & 0x7FFF_FFFF, history: library.historyRevision & 0x7FFF_FFFF,
            websites: WebsiteSettings.fingerprint(), addOns: PhoneAddOns.revision(),
            saved: library.savedPagesRevision & 0x7FFF_FFFF)
    }

    func perform(_ command: LibraryCommand, from client: Int) {
        guard !Profiles.shared.isGuest else {
            let bookmarks: Bool
            switch command {
            case .bookmarks, .addBookmark, .editBookmark, .deleteBookmarks, .favorite, .sortFavorites,
                .deleteAllBookmarks:
                bookmarks = true
            default:
                bookmarks = false
            }
            return notice(bookmarks ? BookmarkNotice.guest : Notice.guest, to: client)
        }
        let library = LibraryStore.shared
        switch command {
        case .bookmarks:
            reply(
                [
                    "t": "lib", "op": "bookmarks",
                    // `app`: Open as App, the switch in the phone's editor (C32).
                    "items": library.bookmarks.map {
                        [
                            "id": $0.id.uuidString, "title": $0.title, "url": $0.url.absoluteString,
                            "fav": $0.isFavorite, "app": $0.isWebApp,
                        ] as [String: any Sendable]
                    },
                ], client)
        case .history(let query, let from, let count):
            // One more than asked tells whether there is more. Answered once every page is in
            // memory: hot alone holds only the newest (docs/storage.md, History: hot and cold).
            let reply = self.reply
            library.historyPage(matching: query, offset: from, limit: count + 1) { entries in
                reply(
                    [
                        "t": "lib", "op": "history", "q": query, "from": from, "more": entries.count > count,
                        "items": entries.prefix(count).map {
                            [
                                "id": $0.id.uuidString, "title": $0.title, "url": $0.url.absoluteString,
                                "at": Int(saturating: $0.lastVisited.timeIntervalSince1970),
                            ] as [String: any Sendable]
                        },
                    ], client)
            }
        case .websites:
            reply(["t": "lib", "op": "websites", "items": Self.websites()], client)
        case .savedPages:
            reply(
                [
                    "t": "lib", "op": "saved",
                    "items": library.savedPages.pages.map {
                        [
                            "id": $0.id.uuidString, "title": $0.title, "url": $0.url.absoluteString, "read": $0.isRead,
                            "at": Int(saturating: $0.dateAdded.timeIntervalSince1970),
                        ] as [String: any Sendable]
                    },
                ], client)
        case .deleteSaved(let ids):
            if library.removeSaved(ids: Set(ids)) == 0 { notice(Notice.savedGone, to: client) }
        case .markSaved(let ids, let read):
            let known = Set(library.savedPages.pages.map(\.id))
            guard ids.contains(where: known.contains) else { return notice(Notice.savedGone, to: client) }
            library.setSavedRead(read, ids: Set(ids))

        case .addBookmark(let address, let title, let favorite):
            guard let url = BookmarkBatch.address(address) else { return notice(Notice.bookmarkInvalid, to: client) }
            let new = Bookmark(title: BookmarkFile.cleanTitle(title, url: url), url: url, isFavorite: favorite)
            if case .done = edit(library, BookmarkBatch.adding(new, to: library.bookmarks), client: client) {
                notice(favorite ? BookmarkNotice.added : Notice.bookmarkAdded, to: client)
            }
        case .editBookmark(let id, let title, let address, let opensAsApp):
            // Only what the phone changed: a field it left out stays as the TV has it.
            var url: URL?
            if let address {
                guard let typed = BookmarkBatch.address(address) else {
                    return notice(Notice.bookmarkInvalid, to: client)
                }
                url = typed
            }
            var change = BookmarkBatch.editing(
                library.bookmarks, id: id, title: title, url: url, opensAsApp: opensAsApp)
            if case .done(var records) = change, let index = records.firstIndex(where: { $0.id == id }),
                let old = library.bookmarks.first(where: { $0.id == id })
            {
                // The large icon is the old site's; a new title replaces the short name it showed.
                if !FavoriteIcon.applies(to: records[index].url, page: old.url) {
                    records[index].icon = nil
                } else if records[index].title != old.title {
                    records[index].icon?.name = nil
                }
                change = .done(records)
            }
            edit(library, change, client: client)
        case .deleteBookmarks(let ids):
            edit(library, BookmarkBatch.deleting(library.bookmarks, ids: Set(ids)), client: client)
        case .favorite(let ids, let on):
            edit(library, BookmarkBatch.favoriting(library.bookmarks, ids: Set(ids), on: on), client: client)
        case .sortFavorites:
            edit(library, .done(BookmarkBatch.sortingFavorites(library.bookmarks)), client: client)
        case .deleteAllBookmarks(let favoritesOnly):
            let count = library.bookmarks.count
            edit(
                library, .done(BookmarkBatch.deletingAll(library.bookmarks, favoritesOnly: favoritesOnly)),
                client: client)
            Diagnostics.log(.remote, "A phone deleted \(count - library.bookmarks.count) bookmarks at once")

        case .deleteHistory(let ids):
            if library.removeHistory(ids: ids) == 0 { notice(Notice.historyGone, to: client) }
        case .deleteHistorySite(let id):
            guard let entry = library.historyEntry(id), let site = HistorySite.site(of: entry.url) else {
                return notice(Notice.historyGone, to: client)
            }
            let count = library.removeHistory(onSite: site)
            Diagnostics.log(.remote, "A phone deleted one site's history: \(count) pages")
        case .clearHistory(let range):
            if let start = HistoryClearRange(rawValue: range.rawValue)?.start(now: Date()) {
                let count = library.removeHistory(since: start)
                Diagnostics.log(.remote, "A phone cleared history (\(range.rawValue)): \(count) pages")
            } else {
                clearAllHistory()
                Diagnostics.log(.remote, "A phone cleared all history")
            }
            notice(Notice.historyCleared, to: client)

        case .resetSites(let sites):
            let listed = Set(WebsiteSettings.items().map(\.site))
            let found = sites.filter(listed.contains)
            guard !found.isEmpty else { return notice(Notice.siteGone, to: client) }
            for site in found { WebsiteSettings.reset(site: site) }
            websitesChanged()
            notice(Notice.websitesReset, to: client)
        case .resetSetting(let site, let name):
            guard let kind = WebsiteSettingsIndex.Kind(rawValue: name),
                WebsiteSettings.items().first(where: { $0.site == site })?.kinds.contains(kind) == true
            else { return notice(Notice.siteGone, to: client) }
            WebsiteSettings.reset(site: site, kind: kind)
            websitesChanged()
        }
    }

    /// Applies a bookmark change and answers a refusal with its notice.
    @discardableResult
    private func edit(_ library: LibraryStore, _ change: BookmarkBatch.Change<Bookmark>, client: Int)
        -> BookmarkBatch.Change<Bookmark>
    {
        let result = library.apply(change)
        switch result {
        case .done: break
        case .gone: notice(Notice.bookmarkGone, to: client)
        case .exists: notice(Notice.bookmarkExists, to: client)
        case .full: notice(BookmarkNotice.full, to: client)
        }
        return result
    }

    private static func websites() -> [[String: any Sendable]] {
        WebsiteSettings.items().map { item in
            [
                "site": item.site,
                "set": WebsiteSettings.values(of: item).map { entry in
                    var setting: [String: any Sendable] = ["k": entry.kind.rawValue]
                    if let value = entry.value { setting["v"] = value }
                    return setting
                },
            ]
        }
    }

    private func notice(_ code: String, to client: Int) {
        reply(["t": "notice", "code": code, "warn": !Notice.done.contains(code)], client)
    }
}
