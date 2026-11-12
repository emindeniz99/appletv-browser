//
//  ExtensionArchive.swift
//  BrowserCore
//
//  Reads a packed browser extension: a `.crx` (Chrome's CRX2 or CRX3 header in front of a ZIP
//  file), an `.xpi` or a `.zip`. Only stored and deflated entries are read, each checked against
//  its CRC-32, and the archive is refused when an entry's path could leave the extension's folder
//  or the whole would be larger than the limits below. The CRX signature is not checked: the
//  install sheet shows where the file came from and its digest, and the user decides.
//

import Compression
import Foundation

public enum ExtensionArchiveError: Error, Equatable, Sendable {
    case notAnArchive
    case badCRXHeader
    case truncated
    case unsupportedCompression(UInt16)
    case encrypted
    case unsafePath(String)
    case tooLarge
    case tooManyFiles
    case checksum(String)
    case duplicate(String)
}

public struct ExtensionArchive: Sendable {
    /// The most bytes the files may take once unpacked.
    public static let maxUnpackedBytes = 64 * 1024 * 1024
    public static let maxFiles = 4_000
    /// The most a packed extension may weigh, downloaded or sent from the phone.
    public static let maxFileBytes = 32 * 1024 * 1024

    /// Path to contents, paths with `/` and no leading slash. Folders are not listed.
    public let files: [String: Data]

    public init(files: [String: Data]) {
        self.files = files
    }

    /// Reads `data`, a CRX or a plain ZIP file.
    public init(data: Data) throws {
        let zip = try Self.stripCRXHeader(data)
        files = try Self.unzip(zip)
    }

    /// The ZIP part of `data`: after a CRX header when there is one, else all of it.
    public static func stripCRXHeader(_ data: Data) throws -> Data {
        let bytes = [UInt8](data.prefix(16))
        guard bytes.count >= 4 else { throw ExtensionArchiveError.notAnArchive }
        if bytes[0] == 0x50, bytes[1] == 0x4B { return data }  // "PK"
        guard bytes[0...3] == [0x43, 0x72, 0x32, 0x34] else { throw ExtensionArchiveError.notAnArchive }  // "Cr24"
        guard bytes.count >= 12 else { throw ExtensionArchiveError.badCRXHeader }
        let version = le32(bytes, 4)
        let start: Int
        switch version {
        case 2:
            guard bytes.count >= 16 else { throw ExtensionArchiveError.badCRXHeader }
            start = 16 + Int(le32(bytes, 8)) + Int(le32(bytes, 12))
        case 3:
            start = 12 + Int(le32(bytes, 8))
        default:
            throw ExtensionArchiveError.badCRXHeader
        }
        guard start < data.count else { throw ExtensionArchiveError.badCRXHeader }
        let zip = data.subdata(in: data.startIndex + start..<data.endIndex)
        guard zip.prefix(2) == Data([0x50, 0x4B]) else { throw ExtensionArchiveError.badCRXHeader }
        return zip
    }

    // MARK: ZIP

