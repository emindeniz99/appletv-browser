//
//  RemoteKeys.swift
//  BrowserRemote
//
//  What opens a session (docs/remote.md, Pairing): the code's secret, which only enrols a phone,
//  and each enrolled phone's own credential. A phone that scans the code connects with the code's
//  secret once; the TV then gives it a credential of its own (`enrol`), and from then on it
//  connects with that. So removing one phone revokes only its credential, and Forget All Phones
//  drops every credential and makes a new code. Both kinds are 32 random bytes and give a token
//  and a key the same way (`RemotePairing`), so the loader does not care which one it holds.
//
//  The code is one-time (owner, 2026-11-08): the enrolment that uses it replaces it, and the last
//  few used codes are remembered (in memory) so a phone holding one, a photo of an old QR code,
//  is told the code was used rather than that the TV forgot it.
//

import Foundation

public struct RemoteKeys: Sendable {
    /// The most phones paired at once. Another one is refused until one is removed.
    public static let maxPhones = 8
    /// The longest phone name kept, in characters.
    public static let maxNameLength = 40
    /// How many used codes are remembered.
    public static let maxUsedCodes = 8

    /// The code's secret: it enrols a phone and does nothing else.
    public private(set) var code: RemotePairing
    /// Each enrolled phone's credential, by its id.
    public private(set) var phones: [String: RemotePairing]
    /// Codes a phone enrolled with, newest last; they open nothing.
    public private(set) var usedCodes: [RemotePairing]

    public init(code: RemotePairing, phones: [String: RemotePairing] = [:], usedCodes: [RemotePairing] = []) {
        self.code = code
        self.phones = phones
        self.usedCodes = Array(usedCodes.suffix(Self.maxUsedCodes))
    }

    /// Who a session's token belongs to.
    public enum Holder: Sendable, Equatable {
        /// The code's secret: the session may only enrol.
        case code
        case phone(String)
        /// A code a phone already enrolled with: the session is refused, saying so.
        case usedCode
    }

    /// The holder of `token`, compared in constant time with every token there is, so the time
    /// taken does not tell which one matched.
    public func holder(of token: String) -> Holder? {
        let sent = Array(token.utf8)
        var found: Holder?
        for used in usedCodes where SecretBox.equalInConstantTime(sent, Array(used.token.utf8)) { found = .usedCode }
        if SecretBox.equalInConstantTime(sent, Array(code.token.utf8)) { found = .code }
        for (id, phone) in phones.sorted(by: { $0.key < $1.key })
        where SecretBox.equalInConstantTime(sent, Array(phone.token.utf8)) {
            found = .phone(id)
        }
        return found
    }

    /// The key that seals a holder's WebSocket messages.
    public func pairing(for holder: Holder) -> RemotePairing? {
        switch holder {
        case .code: code
        case .phone(let id): phones[id]
        case .usedCode: nil
        }
    }

    /// A new phone with a random id and credential, and a new code in place of the one it used,
    /// which is remembered as used; nil when `maxPhones` are paired (the code stays).
    public mutating func enrol() -> (id: String, credential: RemotePairing, newCode: RemotePairing)? {
        guard phones.count < Self.maxPhones else { return nil }
        var id: String
        repeat { id = Base64URL.encode(RemoteChannel.randomBytes(9)) } while phones[id] != nil
        let credential = RemotePairing.generate()
        phones[id] = credential
        usedCodes = Array((usedCodes + [code]).suffix(Self.maxUsedCodes))
        code = RemotePairing.generate()
        return (id, credential, code)
    }

    /// Revokes one phone.
    public mutating func remove(_ id: String) {
        phones[id] = nil
    }

    /// A new code: the old one no longer enrols. Enrolled phones keep their credentials.
    public mutating func replaceCode(with code: RemotePairing) {
        self.code = code
    }

    /// What a phone calls itself (`enrol`'s `name`): control characters read as spaces, spaces
    /// folded, at most `maxNameLength` characters; empty when nothing is left.
    public static func name(_ sent: Any?) -> String {
        guard let text = sent as? String else { return "" }
        let scalars = text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : $0 }
        let words = String(String.UnicodeScalarView(scalars)).split(whereSeparator: \.isWhitespace)
        return String(words.joined(separator: " ").prefix(maxNameLength))
    }
}

/// Which transport a phone came over: the secure one (WebTransport, pinned) or the home one (the
/// TV's own page and its WebSocket).
public enum RemoteTransport: String, Sendable, Equatable, Codable {
    case secure
    case home
}
