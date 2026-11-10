//
//  CompactBlob.swift
//  BrowserCore
//
//  The one format the app keeps its larger data in UserDefaults with (docs/storage.md, Compact
//  storage): a 16-byte header, then the payload compressed. tvOS keeps only UserDefaults and the
//  Keychain, and a suite warns at 512 KB and ends the app at 1 MB, so lists that grow (history,
//  the tab session, bookmarks) are written as columns of JSON (`ColumnPayload`) and compressed.
//
//  Header, little-endian: the magic `WBSB`, the format version (1), the codec (`Codec`), two
//  reserved bytes, the payload's length before compression, and its CRC32 (IEEE, as zlib's).
//  Apple's LZMA writes a standard .xz stream, so a pulled blob reads with `tail -c +17 blob | xz -d`.
//  A blob whose header, length or checksum does not match is refused, never half read.
//

import Foundation

public enum CompactBlob {
    public enum Codec: UInt8, Sendable, CaseIterable {
        /// Stored as it is: for payloads too small to gain from compression.
        case none = 0
        /// Apple's LZMA (an .xz stream): the smallest, about 10 ms to write 100 KB on a Mac.
        case lzma = 1
        /// LZFSE: larger, several times faster.
        case lzfse = 2
    }

    public enum Failure: Error, Equatable, Sendable {
        case tooShort, wrongMagic
        case newerVersion(UInt8)
        case unknownCodec(UInt8)
        case notDecompressed, wrongLength, wrongChecksum
    }

    public static let headerBytes = 16
    static let magic: [UInt8] = Array("WBSB".utf8)
    static let version: UInt8 = 1

    /// `payload`, compressed with `codec`, after the header.
    public static func encode(_ payload: Data, codec: Codec) -> Data {
        var body = payload
        var used = codec
        // A payload compression does not shrink (a few hundred bytes: an .xz stream alone takes
        // about 60) is stored as it is.
        if codec != .none, let compressed = try? (payload as NSData).compressed(using: codec.algorithm) as Data,
            compressed.count < payload.count
        {
            body = compressed
        } else {
            used = .none
        }
        var blob = Data(capacity: headerBytes + body.count)
        blob.append(contentsOf: magic)
        blob.append(contentsOf: [version, used.rawValue, 0, 0])
        blob.append(littleEndian: UInt32(truncatingIfNeeded: payload.count))
        blob.append(littleEndian: CRC32.checksum(payload))
        blob.append(body)
        return blob
    }

    /// The payload of a blob `encode` made, checked against its length and checksum.
    public static func decode(_ blob: Data) throws(Failure) -> Data {
        let bytes = [UInt8](blob.prefix(headerBytes))
        guard bytes.count == headerBytes else { throw .tooShort }
        guard Array(bytes[0..<4]) == magic else { throw .wrongMagic }
        guard bytes[4] <= version else { throw .newerVersion(bytes[4]) }
        guard let codec = Codec(rawValue: bytes[5]) else { throw .unknownCodec(bytes[5]) }
        let length = Int(UInt32(littleEndian: bytes, at: 8))
        let checksum = UInt32(littleEndian: bytes, at: 12)
        let body = blob.dropFirst(headerBytes)
        let payload: Data
        if codec == .none {
            payload = Data(body)
        } else {
            guard let data = try? (Data(body) as NSData).decompressed(using: codec.algorithm) as Data else {
                throw .notDecompressed
            }
            payload = data
        }
        guard payload.count == length else { throw .wrongLength }
        guard CRC32.checksum(payload) == checksum else { throw .wrongChecksum }
        return payload
    }
}

extension CompactBlob.Codec {
    fileprivate var algorithm: NSData.CompressionAlgorithm {
        switch self {
        case .none, .lzma: .lzma
        case .lzfse: .lzfse
        }
    }
}

/// A payload of columns: a `Codable` struct of arrays as JSON (keys sorted, no escaped slashes), then the
/// binary values the struct points at by index (a tab's WebKit state, a subtitle file's cues),
/// which as base64 in the JSON would take a third more. Layout: the JSON's length (4 bytes,
/// little-endian), the JSON, each attachment's length (4 bytes each), the attachments.
public enum ColumnPayload {
    public static func encode<Columns: Encodable>(_ columns: Columns, attachments: [Data] = []) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        let json = try encoder.encode(columns)
        var data = Data(capacity: 8 + json.count + attachments.reduce(4 * attachments.count) { $0 + $1.count })
        data.append(littleEndian: UInt32(json.count))
        data.append(json)
        data.append(littleEndian: UInt32(attachments.count))
        for attachment in attachments { data.append(littleEndian: UInt32(attachment.count)) }
        for attachment in attachments { data.append(attachment) }
        return data
    }

    public static func decode<Columns: Decodable>(_ type: Columns.Type, from data: Data) throws -> (Columns, [Data]) {
        let bytes = [UInt8](data)
        var offset = 0
        func next() throws -> Int {
            guard offset + 4 <= bytes.count else { throw CompactBlob.Failure.tooShort }
            defer { offset += 4 }
            return Int(UInt32(littleEndian: bytes, at: offset))
        }
        let jsonLength = try next()
        guard offset + jsonLength <= bytes.count else { throw CompactBlob.Failure.tooShort }
        let columns = try JSONDecoder().decode(Columns.self, from: data.subdata(in: offset..<offset + jsonLength))
        offset += jsonLength
        let count = try next()
        let lengths = try (0..<count).map { _ in try next() }
        var attachments: [Data] = []
        attachments.reserveCapacity(count)
        for length in lengths {
            guard offset + length <= bytes.count else { throw CompactBlob.Failure.tooShort }
            attachments.append(data.subdata(in: offset..<offset + length))
            offset += length
        }
        return (columns, attachments)
    }
}