    static func le16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    static func le32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }

    /// Every file in the ZIP archive `data`, found through its central directory.
    public static func unzip(_ data: Data) throws -> [String: Data] {
        let bytes = [UInt8](data)
        // The end of central directory record: 22 bytes, then up to 64 KB of comment.
        guard bytes.count >= 22 else { throw ExtensionArchiveError.notAnArchive }
        var end = -1
        var index = bytes.count - 22
        let lowest = max(0, bytes.count - 22 - 65_535)
        while index >= lowest {
            if bytes[index] == 0x50, bytes[index + 1] == 0x4B, bytes[index + 2] == 0x05, bytes[index + 3] == 0x06 {
                end = index
                break
            }
            index -= 1
        }
        guard end >= 0 else { throw ExtensionArchiveError.notAnArchive }
        let count = Int(le16(bytes, end + 10))
        let directorySize = Int(le32(bytes, end + 12))
        let directoryOffset = Int(le32(bytes, end + 16))
        guard count <= maxFiles else { throw ExtensionArchiveError.tooManyFiles }
        guard directoryOffset + directorySize <= end else { throw ExtensionArchiveError.truncated }
        var files: [String: Data] = [:]
        var total = 0
        var cursor = directoryOffset
        for _ in 0..<count {
            guard cursor + 46 <= bytes.count, le32(bytes, cursor) == 0x0201_4B50 else {
                throw ExtensionArchiveError.truncated
            }
            let flags = le16(bytes, cursor + 8)
            let method = le16(bytes, cursor + 10)
            let crc = le32(bytes, cursor + 16)
            let compressedSize = Int(le32(bytes, cursor + 20))
            let size = Int(le32(bytes, cursor + 24))
            let nameLength = Int(le16(bytes, cursor + 28))
            let extraLength = Int(le16(bytes, cursor + 30))
            let commentLength = Int(le16(bytes, cursor + 32))
            let localOffset = Int(le32(bytes, cursor + 42))
            guard cursor + 46 + nameLength <= bytes.count else { throw ExtensionArchiveError.truncated }
            let name = String(decoding: bytes[(cursor + 46)..<(cursor + 46 + nameLength)], as: UTF8.self)
            cursor += 46 + nameLength + extraLength + commentLength
            if name.hasSuffix("/") { continue }
            let path = try safePath(name)
            guard flags & 1 == 0 else { throw ExtensionArchiveError.encrypted }
            total += size
            guard total <= maxUnpackedBytes, size <= maxUnpackedBytes else { throw ExtensionArchiveError.tooLarge }
            guard files[path] == nil else { throw ExtensionArchiveError.duplicate(path) }
            // The local header repeats the name and has its own extra field; the data follows it.
            guard localOffset + 30 <= bytes.count, le32(bytes, localOffset) == 0x0403_4B50 else {
                throw ExtensionArchiveError.truncated
            }
            let start = localOffset + 30 + Int(le16(bytes, localOffset + 26)) + Int(le16(bytes, localOffset + 28))
            guard start + compressedSize <= bytes.count else { throw ExtensionArchiveError.truncated }
            let stored = Data(bytes[start..<(start + compressedSize)])
            let contents: Data
            switch method {
            case 0:
                guard compressedSize == size else { throw ExtensionArchiveError.truncated }
                contents = stored
            case 8:
                contents = try inflate(stored, size: size)
            default:
                throw ExtensionArchiveError.unsupportedCompression(method)
            }
            guard CRC32.checksum(contents) == crc else { throw ExtensionArchiveError.checksum(path) }
            files[path] = contents
        }
        return files
    }

    /// `name` as a relative path inside the extension, or an error when it could reach outside:
    /// an absolute path, a `..` part, a backslash or a NUL.
    public static func safePath(_ name: String) throws -> String {
        guard !name.isEmpty, !name.hasPrefix("/"), !name.contains("\\"), !name.contains("\0") else {
            throw ExtensionArchiveError.unsafePath(name)
        }
        let parts = name.split(separator: "/", omittingEmptySubsequences: true)
        guard !parts.isEmpty, !parts.contains(where: { $0 == ".." || $0 == "." }) else {
            throw ExtensionArchiveError.unsafePath(name)
        }
        return parts.joined(separator: "/")
    }

    /// Raw DEFLATE (RFC 1951) to exactly `size` bytes.
    static func inflate(_ data: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { (destination: UnsafeMutableRawBufferPointer) -> Int in
            data.withUnsafeBytes { (source: UnsafeRawBufferPointer) -> Int in
                guard let out = destination.bindMemory(to: UInt8.self).baseAddress,
                    let input = source.bindMemory(to: UInt8.self).baseAddress
                else { return 0 }
                return compression_decode_buffer(out, size, input, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw ExtensionArchiveError.truncated }
        return output
    }
}

/// CRC-32 (IEEE 802.3), as ZIP stores it.
public enum CRC32 {
    static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }

    public static func checksum(_ data: Data) -> UInt32 { finish(update(start, data)) }

    /// The running value before any byte; `update` with each part, then `finish`.
    public static let start: UInt32 = 0xFFFF_FFFF

    public static func update(_ crc: UInt32, _ data: Data) -> UInt32 {
        data.withUnsafeBytes { bytes in
            table.withUnsafeBufferPointer { table in
                var crc = crc
                for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
                return crc
            }
        }
    }

    public static func finish(_ crc: UInt32) -> UInt32 { crc ^ 0xFFFF_FFFF }
}
