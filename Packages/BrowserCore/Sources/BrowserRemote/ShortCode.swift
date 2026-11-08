//
//  ShortCode.swift
//  BrowserRemote
//
//  The short code the TV shows under the QR code, for a phone that cannot scan it (docs/remote.md,
//  The typed code): seven characters from an alphabet without look-alikes, shown as "K7Q-4MZ8".
//  It is made from the QR code's secret, so it rotates, is used up and expires with it: the two
//  are one code, and using either uses both. Typed into the loader, it becomes a 32-byte secret
//  the same way on both sides, which then gives a token and a key like any other (`RemotePairing`).
//
//  Its space is small, 31^7 (about 2.75e10, 35 bits), so the server limits guesses (failed
//  pairings per address, and a limit for the whole TV that only the typed code obeys); the math is
//  in docs/remote.md.
//

import CryptoKit
import Foundation

public enum ShortCode {
    /// Digits and capitals without 0, 1, I, L and O.
    public static let alphabet = Array("23456789ABCDEFGHJKMNPQRSTUVWXYZ")
    public static let length = 7

    /// The short code of a QR code's secret: its first bytes of SHA-512, as seven characters.
    public static func of(_ code: RemotePairing) -> String {
        var value = SHA512.hash(data: Array("tvremote/v2/short-of".utf8) + code.secret).prefix(8)
            .reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        var text = ""
        for _ in 0..<length {
            text.append(alphabet[Int(value % UInt64(alphabet.count))])
            value /= UInt64(alphabet.count)
        }
        return text
    }

    /// What a phone typed, in the form the code is made from: capitals, without spaces and dashes;
    /// nil unless it is seven characters of the alphabet.
    public static func normalized(_ typed: String) -> String? {
        let text = typed.uppercased().filter { $0 != "-" && !$0.isWhitespace }
        guard text.count == length, text.allSatisfy(alphabet.contains) else { return nil }
        return text
    }

    /// "K7Q-4MZ8", for the screen.
    public static func display(_ code: String) -> String {
        "\(code.prefix(3))-\(code.dropFirst(3))"
    }

    /// The secret a typed code stands for: the first 32 bytes of SHA-512 of a label and the code.
    public static func pairing(_ code: String) -> RemotePairing {
        let secret = Array(SHA512.hash(data: Array("tvremote/v2/short".utf8) + Array(code.utf8)).prefix(32))
        // 32 of SHA-512's 64 bytes: always a valid secret.
        return RemotePairing(secret: secret) ?? RemotePairing.generate()
    }
}
