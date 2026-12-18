import Foundation
import Testing

@testable import BrowserCore

/// The blob format everything compact in UserDefaults uses. A blob that is damaged must be refused
/// whole, never half read, and anyone must be able to inspect a pulled blob with standard tools.
@Suite struct CompactBlobTests {
    private let payload = Data((0..<20_000).map { UInt8(truncatingIfNeeded: $0 / 7) })

    @Test("Every codec gives back the exact payload, and LZMA writes a standard .xz stream after the header")
    func roundTrip() throws {
        for codec in CompactBlob.Codec.allCases {
            let blob = CompactBlob.encode(payload, codec: codec)
            #expect(try CompactBlob.decode(blob) == payload, "\(codec)")
        }
        let lzma = CompactBlob.encode(payload, codec: .lzma)
        #expect(Array(lzma.prefix(4)) == Array("WBSB".utf8))
        #expect(Array(lzma.dropFirst(CompactBlob.headerBytes).prefix(6)) == [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00])
        #expect(lzma.count < payload.count / 4, "the payload repeats; LZMA must shrink it")
    }

    @Test("A payload compression would grow is stored as it is")
    func tinyStaysRaw() throws {
        let tiny = Data("{\"n\":[1]}".utf8)
        let blob = CompactBlob.encode(tiny, codec: .lzma)
        #expect(blob[5] == CompactBlob.Codec.none.rawValue)
        #expect(blob.count == CompactBlob.headerBytes + tiny.count)
        #expect(try CompactBlob.decode(blob) == tiny)
    }

    @Test("A damaged, cut or foreign blob is refused with its reason")
    func damageIsRefused() {
        let blob = CompactBlob.encode(payload, codec: .lzma)
        var flipped = blob
        flipped[flipped.count - 10] ^= 0x01
        #expect(throws: CompactBlob.Failure.self) { try CompactBlob.decode(flipped) }
        #expect(throws: CompactBlob.Failure.tooShort) { try CompactBlob.decode(blob.prefix(8)) }
        var foreign = blob
        foreign[0] = 0x00
        #expect(throws: CompactBlob.Failure.wrongMagic) { try CompactBlob.decode(foreign) }
        var newer = blob
        newer[4] = 9
        #expect(throws: CompactBlob.Failure.newerVersion(9)) { try CompactBlob.decode(newer) }
        // The checksum covers what decompression gives, so a stored blob with a bad byte in its
        // payload but a valid header is caught too.
        var raw = CompactBlob.encode(payload, codec: .none)
        raw[CompactBlob.headerBytes + 5] ^= 0xFF
        #expect(throws: CompactBlob.Failure.wrongChecksum) { try CompactBlob.decode(raw) }
    }

    @Test("A blob read under another key is refused: the key is part of its checksum")
    func keyInChecksum() throws {
        let payload = Data("{\"v\":1,\"r\":[]}".utf8)
        let blob = CompactBlob.encode(payload, codec: .lzma, key: "history")
        #expect(try CompactBlob.decode(blob, key: "history") == payload)
        // Moved under another list's key (a slip of a migration, a hand edit), it must not read as that list.
        #expect(throws: CompactBlob.Failure.wrongChecksum) { try CompactBlob.decode(blob, key: "tabs") }
        #expect(throws: CompactBlob.Failure.wrongChecksum) { try CompactBlob.decode(blob) }
    }

    @Test("A length past the limit is refused before anything is allocated, and a longer stream is damaged")
    func lengthIsChecked() throws {
        let payload = Data(repeating: 7, count: 4_096)
        var blob = CompactBlob.encode(payload, codec: .lzma)
        // A damaged header saying 4 GB must not make the reader try to allocate it.
        var huge = blob
        huge.replaceSubrange(8..<12, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(throws: CompactBlob.Failure.tooLong(Int(UInt32.max))) { try CompactBlob.decode(huge) }
        // A header that says less than the stream holds is damage, never a short read.
        blob.replaceSubrange(8..<12, with: [0x00, 0x08, 0x00, 0x00])
        #expect {
            try CompactBlob.decode(blob)
        } throws: { error in
            (error as? CompactBlob.Failure).map { !$0.mayBeNewer } ?? false
        }
    }

    @Test("Newer versions and unknown codecs are told apart from damage, so they can be kept")
    func newerIsNotDamage() {
        #expect(CompactBlob.Failure.newerVersion(2).mayBeNewer)
        #expect(CompactBlob.Failure.unknownCodec(9).mayBeNewer)
        #expect(!CompactBlob.Failure.wrongChecksum.mayBeNewer)
        #expect(!CompactBlob.Failure.wrongLength.mayBeNewer)
    }

    @Test("A date is kept in whole seconds, never earlier than written")
    func secondsRoundUp() {
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000.2)
        #expect(StoredTime.date(StoredTime.seconds(date)) >= date)
        #expect(StoredTime.seconds(date) == 800_000_001)
        #expect(StoredTime.seconds(Date(timeIntervalSinceReferenceDate: 800_000_000)) == 800_000_000)
    }
}