/// Helpers the column structs share: numbers as differences from the one before (dates in whole
/// seconds), addresses split into a table of their scheme and host and the rest.
public enum Columns {
    /// Each value minus the one before it; the first as it is.
    public static func deltas(_ values: [Int]) -> [Int] {
        var previous = 0
        return values.map { value in
            defer { previous = value }
            return value &- previous
        }
    }

    public static func undeltas(_ deltas: [Int]) -> [Int] {
        var running = 0
        return deltas.map { delta in
            running = running &+ delta
            return running
        }
    }

    /// A date as whole seconds since 2001, rounded up: a date read back is never earlier than the
    /// one written, so a delete of "everything since" a moment never misses a page.
    public static func seconds(_ date: Date) -> Int {
        let interval = date.timeIntervalSinceReferenceDate
        guard interval.isFinite else { return interval < 0 ? Int(Int32.min) : Int(Int32.max) }
        return Int(interval.rounded(.up))
    }

    public static func date(_ seconds: Int) -> Date { Date(timeIntervalSinceReferenceDate: TimeInterval(seconds)) }

    /// Addresses as a table of their beginnings (scheme and host, `https://example.com`), an index
    /// into it per address, and the rest (`/path?query`). An address without `://` is all rest
    /// under the empty beginning.
    public struct Addresses: Codable, Equatable, Sendable {
        /// The beginnings, each once.
        public var h: [String] = []
        /// Per address, its beginning's index in `h`.
        public var i: [Int] = []
        /// Per address, what follows its beginning.
        public var r: [String] = []

        public init() {}

        public init(_ addresses: [String]) {
            var index: [String: Int] = [:]
            i.reserveCapacity(addresses.count)
            r.reserveCapacity(addresses.count)
            for address in addresses {
                let (head, rest) = Self.split(address)
                let number: Int
                if let known = index[head] {
                    number = known
                } else {
                    number = h.count
                    index[head] = number
                    h.append(head)
                }
                i.append(number)
                r.append(rest)
            }
        }

        public var addresses: [String] {
            zip(i, r).map { number, rest in (h.indices.contains(number) ? h[number] : "") + rest }
        }

        public var count: Int { r.count }

        static func split(_ address: String) -> (String, String) {
            guard let scheme = address.range(of: "://") else { return ("", address) }
            let rest = address[scheme.upperBound...]
            let end = rest.firstIndex { $0 == "/" || $0 == "?" || $0 == "#" } ?? rest.endIndex
            return (String(address[..<end]), String(address[end...]))
        }
    }
}

extension Data {
    fileprivate mutating func append(littleEndian value: UInt32) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

extension UInt32 {
    fileprivate init(littleEndian bytes: [UInt8], at offset: Int) {
        self = (0..<4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << (8 * $1) }
    }
}

/// A value kept in UserDefaults as compressed JSON (`CompactBlob`, LZMA): the per-site lists. A
/// read also takes plain JSON, which a test or an older build may have written.
public enum CompactJSON {
    public static func encode<Value: Encodable>(_ value: Value) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        return (try? encoder.encode(value)).map { CompactBlob.encode($0, codec: .lzma) }
    }

    public static func decode<Value: Decodable>(_ type: Value.Type, from data: Data?) -> Value? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(Value.self, from: payload(of: data))
    }

    /// The JSON inside a blob, or `data` itself when it is not one.
    public static func payload(of data: Data) -> Data {
        guard data.starts(with: CompactBlob.magic) else { return data }
        return (try? CompactBlob.decode(data)) ?? Data()
    }

    /// The bytes `items` take as stored: how `DefaultsBudget` measures a compressed share. Items
    /// with a bookmark's fields (the app's `Bookmark`, `BackupBookmark`) are measured as
    /// `BookmarkColumns` writes them; anything else as its JSON array compressed with LZMA.
    public static func measuredSize<Item: Encodable>(_ items: [Item]) -> Int {
        if let marks = items as? [BackupBookmark] { return BookmarkColumns.encode(marks)?.count ?? Int.max }
        guard let json = try? JSONEncoder().encode(items) else { return Int.max }
        if let marks = try? JSONDecoder().decode([BackupBookmark].self, from: json) {
            return BookmarkColumns.encode(marks)?.count ?? Int.max
        }
        return CompactBlob.encode(json, codec: .lzma).count
    }
}
