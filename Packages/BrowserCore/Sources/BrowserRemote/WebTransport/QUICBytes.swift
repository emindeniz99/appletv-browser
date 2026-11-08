//
//  QUICBytes.swift
//  BrowserRemote
//
//  QUIC variable-length integers (RFC 9000, section 16) and a cursor over received bytes, for the
//  HTTP/3 and WebTransport framing of the secure phone remote (docs/remote.md). From the prototype
//  of 2026-11-08 (docs/research/2026-11-08-webtransport-remote.md).
//

enum VarInt {
    /// The largest value a variable-length integer holds: 2^62 - 1.
    static let max: UInt64 = (1 << 62) - 1

    /// `value` in the shortest of the four encodings. Every value this server writes is a constant
    /// or a length far below `max`; a larger one is written as `max`.
    static func encode(_ value: UInt64) -> [UInt8] {
        let value = Swift.min(value, max)
        switch value {
        case 0..<(1 << 6):
            return [UInt8(value)]
        case 0..<(1 << 14):
            return [UInt8(0x40 | (value >> 8)), UInt8(value & 0xff)]
        case 0..<(1 << 30):
            return [
                UInt8(0x80 | (value >> 24)), UInt8((value >> 16) & 0xff), UInt8((value >> 8) & 0xff),
                UInt8(value & 0xff),
            ]
        default:
            return (0..<8).map { index in
                let byte = UInt8((value >> UInt64(8 * (7 - index))) & 0xff)
                return index == 0 ? 0xc0 | byte : byte
            }
        }
    }
}

/// Reads from a byte array. A read past the end returns nil and leaves `position` where it was, so
/// a caller can wait for more of the stream and try again.
struct ByteReader {
    let bytes: [UInt8]
    private(set) var position: Int

    init(_ bytes: [UInt8], position: Int = 0) {
        self.bytes = bytes
        self.position = position
    }

    var isAtEnd: Bool { position >= bytes.count }

    mutating func varint() -> UInt64? {
        guard position < bytes.count else { return nil }
        let first = bytes[position]
        let length = 1 << Int(first >> 6)
        guard position + length <= bytes.count else { return nil }
        var value = UInt64(first & 0x3f)
        for index in 1..<length { value = value << 8 | UInt64(bytes[position + index]) }
        position += length
        return value
    }

    /// `count` bytes; nil when fewer are left or `count` does not fit an `Int`.
    mutating func take(_ count: UInt64) -> [UInt8]? {
        guard count <= UInt64(bytes.count - position) else { return nil }
        let end = position + Int(count)
        defer { position = end }
        return Array(bytes[position..<end])
    }

    mutating func byte() -> UInt8? {
        guard position < bytes.count else { return nil }
        defer { position += 1 }
        return bytes[position]
    }

    mutating func rest() -> [UInt8] {
        defer { position = bytes.count }
        return Array(bytes[position...])
    }
}

/// `0x2b603742`, for log lines.
func hex(_ value: UInt64) -> String { "0x" + String(value, radix: 16) }
