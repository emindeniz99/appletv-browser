//
//  BookmarkColumns.swift
//  BrowserCore
//
//  Bookmarks as the profile's suite keeps them (`library.bookmarks`): columns of JSON in a
//  `CompactBlob` (LZMA), docs/storage.md. Addresses are a table of beginnings and the rest,
//  dates whole seconds each a difference from the one before, favourites and icons the positions
//  that have them, and ids small numbers (`BookmarkID`) instead of UUIDs. The app's `Bookmark` and
//  a backup's `BackupBookmark` have the same fields; both go through `BackupBookmark` here.
//

import Foundation

public enum BookmarkColumns {
    struct Columns: Codable {
        /// Numbers (`BookmarkID`), each a difference from the one before.
        var n: [Int] = []
        var a = BrowserCore.Columns.Addresses()
        var t: [String] = []
        /// Dates added, whole seconds since 2001, each a difference from the one before.
        var d: [Int] = []
        /// The positions of the favourites.
        var f: [Int] = []
        /// The positions with an icon, and per icon its file, colour and short name.
        var ip: [Int] = []
        var ii: [String] = []
        var ic: [String?] = []
        var `in`: [String?] = []
    }

    /// The blob for `bookmarks`, in their order. A bookmark whose id is not a `BookmarkID` (one made
    /// this run) gets the next free number, so its id changes at the next launch.
    public static func encode(_ bookmarks: [BackupBookmark]) -> Data? {
        let stored = Set(bookmarks.compactMap { BookmarkID.number($0.id) }.filter { $0 > 0 })
        var next = (stored.max() ?? 0) + 1
        var given = Set<Int>()
        var columns = Columns()
        var numbers: [Int] = []
        var dates: [Int] = []
        for (position, bookmark) in bookmarks.enumerated() {
            var number = BookmarkID.number(bookmark.id) ?? 0
            if number <= 0 || given.contains(number) {
                // Made this run, or a repeated id (a copy): the next free number.
                number = next
                next += 1
            }
            given.insert(number)
            numbers.append(number)
            columns.t.append(bookmark.title)
            dates.append(BrowserCore.Columns.seconds(bookmark.dateAdded))
            if bookmark.isFavorite { columns.f.append(position) }
            if let icon = bookmark.icon {
                columns.ip.append(position)
                columns.ii.append(icon.file)
                columns.ic.append(icon.color)
                columns.in.append(icon.name)
            }
        }
        columns.n = BrowserCore.Columns.deltas(numbers)
        columns.d = BrowserCore.Columns.deltas(dates)
        columns.a = BrowserCore.Columns.Addresses(bookmarks.map(\.url.absoluteString))
        return (try? ColumnPayload.encode(columns)).map { CompactBlob.encode($0, codec: .lzma) }
    }

    /// The bookmarks of a blob `encode` made, or of plain JSON of `[BackupBookmark]` (a test, an
    /// older build). Nil when it is neither; a bookmark whose address does not parse is left out.
    public static func decode(_ data: Data?) -> [BackupBookmark]? {
        guard let data else { return nil }
        guard data.starts(with: CompactBlob.magic) else {
            return try? JSONDecoder().decode([BackupBookmark].self, from: data)
        }
        guard let payload = try? CompactBlob.decode(data),
            let (columns, _) = try? ColumnPayload.decode(Columns.self, from: payload)
        else { return nil }
        let count = columns.n.count
        guard columns.a.count == count, columns.t.count == count, columns.d.count == count,
            columns.ii.count == columns.ip.count, columns.ic.count == columns.ip.count,
            columns.in.count == columns.ip.count
        else { return nil }
        let numbers = BrowserCore.Columns.undeltas(columns.n)
        let dates = BrowserCore.Columns.undeltas(columns.d)
        let addresses = columns.a.addresses
        let favorites = Set(columns.f)
        var icons: [Int: FavoriteIcon] = [:]
        for (index, position) in columns.ip.enumerated() {
            icons[position] = FavoriteIcon(file: columns.ii[index], color: columns.ic[index], name: columns.in[index])
        }
        return (0..<count).compactMap { position in
            URL(string: addresses[position]).map {
                BackupBookmark(
                    id: BookmarkID.uuid(numbers[position]), title: columns.t[position], url: $0,
                    isFavorite: favorites.contains(position), dateAdded: BrowserCore.Columns.date(dates[position]),
                    icon: icons[position])
            }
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
