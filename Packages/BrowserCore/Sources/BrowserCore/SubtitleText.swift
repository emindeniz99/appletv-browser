//
//  SubtitleText.swift
//  BrowserCore
//
//  The text of a subtitle file the phone sent (docs/engine.md, A subtitle file from the phone).
//  Files made today are UTF-8, but old `.srt` files are often in a Windows code page, and the
//  owner's are Turkish: Windows-1254, or Windows-1252 for western European languages, or UTF-16
//  from some editors. The phone sends the file's bytes; this decides how to read them:
//
//  1. A byte order mark: UTF-8 (`EF BB BF`), UTF-16 little-endian (`FF FE`), big-endian (`FE FF`).
//  2. Bytes that are valid UTF-8 are UTF-8 (ASCII is too).
//  3. Anything else is a single-byte Windows code page. Windows-1254 and Windows-1252 differ in
//     only six letters: `D0 DD DE F0 FD FE` are `Ğ İ Ş ğ ı ş` in 1254 and `Ð Ý Þ ð ý þ` in 1252,
//     and 1254 has no `Ž ž` (`8E 9E`). A file with any of the six and neither of those two is read
//     as Turkish; one without is the same text either way, and one with `Ž` or `ž` is 1252.
//     Icelandic and Faroese, the languages that use `ð þ ý`, would read as Turkish.
//
//  ISO-8859-9 (Latin-5) is Windows-1254 above `9F`, so its files read correctly too, and so does
//  ISO-8859-1 as Windows-1252. The tables below are written out rather than taken from
//  CoreFoundation, whose converters refuse a byte a code page leaves undefined.
//

import Foundation

public enum SubtitleText {
    public enum Encoding: String, Sendable, Equatable {
        case utf8 = "UTF-8"
        case utf16LittleEndian = "UTF-16LE"
        case utf16BigEndian = "UTF-16BE"
        case windows1254 = "Windows-1254"
        case windows1252 = "Windows-1252"
    }

    /// `data` as text, with the encoding it was read in; nil only for UTF-16 that does not decode
    /// (an odd byte count, an unpaired surrogate). A byte order mark is not part of the text.
    public static func decode(_ data: Data) -> (text: String, encoding: Encoding)? {
        let bytes = [UInt8](data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            return (String(decoding: bytes.dropFirst(3), as: UTF8.self), .utf8)
        }
        if bytes.starts(with: [0xFF, 0xFE]) {
            return utf16(bytes.dropFirst(2), bigEndian: false).map { ($0, .utf16LittleEndian) }
        }
        if bytes.starts(with: [0xFE, 0xFF]) {
            return utf16(bytes.dropFirst(2), bigEndian: true).map { ($0, .utf16BigEndian) }
        }
        if let text = String(validating: bytes, as: UTF8.self) { return (text, .utf8) }
        let encoding = codePage(of: bytes)
        return (windows(bytes, encoding), encoding)
    }

    /// Windows-1254 or Windows-1252, by the letters where they differ.
    static func codePage(of bytes: [UInt8]) -> Encoding {
        var turkish = false
        for byte in bytes {
            switch byte {
            case 0x8E, 0x9E: return .windows1252
            case 0xD0, 0xDD, 0xDE, 0xF0, 0xFD, 0xFE: turkish = true
            default: break
            }
        }
        return turkish ? .windows1254 : .windows1252
    }

    private static func utf16(_ bytes: ArraySlice<UInt8>, bigEndian: Bool) -> String? {
        guard bytes.count.isMultiple(of: 2) else { return nil }
        var units: [UInt16] = []
        units.reserveCapacity(bytes.count / 2)
        var index = bytes.startIndex
        while index < bytes.endIndex {
            let first = UInt16(bytes[index])
            let second = UInt16(bytes[index + 1])
            units.append(bigEndian ? first << 8 | second : second << 8 | first)
            index += 2
        }
        return String(validating: units, as: UTF16.self)
    }

    /// Windows-1252 from 80 to 9F; 1254 is the same there except 8E and 9E. Undefined bytes
    /// (81, 8D, 8F, 90, 9D) become U+FFFD.
    private static let windowsHigh: [Unicode.Scalar] = [
        "\u{20AC}", "\u{FFFD}", "\u{201A}", "\u{0192}", "\u{201E}", "\u{2026}", "\u{2020}", "\u{2021}",
        "\u{02C6}", "\u{2030}", "\u{0160}", "\u{2039}", "\u{0152}", "\u{FFFD}", "\u{017D}", "\u{FFFD}",
        "\u{FFFD}", "\u{2018}", "\u{2019}", "\u{201C}", "\u{201D}", "\u{2022}", "\u{2013}", "\u{2014}",
        "\u{02DC}", "\u{2122}", "\u{0161}", "\u{203A}", "\u{0153}", "\u{FFFD}", "\u{017E}", "\u{0178}",
    ]

    /// Where Windows-1254 differs from Latin-1 above 9F.
    private static let turkishLetters: [UInt8: Unicode.Scalar] = [
        0xD0: "\u{011E}", 0xDD: "\u{0130}", 0xDE: "\u{015E}", 0xF0: "\u{011F}", 0xFD: "\u{0131}", 0xFE: "\u{015F}",
    ]

    private static func windows(_ bytes: [UInt8], _ encoding: Encoding) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(bytes.count)
        for byte in bytes {
            switch byte {
            case 0x80...0x9F:
                let scalar = windowsHigh[Int(byte - 0x80)]
                // 8E and 9E (Ž ž) are not in Windows-1254.
                scalars.append(encoding == .windows1254 && (byte == 0x8E || byte == 0x9E) ? "\u{FFFD}" : scalar)
            default:
                if encoding == .windows1254, let letter = turkishLetters[byte] {
                    scalars.append(letter)
                } else {
                    scalars.append(Unicode.Scalar(byte))
                }
            }
        }
        return String(scalars)
    }
}
