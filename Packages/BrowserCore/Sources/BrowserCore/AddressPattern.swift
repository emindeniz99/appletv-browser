//
//  AddressPattern.swift
//  BrowserCore
//
//  The address part of a filter rule, in the syntax Adblock Plus started and every list uses:
//  `||` a host name's start (at any of its labels), `|` the address's start or end, `*` anything,
//  `^` a separator (anything but a letter, a digit or `_-.%`) or the end. Compared without case.
//  A regular expression address (`/…/`) is not read. Matching never backtracks past a `*`: the
//  first place each piece fits is as good as any later one, so a list cannot make it slow.
//

import Foundation

struct AddressPattern: Sendable {
    private enum Start { case anywhere, address, host }

    private var start = Start.anywhere
    private var endsAddress = false
    /// What stands between the `*`s, in lowercase.
    private var pieces: [[UInt8]] = []

    /// The longest in the lists is under 200 bytes.
    static let maxBytes = 1024

    /// Nil for a regular expression, and for a pattern past `maxBytes`.
    init?(_ pattern: String) {
        guard pattern.utf8.count <= Self.maxBytes,
            !(pattern.count > 1 && pattern.hasPrefix("/") && pattern.hasSuffix("/"))
        else { return nil }
        var text = Substring(pattern.lowercased())
        if text.hasPrefix("||") {
            start = .host
            text = text.dropFirst(2)
        } else if text.hasPrefix("|") {
            start = .address
            text = text.dropFirst()
        }
        if text.hasSuffix("|") {
            endsAddress = true
            text = text.dropLast()
        }
        pieces = text.split(separator: "*", omittingEmptySubsequences: false).map { Array($0.utf8) }
    }

    /// Whether the pattern matches `address`, the UTF-8 of an http(s) address in lowercase.
    func matches(_ address: [UInt8]) -> Bool {
        switch start {
        case .anywhere: return matches(address, from: 0, isAnchored: false)
        case .address: return matches(address, from: 0, isAnchored: true)
        case .host: return Self.labelStarts(in: address).contains { matches(address, from: $0, isAnchored: true) }
        }
    }

    private func matches(_ address: [UInt8], from offset: Int, isAnchored: Bool) -> Bool {
        var position = offset
        for (index, piece) in pieces.enumerated() {
            let isLast = index == pieces.count - 1
            if index == 0, isAnchored {
                guard let end = Self.end(of: piece, in: address, at: position) else { return false }
                position = end
                if isLast, endsAddress { return position == address.count }
            } else if isLast, endsAddress {
                return (position...address.count).contains {
                    Self.end(of: piece, in: address, at: $0) == address.count
                }
            } else {
                guard
                    let end = (position...address.count).lazy.compactMap({ Self.end(of: piece, in: address, at: $0) })
                        .first
                else { return false }
                position = end
            }
        }
        return true
    }

    /// Where `piece` ends when it stands at `offset`; a `^` at the address's end takes nothing.
    private static func end(of piece: [UInt8], in address: [UInt8], at offset: Int) -> Int? {
        var position = offset
        for byte in piece {
            guard position < address.count else {
                if byte == UInt8(ascii: "^") { continue }
                return nil
            }
            guard byte == UInt8(ascii: "^") ? isSeparator(address[position]) : byte == address[position] else {
                return nil
            }
            position += 1
        }
        return position
    }

    private static func isSeparator(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
            UInt8(ascii: "0")...UInt8(ascii: "9"), 0x80...:
            false
        default: !"_-.%".utf8.contains(byte)
        }
    }

    /// The places in `address` where a label of its host name starts.
    private static func labelStarts(in address: [UInt8]) -> [Int] {
        guard let colon = address.firstIndex(of: UInt8(ascii: ":")), address[colon...].starts(with: Array("://".utf8))
        else { return [] }
        let first = colon + 3
        let end = address[first...].firstIndex { "/?#".utf8.contains($0) } ?? address.count
        // A user name and password before the host.
        let host = address[first..<end].lastIndex(of: UInt8(ascii: "@")).map { $0 + 1 } ?? first
        return [host] + (host..<end).filter { address[$0] == UInt8(ascii: ".") }.map { $0 + 1 }
    }
}
