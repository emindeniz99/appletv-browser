//
//  BookmarkRows.swift
//  BrowserCore
//
//  Bookmarks as the keep suite holds them (`library.bookmarks`, docs/storage.md): a `StoredList`
//  of rows with one-letter keys, which the suite seals with LZMA. Ids are small numbers
//  (`BookmarkID`) instead of UUIDs, which would not compress; dates are whole seconds; a field
//  is left out when it is empty. The app's `Bookmark` and a backup's `BackupBookmark` have the
//  same fields; both go through `BackupBookmark` here.
//

import Foundation

public enum BookmarkRows {
    /// The rows' own format version (`StoredList.v`).
    public static let version = 1

    /// One bookmark. The keys are never renamed; a field added later is optional.
    struct Row: Codable, Equatable {
        /// `BookmarkID` number.
        var n: Int
        var u: String
        var t: String
        /// Date added, `StoredTime` seconds.
        var d: Int
        /// True for a favourite; left out otherwise.
        var f: Bool?
        /// The icon's file, colour and short name (`FavoriteIcon`).
        var i: String?
        var c: String?
        var m: String?
        /// True for a favourite that opens as an app (C32); left out otherwise.
        var a: Bool?
    }

    /// The stored JSON for `bookmarks`, in their order. A bookmark whose id is not a `BookmarkID`
    /// (one made this run) gets the next free number, so its id changes at the next launch.
    public static func encode(_ bookmarks: [BackupBookmark]) -> Data? {
        let numbers = numbers(bookmarks.map(\.id))
        let rows = zip(bookmarks, numbers).map { bookmark, number -> Row in
            Row(
                n: number, u: bookmark.url.absoluteString, t: bookmark.title,
                d: StoredTime.seconds(bookmark.dateAdded), f: bookmark.isFavorite ? true : nil,
                i: bookmark.icon?.file, c: bookmark.icon?.color, m: bookmark.icon?.name,
                a: bookmark.opensAsApp == true ? true : nil)
        }
        return try? StoredList.json(rows, version: version)
    }

    /// The ids `encode` gives the bookmarks `ids`, in order: the ones the next launch reads back.
    /// The app takes them as soon as a list is written (C32), so an id kept elsewhere (On Launch's
    /// app, a tab's app) still names its bookmark after a relaunch.
    public static func storedIDs(_ ids: [UUID]) -> [UUID] {
        numbers(ids).map(BookmarkID.uuid)
    }

    private static func numbers(_ ids: [UUID]) -> [Int] {
        let stored = Set(ids.compactMap(BookmarkID.number).filter { $0 > 0 })
        var next = (stored.max() ?? 0) + 1
        var given = Set<Int>()
        return ids.map { id in
            var number = BookmarkID.number(id) ?? 0
            if number <= 0 || given.contains(number) {
                // Made this run, or a repeated id (a copy): the next free number.
                number = next
                next += 1
            }
            given.insert(number)
            return number
        }
    }

    /// The bookmarks of what `encode` made, or of plain JSON of `[BackupBookmark]` (a backup's
    /// shape, a test). Nil when it is neither or a newer build wrote it. Rows read one by one: one
    /// whose address does not parse, or that does not decode, is left out, and of two with one
    /// id the first stays.
    public static func decode(_ data: Data?) -> [BackupBookmark]? {
        guard let data else { return nil }
        guard case .success(let list) = StoredList<Row>.read(data, version: version) else {
            return try? JSONDecoder().decode([BackupBookmark].self, from: data)
        }
        var seen = Set<Int>()
        return list.r.compactMap { row in
            guard seen.insert(row.n).inserted, let url = URL(string: row.u) else { return nil }
            return BackupBookmark(
                id: BookmarkID.uuid(row.n), title: row.t, url: url, isFavorite: row.f ?? false,
                dateAdded: StoredTime.date(row.d),
                icon: row.i.map { FavoriteIcon(file: $0, color: row.c, name: row.m) }, opensAsApp: row.a == true)
        }
    }
}

/// A stored bookmark's id: its number in the last eight bytes of a fixed UUID, so ids stay the
/// same across launches while the suite keeps a small number.
public enum BookmarkID {
    private static let prefix: [UInt8] = [0x57, 0x42, 0x42, 0x4F, 0x4F, 0x4B, 0x4D, 0x00]

    public static func uuid(_ number: Int) -> UUID {
        let bytes = prefix + withUnsafeBytes(of: UInt64(bitPattern: Int64(number)).bigEndian) { Array($0) }
        return UUID(
            uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9],
                bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            ))
    }

    public static func number(_ id: UUID) -> Int? {
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        guard Array(bytes[0..<8]) == prefix else { return nil }
        return Int(Int64(bitPattern: bytes[8..<16].reduce(0) { $0 << 8 | UInt64($1) }))
    }
}
