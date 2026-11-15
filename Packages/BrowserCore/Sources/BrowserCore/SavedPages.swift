//
//  SavedPages.swift
//  BrowserCore
//
//  Save for Later (DESIGN.md, The toolbar: Share; The start page; docs/storage.md, What lives
//  where): pages kept to read or watch later, as Safari's Reading List keeps them, without its
//  offline copies. The owner's name for it is Save for Later (2026-11-15), not Reading List and not
//  Watchlist. Each profile keeps its own list in its keep suite beside the bookmarks
//  (`library.savedPages`), newest saved first; a page opened from the list or the start page's
//  shelf is marked read, as Safari marks a Reading List item.
//
//  The list holds what the person saved and is never trimmed: past its share of the keep suite
//  (`DefaultsBudget.savedPages`) a new page is refused, as a bookmark is.
//

import Foundation

/// One page kept for later.
public struct SavedPage: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var url: URL
    public var dateAdded: Date
    /// When it was opened from Save for Later or marked as read; nil while it is unread.
    public var dateRead: Date?

    public init(id: UUID = UUID(), title: String, url: URL, dateAdded: Date, dateRead: Date? = nil) {
        self.id = id
        self.title = title
        self.url = url
        self.dateAdded = dateAdded
        self.dateRead = dateRead
    }

    public var isRead: Bool { dateRead != nil }
}

/// The list, newest saved first, and every change made to it.
public struct SavedPages: Equatable, Sendable {
    public private(set) var pages: [SavedPage]

    public init(_ pages: [SavedPage] = []) {
        self.pages = pages
    }

    public enum Saved: Equatable, Sendable {
        /// A new page, put first.
        case added
        /// The page was saved already: it goes first again, unread, with the new title. No second
        /// row is made for one address.
        case again
        /// Past the list's share of the keep suite; nothing changed.
        case full
        /// Not an http or https address with a host; nothing changed.
        case notWebPage
    }

    /// The unread pages, newest saved first: what the start page's shelf shows.
    public var unread: [SavedPage] { pages.filter { !$0.isRead } }

    /// Whether `url` is saved, compared as the bookmarks compare (`normalizedForComparison`).
    public func contains(_ url: URL?) -> Bool {
        guard let url else { return false }
        let key = url.normalizedForComparison
        return pages.contains { $0.url.normalizedForComparison == key }
    }

    /// Saves the page first. A title that is empty becomes the site's name, as a bookmark's does.
    public mutating func save(title: String, url: URL, now: Date = Date()) -> Saved {
        guard let web = BookmarkFile.webURL(url.absoluteString) else { return .notWebPage }
        let clean = BookmarkFile.cleanTitle(title, url: web)
        let key = web.normalizedForComparison
        if let index = pages.firstIndex(where: { $0.url.normalizedForComparison == key }) {
            let before = pages
            var page = pages.remove(at: index)
            page.title = clean
            page.dateRead = nil
            pages.insert(page, at: 0)
            // A longer title could pass the share; the list then stays as it was.
            guard DefaultsBudget.fits(pages, in: DefaultsBudget.savedPages) else {
                pages = before
                return .full
            }
            return .again
        }
        let page = SavedPage(title: clean, url: web, dateAdded: now)
        guard DefaultsBudget.canAdd(page, to: pages, in: DefaultsBudget.savedPages) else { return .full }
        pages.insert(page, at: 0)
        return .added
    }

    /// Removes every row of `url` (Share's Remove from Save for Later); false when none was there.
    @discardableResult
    public mutating func remove(url: URL) -> Bool {
        let key = url.normalizedForComparison
        let count = pages.count
        pages.removeAll { $0.url.normalizedForComparison == key }
        return pages.count != count
    }

    /// Removes the pages with these ids; how many went.
    @discardableResult
    public mutating func remove(ids: Set<UUID>) -> Int {
        let count = pages.count
        pages.removeAll { ids.contains($0.id) }
        return count - pages.count
    }

    /// Marks a page read or unread; false when it is gone or already so.
    @discardableResult
    public mutating func setRead(_ read: Bool, id: UUID, now: Date = Date()) -> Bool {
        guard let index = pages.firstIndex(where: { $0.id == id }), pages[index].isRead != read else { return false }
        pages[index].dateRead = read ? now : nil
        return true
    }

    /// The page at `url` was opened from Save for Later: it is read now. False when it was not
    /// saved or was read already. Its place in the list does not change, as in Safari.
    @discardableResult
    public mutating func opened(_ url: URL, now: Date = Date()) -> Bool {
        let key = url.normalizedForComparison
        var changed = false
        for index in pages.indices where pages[index].url.normalizedForComparison == key && !pages[index].isRead {
            pages[index].dateRead = now
            changed = true
        }
        return changed
    }
}

/// Save for Later as the keep suite holds it (`library.savedPages`, docs/storage.md): a
/// `StoredList` of rows with one-letter keys, sealed with LZMA by the suite, ids as small numbers
/// (`BookmarkID`), dates in whole seconds, a field left out when it is empty. Keys are never
/// renamed; a field added later is optional.
public enum SavedPageRows {
    /// The rows' own format version (`StoredList.v`).
    public static let version = 1

    struct Row: Codable, Equatable, Sendable {
        /// `BookmarkID` number.
        var n: Int
        var u: String
        var t: String
        /// Date saved, `StoredTime` seconds.
        var d: Int
        /// Date read, `StoredTime` seconds; left out while unread.
        var r: Int?
    }

    /// The stored JSON for `pages`, in their order. A page made this run gets the next free
    /// number, so its id changes once, at the next launch, as a bookmark's does.
    public static func encode(_ pages: [SavedPage]) -> Data? {
        let stored = Set(pages.compactMap { BookmarkID.number($0.id) }.filter { $0 > 0 })
        var next = (stored.max() ?? 0) + 1
        var given = Set<Int>()
        let rows = pages.map { page -> Row in
            var number = BookmarkID.number(page.id) ?? 0
            if number <= 0 || given.contains(number) {
                number = next
                next += 1
            }
            given.insert(number)
            return Row(
                n: number, u: page.url.absoluteString, t: page.title, d: StoredTime.seconds(page.dateAdded),
                r: page.dateRead.map(StoredTime.seconds))
        }
        return try? StoredList.json(rows, version: version)
    }

    /// The pages of what `encode` made, or of plain JSON of `[SavedPage]` (a backup's shape). Nil
    /// when it is neither or a newer build wrote it. A row whose address is not a web address, or
    /// that does not decode, is left out; of two with one id or one address the first stays.
    public static func decode(_ data: Data?) -> [SavedPage]? {
        guard let data else { return nil }
        guard case .success(let list) = StoredList<Row>.read(data, version: version) else {
            return try? JSONDecoder().decode([SavedPage].self, from: data)
        }
        return pages(list.r)
    }

    static func pages(_ rows: [Row]) -> [SavedPage] {
        var seen = Set<Int>()
        var addresses = Set<String>()
        return rows.compactMap { row in
            guard seen.insert(row.n).inserted, let url = BookmarkFile.webURL(row.u),
                addresses.insert(url.normalizedForComparison).inserted
            else { return nil }
            return SavedPage(
                id: BookmarkID.uuid(row.n), title: row.t, url: url, dateAdded: StoredTime.date(row.d),
                dateRead: row.r.map(StoredTime.date))
        }
    }
}