/// Bookmarks must survive in UserDefaults, so they are stored as compressed columns; nothing of a
/// bookmark may be lost on the way, and the ids must stay the same across launches.
@Suite struct BookmarkRowsTests {
    private func bookmarks(_ count: Int) -> [BackupBookmark] {
        (0..<count).map { n in
            BackupBookmark(
                id: BookmarkID.uuid(n + 1), title: "Bookmark \(n) · ğüş",
                url: URL(string: "https://site\(n % 9).example/p/\(n)")!,
                isFavorite: n % 3 == 0, dateAdded: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(n * 61)),
                icon: n % 4 == 0
                    ? FavoriteIcon(file: "0123456789abcdef", color: n % 8 == 0 ? "#112233" : nil, name: "S\(n)") : nil,
                opensAsApp: n % 6 == 0)
        }
    }

    @Test("Every field comes back, ids included, in order")
    func roundTrip() throws {
        let marks = bookmarks(200)
        let back = try #require(BookmarkRows.decode(BookmarkRows.encode(marks)))
        #expect(back == marks)
    }

    @Test("Open as App is stored only where it is on, and a list written before it reads with it off")
    func openAsAppField() throws {
        let marks = bookmarks(7)
        let json = String(decoding: try #require(BookmarkRows.encode(marks)), as: UTF8.self)
        // Bookmarks 0 and 6 are apps: two "a" keys, none for the five others.
        #expect(json.components(separatedBy: "\"a\":true").count - 1 == 2)
        #expect(!json.contains("\"a\":false"))
        // A list from before the field: no key, so every bookmark reads as no app, with nothing to migrate.
        // The keys are sorted, so "a" comes first in its row.
        let before = json.replacingOccurrences(of: "\"a\":true,", with: "")
        let back = try #require(BookmarkRows.decode(Data(before.utf8)))
        #expect(back.allSatisfy { $0.opensAsApp == nil })
        #expect(back.map(\.title) == marks.map(\.title))
    }

    @Test("A bookmark made this run gets a stored number once written, and two never share one")
    func newIDs() throws {
        var marks = bookmarks(3)
        marks.append(
            BackupBookmark(
                title: "New", url: URL(string: "https://new.example")!, isFavorite: false,
                dateAdded: Date(timeIntervalSinceReferenceDate: 1)))
        marks.append(marks[0])
        let back = try #require(BookmarkRows.decode(BookmarkRows.encode(marks)))
        #expect(back.count == 5)
        #expect(Set(back.map(\.id)).count == 5)
        #expect(back.allSatisfy { BookmarkID.number($0.id) != nil })
        #expect(Array(back.prefix(3).map(\.id)) == Array(marks.prefix(3).map(\.id)), "stored ids stay")
        // The app takes these ids when it writes (C32): an id kept elsewhere, as On Launch's app,
        // must be the one the next launch reads, or the app it names is lost at the relaunch.
        #expect(BookmarkRows.storedIDs(marks.map(\.id)) == back.map(\.id))
    }

    @Test("A backup's plain JSON still reads; rows that do not read are left out one by one")
    func fallbacks() throws {
        let marks = bookmarks(5)
        #expect(BookmarkRows.decode(try JSONEncoder().encode(marks)) == marks)
        // One row a newer build wrote differently (no address) and one with an address that does not
        // parse: the others stay, so one bad row never costs the whole list.
        var json = String(decoding: try #require(BookmarkRows.encode(marks)), as: UTF8.self)
        json = json.replacingOccurrences(of: ",\"u\":\"https://site1.example/p/1\"", with: "")
        json = json.replacingOccurrences(of: "https://site2.example/p/2", with: "")
        let back = try #require(BookmarkRows.decode(Data(json.utf8)))
        #expect(back.map(\.title) == [marks[0].title, marks[3].title, marks[4].title])
        #expect(BookmarkRows.decode(Data("not json".utf8)) == nil)
    }

    @Test("Two rows with one id keep the first, so a list never shows a bookmark twice")
    func duplicateIDsMerge() throws {
        let marks = bookmarks(2)
        let json = String(decoding: try #require(BookmarkRows.encode(marks)), as: UTF8.self)
        let doubled = json.replacingOccurrences(of: "\"n\":2", with: "\"n\":1")
        #expect(BookmarkRows.decode(Data(doubled.utf8))?.map(\.title) == [marks[0].title])
    }

    @Test("A list a newer build wrote reads as nothing, so its reader can keep it as it is")
    func newerList() throws {
        let json = String(decoding: try #require(BookmarkRows.encode(bookmarks(2))), as: UTF8.self)
        #expect(BookmarkRows.decode(Data(json.replacingOccurrences(of: "\"v\":1", with: "\"v\":2").utf8)) == nil)
    }

    @Test("The share measures a list of bookmarks as it is stored, whatever type carries them")
    func measuredAsStored() throws {
        struct Other: Codable {
            var id: UUID
            var title: String
            var url: URL
            var isFavorite: Bool
            var dateAdded: Date
        }
        let marks = bookmarks(300)
        let stored = CompactBlob.encode(try #require(BookmarkRows.encode(marks)), codec: .lzma).count
        #expect(ListJSON.measuredSize(marks) == stored)
        let others = marks.map {
            Other(id: $0.id, title: $0.title, url: $0.url, isFavorite: $0.isFavorite, dateAdded: $0.dateAdded)
        }
        let withoutIcons = marks.map {
            // `Other` carries neither the icon nor Open as App.
            var mark = $0
            mark.icon = nil
            mark.opensAsApp = nil
            return mark
        }
        let storedWithout = CompactBlob.encode(try #require(BookmarkRows.encode(withoutIcons)), codec: .lzma).count
        #expect(ListJSON.measuredSize(others) == storedWithout)
    }
}
