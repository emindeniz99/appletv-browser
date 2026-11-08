//
//  RemoteCertificate.swift
//  BrowserRemote
//
//  The TV's own certificate for the secure phone remote, and when to replace it. A browser accepts
//  a WebTransport server's certificate by hash (`serverCertificateHashes`) only when it is ECDSA
//  P-256 and valid for at most 14 days (W3C WebTransport; measured on 2026-11-08: 14 days work,
//  15 fail, names are not checked). The certificate is self-signed X.509 v3, written here in DER
//  with no extensions: nothing reads more than its key, its dates and its hash.
//

import CryptoKit
import Foundation

/// The DER (X.690) encodings a certificate needs.
enum DER {
    static func tlv(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        [tag] + length(content.count) + content
    }

    static func length(_ count: Int) -> [UInt8] {
        guard count >= 0x80 else { return [UInt8(count)] }
        var bytes: [UInt8] = []
        var rest = count
        while rest > 0 {
            bytes.insert(UInt8(rest & 0xff), at: 0)
            rest >>= 8
        }
        return [0x80 | UInt8(bytes.count)] + bytes
    }

    static func sequence(_ items: [[UInt8]]) -> [UInt8] { tlv(0x30, items.flatMap { $0 }) }
    static func set(_ items: [[UInt8]]) -> [UInt8] { tlv(0x31, items.flatMap { $0 }) }

    /// A non-negative INTEGER from big-endian bytes: no leading zeros, and a zero in front when the
    /// first bit is set, so it does not read as negative.
    static func unsignedInteger(_ bytes: [UInt8]) -> [UInt8] {
        var trimmed = Array(bytes.drop { $0 == 0 })
        if trimmed.isEmpty || trimmed[0] & 0x80 != 0 { trimmed.insert(0, at: 0) }
        return tlv(0x02, trimmed)
    }

    static func objectIdentifier(_ components: [UInt64]) -> [UInt8] {
        guard components.count >= 2 else { return tlv(0x06, []) }
        var bytes = base128(components[0] * 40 + components[1])
        for component in components.dropFirst(2) { bytes += base128(component) }
        return tlv(0x06, bytes)
    }

    private static func base128(_ value: UInt64) -> [UInt8] {
        var bytes = [UInt8(value & 0x7f)]
        var rest = value >> 7
        while rest > 0 {
            bytes.insert(UInt8(rest & 0x7f) | 0x80, at: 0)
            rest >>= 7
        }
        return bytes
    }

    /// A BIT STRING of whole bytes (no unused bits).
    static func bitString(_ bytes: [UInt8]) -> [UInt8] { tlv(0x03, [0] + bytes) }
    static func utf8String(_ text: String) -> [UInt8] { tlv(0x0c, Array(text.utf8)) }
    static func explicit(_ number: UInt8, _ content: [UInt8]) -> [UInt8] { tlv(0xa0 | number, content) }

    /// RFC 5280, section 4.1.2.5: UTCTime for the years 1950 to 2049, GeneralizedTime otherwise,
    /// both in UTC to the second.
    static func time(_ date: Date) -> [UInt8] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = parts.year ?? 1970
        func two(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
        let rest = two(parts.month) + two(parts.day) + two(parts.hour) + two(parts.minute) + two(parts.second) + "Z"
        if (1950...2049).contains(year) { return tlv(0x17, Array((two(year % 100) + rest).utf8)) }
        return tlv(0x18, Array((String(format: "%04d", year) + rest).utf8))
    }
}

public enum SelfSignedCertificate {
    /// What the name says; no browser reads it.
    public static let commonName = "Web Browser phone remote"

    private static let ecdsaWithSHA256: [UInt64] = [1, 2, 840, 10_045, 4, 3, 2]
    private static let ecPublicKey: [UInt64] = [1, 2, 840, 10_045, 2, 1]
    private static let prime256v1: [UInt64] = [1, 2, 840, 10_045, 3, 1, 7]
    private static let commonNameAttribute: [UInt64] = [2, 5, 4, 3]

