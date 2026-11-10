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

    @Test("Columns: attachments come back byte for byte, addresses split and join, deltas undo")
    func columns() throws {
        struct Sample: Codable, Equatable {
            var a: Columns.Addresses
            var d: [Int]
        }
        let addresses = [
            "https://example.com/a?b=1", "https://example.com/", "http://other.example", "about:blank",
            "https://example.com#top",
        ]
        let sample = Sample(a: Columns.Addresses(addresses), d: Columns.deltas([5, 9, 9, 2]))
        #expect(sample.a.h == ["https://example.com", "http://other.example", ""], "each beginning once")
        let attachments = [Data([1, 2, 3]), Data(), Data(repeating: 0xAB, count: 1000)]
        let (back, files) = try ColumnPayload.decode(
            Sample.self, from: ColumnPayload.encode(sample, attachments: attachments))
        #expect(back == sample)
        #expect(back.a.addresses == addresses)
        #expect(Columns.undeltas(back.d) == [5, 9, 9, 2])
        #expect(files == attachments)
    }

    @Test("A date is kept in whole seconds, never earlier than written")
    func secondsRoundUp() {
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000.2)
        #expect(Columns.date(Columns.seconds(date)) >= date)
        #expect(Columns.seconds(date) == 800_000_001)
        #expect(Columns.seconds(Date(timeIntervalSinceReferenceDate: 800_000_000)) == 800_000_000)
    }
}

/// Bookmarks must survive in UserDefaults, so they are stored as compressed columns; nothing of a
/// bookmark may be lost on the way, and the ids must stay the same across launches.
@Suite struct BookmarkColumnsTests {
    private func bookmarks(_ count: Int) -> [BackupBookmark] {
        (0..<count).map { n in
            BackupBookmark(
                id: BookmarkID.uuid(n + 1), title: "Bookmark \(n) · ğüş",
                url: URL(string: "https://site\(n % 9).example/p/\(n)")!,
                isFavorite: n % 3 == 0, dateAdded: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(n * 61)),
                icon: n % 4 == 0
                    ? FavoriteIcon(file: "0123456789abcdef", color: n % 8 == 0 ? "#112233" : nil, name: "S\(n)") : nil)
        }
    }

    @Test("Every field comes back, ids included, in order")
    func roundTrip() throws {
        let marks = bookmarks(200)
        let back = try #require(BookmarkColumns.decode(BookmarkColumns.encode(marks)))
        #expect(back == marks)
    }

    @Test("A bookmark made this run gets a stored number once written, and two never share one")
    func newIDs() throws {
        var marks = bookmarks(3)
        marks.append(
            BackupBookmark(
                title: "New", url: URL(string: "https://new.example")!, isFavorite: false,
                dateAdded: Date(timeIntervalSinceReferenceDate: 1)))
        marks.append(marks[0])
        let back = try #require(BookmarkColumns.decode(BookmarkColumns.encode(marks)))
        #expect(back.count == 5)
        #expect(Set(back.map(\.id)).count == 5)
        #expect(back.allSatisfy { BookmarkID.number($0.id) != nil })
        #expect(Array(back.prefix(3).map(\.id)) == Array(marks.prefix(3).map(\.id)), "stored ids stay")
    }

    @Test("Plain JSON of an earlier build still reads; a damaged blob reads as nothing")
    func fallbacks() throws {
        let marks = bookmarks(5)
        #expect(BookmarkColumns.decode(try JSONEncoder().encode(marks)) == marks)
        var blob = try #require(BookmarkColumns.encode(marks))
        blob[blob.count - 1] ^= 0xFF
        #expect(BookmarkColumns.decode(blob) == nil)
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
        let stored = try #require(BookmarkColumns.encode(marks)).count
        #expect(CompactJSON.measuredSize(marks) == stored)
        let others = marks.map {
            Other(id: $0.id, title: $0.title, url: $0.url, isFavorite: $0.isFavorite, dateAdded: $0.dateAdded)
        }
        let withoutIcons = marks.map {
            var mark = $0
            mark.icon = nil
            return mark
        }
        #expect(CompactJSON.measuredSize(others) == BookmarkColumns.encode(withoutIcons)?.count)
    }
}
