//
//  CompactBlob.swift
//  BrowserCore
//
//  The one format the app keeps its lists in UserDefaults with (docs/storage.md, Blobs): a
//  16-byte header, then the payload compressed. tvOS keeps only UserDefaults and the Keychain,
//  and a suite warns at 512 KB and ends the app at 1 MB, so each list is JSON (`StoredList`)
//  compressed with Apple's LZMA.
//
//  Header, little-endian: the magic `WBSB`, the format version (1), the codec (`Codec`), two
//  reserved bytes, the payload's length before compression, and a CRC32 (IEEE, as zlib's) over
//  the blob's key, a zero byte and the payload, so a blob written under another key fails its
//  check. Apple's LZMA writes a standard .xz stream, so a pulled blob reads with
//  `tail -c +17 blob | xz -d`. A blob whose header, length or checksum does not match is refused,
//  never half read.
//

import Compression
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
        /// The header gives a length past `maxPayloadBytes`; nothing was allocated for it.
        case tooLong(Int)
        case notDecompressed, wrongLength, wrongChecksum

        /// A blob a newer build may have written (a format version or codec this build does not
        /// know): it may be fine, so it is kept and never written over.
        public var mayBeNewer: Bool {
            switch self {
            case .newerVersion, .unknownCodec: true
            default: false
            }
        }
    }

    public static let headerBytes = 16
    /// The most a payload may take before compression. A history of 5,000 pages takes about 1 MB
    /// of JSON, so this leaves room for any list the app keeps while refusing a damaged length
    /// before a buffer is made for it.
    public static let maxPayloadBytes = 32 * 1024 * 1024
    static let magic: [UInt8] = Array("WBSB".utf8)
    static let version: UInt8 = 1

    /// Whether `data` starts like a blob (it may still fail its checks).
    public static func isBlob(_ data: Data) -> Bool { data.starts(with: magic) }

    /// `payload`, compressed with `codec`, after the header. `key` is the name the blob is stored
    /// under; it goes into the checksum, so `decode` with another key refuses the blob.
    public static func encode(_ payload: Data, codec: Codec, key: String? = nil) -> Data {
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
        blob.append(littleEndian: checksum(payload, key: key))
        blob.append(body)
        return blob
    }

    /// The payload of a blob `encode` made under `key`, checked against its length and checksum.
    public static func decode(_ blob: Data, key: String? = nil) throws(Failure) -> Data {
        let bytes = [UInt8](blob.prefix(headerBytes))
        guard bytes.count == headerBytes else { throw .tooShort }
        guard Array(bytes[0..<4]) == magic else { throw .wrongMagic }
        guard bytes[4] <= version else { throw .newerVersion(bytes[4]) }
        guard let codec = Codec(rawValue: bytes[5]) else { throw .unknownCodec(bytes[5]) }
        let length = Int(UInt32(littleEndian: bytes, at: 8))
        guard length <= maxPayloadBytes else { throw .tooLong(length) }
        let stored = UInt32(littleEndian: bytes, at: 12)
        let body = Data(blob.dropFirst(headerBytes))
        let payload: Data
        switch codec {
        case .none: payload = body
        case .lzma: payload = try decompress(body, length: length, algorithm: COMPRESSION_LZMA)
        case .lzfse: payload = try decompress(body, length: length, algorithm: COMPRESSION_LZFSE)
        }
        guard payload.count == length else { throw .wrongLength }
        guard checksum(payload, key: key) == stored else { throw .wrongChecksum }
        return payload
    }

    /// The payload, decompressed into a buffer of the header's length and one byte more: a stream
    /// that fills the extra byte holds more than its header says.
    private static func decompress(_ body: Data, length: Int, algorithm: compression_algorithm) throws(Failure)
        -> Data
    {
        guard length > 0 else { return Data() }
        var output = Data(count: length + 1)
        let written = output.withUnsafeMutableBytes { out -> Int in
            body.withUnsafeBytes { input -> Int in
                guard let destination = out.bindMemory(to: UInt8.self).baseAddress,
                    let source = input.bindMemory(to: UInt8.self).baseAddress
                else { return 0 }
                return compression_decode_buffer(destination, length + 1, source, body.count, nil, algorithm)
            }
        }
        guard written > 0 else { throw .notDecompressed }
        output.count = written
        return output
    }

    /// CRC32 over the key's UTF-8 bytes and a zero byte when there is a key, then the payload.
    static func checksum(_ payload: Data, key: String?) -> UInt32 {
        var crc = CRC32.start
        if let key {
            crc = CRC32.update(crc, Data(key.utf8))
            crc = CRC32.update(crc, Data([0]))
        }
        return CRC32.finish(CRC32.update(crc, payload))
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

/// Dates as the stored rows keep them: whole seconds since 2001, rounded up, so a date read back
/// is never earlier than the one written and a delete of "everything since" a moment never misses
/// a page.
public enum StoredTime {
    public static func seconds(_ date: Date) -> Int {
        let interval = date.timeIntervalSinceReferenceDate
        guard interval.isFinite else { return interval < 0 ? Int(Int32.min) : Int(Int32.max) }
        return Int(saturating: interval.rounded(.up))
    }

    public static func date(_ seconds: Int) -> Date { Date(timeIntervalSinceReferenceDate: TimeInterval(seconds)) }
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

/// A list a feature keeps in a keep suite, as JSON. The keep suite seals it (`KeepDefaults` in
/// BrowserStore), so the feature reads and writes plain JSON.
public enum ListJSON {
    public static func encode<Value: Encodable>(_ value: Value) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        return try? encoder.encode(value)
    }

    public static func decode<Value: Decodable>(_ type: Value.Type, from data: Data?) -> Value? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// The bytes `items` take as stored, sealed with LZMA: how `DefaultsBudget` measures a
    /// compressed share. Items with a bookmark's fields (the app's `Bookmark`, `BackupBookmark`)
    /// are measured as `BookmarkRows` writes them, saved pages as `SavedPageRows` does; anything
    /// else as its JSON array.
    public static func measuredSize<Item: Encodable>(_ items: [Item]) -> Int {
        if let marks = items as? [BackupBookmark] { return sealedSize(BookmarkRows.encode(marks)) }
        if let pages = items as? [SavedPage] { return sealedSize(SavedPageRows.encode(pages)) }
        guard let json = try? JSONEncoder().encode(items) else { return Int.max }
        if let marks = try? JSONDecoder().decode([BackupBookmark].self, from: json) {
            return sealedSize(BookmarkRows.encode(marks))
        }
        return sealedSize(json)
    }

    private static func sealedSize(_ json: Data?) -> Int {
        json.map { CompactBlob.encode($0, codec: .lzma).count } ?? Int.max
    }
}
