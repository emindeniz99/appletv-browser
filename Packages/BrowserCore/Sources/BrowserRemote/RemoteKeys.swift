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

import Foundation

public struct RemoteKeys: Sendable {
    /// The most phones paired at once. Another one is refused until one is removed.
    public static let maxPhones = 8
    /// The longest phone name kept, in characters.
    public static let maxNameLength = 40

    /// The code's secret: it enrols a phone and does nothing else.
    public private(set) var code: RemotePairing
    /// Each enrolled phone's credential, by its id.
    public private(set) var phones: [String: RemotePairing]

    public init(code: RemotePairing, phones: [String: RemotePairing] = [:]) {
        self.code = code
        self.phones = phones
    }

    /// Who a session's token belongs to.
    public enum Holder: Sendable, Equatable {
        /// The code's secret: the session may only enrol.
        case code
        case phone(String)
    }

    /// The holder of `token`, compared in constant time with every token there is, so the time
    /// taken does not tell which one matched.
    public func holder(of token: String) -> Holder? {
        let sent = Array(token.utf8)
        var found: Holder?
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
        }
    }

    /// A new phone with a random id and credential; nil when `maxPhones` are paired.
    public mutating func enrol() -> (id: String, credential: RemotePairing)? {
        guard phones.count < Self.maxPhones else { return nil }
        var id: String
        repeat { id = Base64URL.encode(RemoteChannel.randomBytes(9)) } while phones[id] != nil
        let credential = RemotePairing.generate()
        phones[id] = credential
        return (id, credential)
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