    /// The part of the certificate that is signed. `publicKey` is the P-256 point in X9.63 form
    /// (65 bytes, `04 ‖ x ‖ y`); `serial` is up to 20 random bytes.
    static func tbs(publicKey: [UInt8], serial: [UInt8], notBefore: Date, notAfter: Date) -> [UInt8] {
        let algorithm = DER.sequence([DER.objectIdentifier(ecdsaWithSHA256)])
        let name = DER.sequence([
            DER.set([DER.sequence([DER.objectIdentifier(commonNameAttribute), DER.utf8String(commonName)])])
        ])
        let keyInfo = DER.sequence([
            DER.sequence([DER.objectIdentifier(ecPublicKey), DER.objectIdentifier(prime256v1)]),
            DER.bitString(publicKey),
        ])
        return DER.sequence([
            DER.explicit(0, DER.unsignedInteger([2])),  // v3
            DER.unsignedInteger(serial),
            algorithm,
            name,
            DER.sequence([DER.time(notBefore), DER.time(notAfter)]),
            name,
            keyInfo,
        ])
    }

    /// The certificate's DER. `sign` returns the ECDSA signature of its argument with SHA-256, in
    /// DER (`SecKeyCreateSignature` with `.ecdsaSignatureMessageX962SHA256`, or CryptoKit's
    /// `derRepresentation`).
    public static func make(
        publicKey: [UInt8], notBefore: Date, validity: TimeInterval = CertificateSchedule.validity,
        serial: [UInt8] = RemoteChannel.randomBytes(16), sign: ([UInt8]) throws -> [UInt8]
    ) rethrows -> [UInt8] {
        let start = Date(timeIntervalSince1970: notBefore.timeIntervalSince1970.rounded(.down))
        let body = tbs(publicKey: publicKey, serial: serial, notBefore: start, notAfter: start + validity)
        return DER.sequence([
            body, DER.sequence([DER.objectIdentifier(ecdsaWithSHA256)]), DER.bitString(try sign(body)),
        ])
    }

    /// What the phone pins: SHA-256 of the DER, base64url.
    public static func hash(_ der: [UInt8]) -> String { Base64URL.encode(Array(SHA256.hash(data: der))) }
}

/// When the TV makes and replaces its certificates. Each is valid for 13 days from its
/// `notBefore`, which lies a day before it is first used (a phone's clock may be behind); it is
/// in use for 10 days, with two days of validity left for a TV that was off when it was due.
/// The next one is made as soon as the current one is in use, and announced to every phone that
/// connects, so a phone that connects at least every 10 days never scans the code again.
public enum CertificateSchedule {
    public static let day: TimeInterval = 86_400
    public static let validity = 13 * day
    public static let lead = day
    public static let period = 10 * day

    public struct Plan: Equatable, Sendable {
        /// The certificate to serve, and the one after it, by `notBefore`.
        public var inUse: Date
        public var next: Date
        /// Certificates to make, and existing ones no longer needed, by `notBefore`.
        public var make: [Date]
        public var remove: [Date]
    }

    /// The plan for certificates with the `existing` start dates at `now`. The one in use is the
    /// latest whose first day of use has come and which has a day of validity left; failing that
    /// one already valid (a TV clock a little behind); failing both, a new one.
    public static func plan(existing: [Date], now: Date) -> Plan {
        let usable = existing.filter { $0 <= now && now < $0 + validity - day }
        let started = usable.filter { $0 + lead <= now }
        let inUse =
            started.max() ?? usable.max()
            ?? Date(timeIntervalSince1970: (now - lead).timeIntervalSince1970.rounded(.down))
        let next = inUse + period
        let keep = [inUse, next]
        return Plan(
            inUse: inUse, next: next, make: keep.filter { !existing.contains($0) },
            remove: existing.filter { !keep.contains($0) })
    }
}
