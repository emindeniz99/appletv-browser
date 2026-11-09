//
//  PhoneBookmarks.swift
//  Browser
//
//  The active profile's favourites and bookmark files from the phone (docs/remote.md, Bookmarks
//  on the phone): the phone adds the page on screen, renames, moves and deletes favourites, each
//  by its id, and sends or fetches a bookmark file. The server has already put a file's parts
//  together (`BookmarkUploads`); here it is read (`BookmarkFile`), what it would add is sent back
//  as a preview, and only the phone's Add merges it (`BookmarkImport`), counted again against the
//  bookmarks as they are then. Guest keeps no bookmarks, so nothing here runs in it. The locks
//  come before this: a locked session never gets here (`SessionLocks`), nor does any phone while
//  the profile waits for its PIN (`PhoneRemote.perform`).
//
//  The diagnostics log gets counts only: never an address or a title from a file.
//

import BrowserCore
import BrowserRemote
import Foundation

final class PhoneBookmarks {
    /// A file a session sent, read, waiting for its Add.
    private struct Pending {
        var id: String
        var parsed: BookmarkFile.Parsed
        var at: Double
    }

    /// How long a preview waits for Add, in seconds.
    static let previewLifetime = 300.0

    private var pending: [Int: Pending] = [:]
    /// Sends a message to one session.
    private let reply: ([String: any Sendable], Int) -> Void

    init(reply: @escaping ([String: any Sendable], Int) -> Void) {
        self.reply = reply
    }

    /// Another profile is active: a preview was counted against the other one's bookmarks.
    func profileChanged() {
        pending = [:]
    }

    /// A favourite edit; returns the notice for the phone, if any.
    func edit(_ edit: RemoteCommand.FavoriteEdit, in browser: BrowserViewController) -> String? {
        guard !Profiles.shared.isGuest else { return BookmarkNotice.guest }
        let library = LibraryStore.shared
        switch edit {
        case .addPage:
            // The page the phone sees: never a private tab's, which it does not know of.
            guard let tab = browser.currentTab, !tab.isPrivate, let url = tab.url,
                BookmarkFile.webURL(url.absoluteString) != nil
            else { return "no-page" }
            switch library.addFavorite(title: tab.displayTitle, url: url) {
            case .added, .madeFavorite: return BookmarkNotice.added
            case .exists: return BookmarkNotice.exists
            case .full: return BookmarkNotice.full
            }
        case .rename(let id, let title):
            switch library.renameFavorite(id, to: title) {
            case .done: return nil
            case .gone: return "favorite-gone"
            case .full: return BookmarkNotice.full
            }
        case .move(let id, let place):
            return library.moveFavorite(id, to: place) ? nil : "favorite-gone"
        case .delete(let id):
            return library.deleteFavorite(id) ? nil : "favorite-gone"
        }
    }

    /// A bookmark file in, its Add or Cancel, or an export.
    func transfer(_ transfer: RemoteCommand.BookmarkTransfer, from client: Int) {
        let now = ProcessInfo.processInfo.systemUptime
        pending = pending.filter { now - $0.value.at < Self.previewLifetime }
        switch transfer {
        case .part:
            break  // the server puts the parts together
        case .file(let id, let text):
            pending[client] = nil
            guard !Profiles.shared.isGuest else { return failed(id, BookmarkNotice.guest, to: client) }
            let parsed = BookmarkFile.parse(text)
            guard !parsed.entries.isEmpty else { return failed(id, BookmarkNotice.empty, to: client) }
            pending[client] = Pending(id: id, parsed: parsed, at: now)
            let report = LibraryStore.shared.importPreview(parsed)
            Diagnostics.log(
                .remote,
                "A phone sent a bookmark file: \(parsed.entries.count) links, \(parsed.skipped) not web addresses")
            reply(Self.message("preview", id: id, report), client)
        case .add(let id):
            guard !Profiles.shared.isGuest else { return failed(id, BookmarkNotice.guest, to: client) }
            guard let file = pending[client], file.id == id else { return failed(id, BookmarkNotice.gone, to: client) }
            pending[client] = nil
            let report = LibraryStore.shared.importBookmarks(file.parsed)
            Diagnostics.log(
                .remote,
                "Imported bookmarks from a phone: \(report.favorites) favourites, \(report.bookmarks) bookmarks, "
                    + "\(report.duplicates) already there, \(report.full) without room")
            reply(Self.message("done", id: id, report), client)
        case .cancel(let id):
            if pending[client]?.id == id { pending[client] = nil }
        case .export:
            guard !Profiles.shared.isGuest else {
                return reply(["t": "notice", "code": BookmarkNotice.guest, "warn": true], client)
            }
            let library = LibraryStore.shared
            let day = Date().formatted(.iso8601.year().month().day())
            reply(
                [
                    "t": "export", "name": "bookmarks-\(day).html", "data": library.exportFile(),
                    "count": library.bookmarks.count, "favorites": library.favorites.count,
                ], client)
        }
    }

    private func failed(_ id: String, _ code: String, to client: Int) {
        reply(["t": "import", "op": "failed", "id": id, "code": code], client)
    }

    private static func message(_ op: String, id: String, _ report: BookmarkImport.Report) -> [String: any Sendable] {
        [
            "t": "import", "op": op, "id": id, "favorites": report.favorites, "bookmarks": report.bookmarks,
            "duplicates": report.duplicates, "skipped": report.skipped, "full": report.full,
        ]
    }
}
