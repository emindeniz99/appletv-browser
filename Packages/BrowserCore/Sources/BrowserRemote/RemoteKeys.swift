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
//  is told the code was used rather than that the TV forgot it. A code also changes every minute
//  on screen (`CodeSchedule`); the one a rotation replaced still enrols for a short grace
//  (`graceCode`), for a camera that was reading it as it changed. The code to type instead
//  (`ShortCode`) is made from a secret of its own (`typedCode`), with its own longer schedule and
//  grace (`typedGraceCode`, C59), so someone typing it on a phone for the first time is not
//  overtaken by the QR code's minute; it is one-time too, and a phone that pairs with it waits for
//  the TV's approval (`RemoteServer.approve`). A paired phone can also ask for a transfer secret (`issueTransfer`):
//  one-time, ten minutes, for the Home Screen copy of its page to pair as a phone of its own.
//  Each phone also keeps the mark of the browser it pairs from (`BrowserMark`), so a browser that
//  lost its storage and pairs again replaces its old entry (`RemoteServer`).
//

import Foundation

public struct RemoteKeys: Sendable {
    /// The most phones paired at once. Another one is refused until one is removed.
    public static let maxPhones = 8
    /// The longest phone name kept, in characters.
    public static let maxNameLength = 40
    /// How many used codes are remembered.
    public static let maxUsedCodes = 8
    /// How long a transfer secret pairs a Home Screen copy, in seconds.
    public static let transferLifetime: Double = 600
    /// The most transfer secrets open at once: one per phone, and a paired page asks for one as
    /// soon as it runs, so its Add to Home Screen button can act within the tap.
    public static let maxTransfers = maxPhones

    /// The code's secret: it enrols a phone and does nothing else.
    public private(set) var code: RemotePairing
    /// The typed code's secret: the TV shows `ShortCode.of` it, and only that short code enrols.
    public private(set) var typedCode: RemotePairing
    /// The typed code the last typed rotation replaced: it still enrols until `typedGraceUntil`.
    public private(set) var typedGraceCode: RemotePairing?
    /// The end of `typedGraceCode`'s grace, on the caller's clock.
    public private(set) var typedGraceUntil: Double = 0
    /// Each enrolled phone's credential, by its id.
    public private(set) var phones: [String: RemotePairing]
    /// Codes a phone enrolled with, newest last; they open nothing.
    public private(set) var usedCodes: [RemotePairing]
    /// The code the last rotation replaced: it still enrols one phone until `graceUntil`.
    public private(set) var graceCode: RemotePairing?
    /// The end of `graceCode`'s grace, on the caller's clock.
    public private(set) var graceUntil: Double = 0
    /// Open transfer secrets, by id: each pairs one Home Screen copy until it expires.
    public private(set) var transfers: [String: Transfer] = [:]
    /// The browser each phone enrolled or last connected from, as `BrowserMark.digest`, by phone id.
    /// At most one phone has a given mark.
    public private(set) var marks: [String: String]

    public struct Transfer: Sendable, Equatable {
        public let secret: RemotePairing
        /// When it expires, on the caller's clock.
        public let until: Double
        /// The phone that asked for it; removing that phone drops it.
        public let phone: String
    }

    public init(
        code: RemotePairing, typedCode: RemotePairing = .generate(), phones: [String: RemotePairing] = [:],
        usedCodes: [RemotePairing] = [], marks: [String: String] = [:]
    ) {
        self.code = code
        self.typedCode = typedCode
        self.phones = phones
        self.usedCodes = Array(usedCodes.suffix(Self.maxUsedCodes))
        self.marks = [:]
        for (id, mark) in marks.sorted(by: { $0.key < $1.key }) where phones[id] != nil { setMark(mark, for: id) }
    }

    /// Who a session's token belongs to.
    public enum Holder: Sendable, Equatable {
        /// The code's secret: the session may only enrol.
        case code
        /// The code a rotation just replaced, within its grace: the same as `code`.
        case graceCode
        /// The typed code on screen, typed: the session may only enrol, and waits for the TV.
        case typedCode
        /// The typed code a typed rotation replaced, within its grace: the same as `typedCode`.
        case typedGraceCode
        case phone(String)
        /// A code a phone already enrolled with: the session is refused, saying so.
        case usedCode
        /// A transfer secret: the session may only enrol, as a new phone.
        case transfer(String)
        /// Never a token's: a session that used a typed code and waits for the TV's approval.
        case pending(String)
    }

    /// Whose token it is, the secret it comes from, and whether that is a typed short code.
    public struct Match: Sendable, Equatable {
        public let holder: Holder
        /// What seals the session's WebSocket messages; nil for a used code.
        public let pairing: RemotePairing?
        public let isShort: Bool
    }

    /// The match for `token`, compared in constant time with every token there is (each code's
    /// and its short code's too), so the time taken does not tell which one matched.
    public func match(_ token: String) -> Match? {
        let sent = Array(token.utf8)
        var found: Match?
        func check(_ pairing: RemotePairing, _ holder: Holder, short: Bool) {
            if SecretBox.equalInConstantTime(sent, Array(pairing.token.utf8)) {
                found = Match(holder: holder, pairing: holder == .usedCode ? nil : pairing, isShort: short)
            }
        }
        func checkCode(_ code: RemotePairing, _ holder: Holder) {
            check(code, holder, short: false)
            check(ShortCode.pairing(ShortCode.of(code)), holder, short: true)
        }
        for used in usedCodes { checkCode(used, .usedCode) }
        if let graceCode { check(graceCode, .graceCode, short: false) }
        check(code, .code, short: false)
        if let typedGraceCode { check(ShortCode.pairing(ShortCode.of(typedGraceCode)), .typedGraceCode, short: true) }
        check(ShortCode.pairing(ShortCode.of(typedCode)), .typedCode, short: true)
        for (id, transfer) in transfers.sorted(by: { $0.key < $1.key }) {
            check(transfer.secret, .transfer(id), short: false)
        }
        for (id, phone) in phones.sorted(by: { $0.key < $1.key }) { check(phone, .phone(id), short: false) }
        return found
    }

    /// The holder of `token` (`match`).
    public func holder(of token: String) -> Holder? { match(token)?.holder }

    /// The key that seals a holder's WebSocket messages: for a typed code's holder, the short code's.
    public func pairing(for holder: Holder) -> RemotePairing? {
        switch holder {
        case .code: code
        case .graceCode: graceCode
        case .typedCode: ShortCode.pairing(ShortCode.of(typedCode))
        case .typedGraceCode: typedGraceCode.map { ShortCode.pairing(ShortCode.of($0)) }
        case .phone(let id): phones[id]
        case .transfer(let id): transfers[id]?.secret
        case .usedCode, .pending: nil
        }
    }

    /// A new phone with a random id and credential, enrolled with the code `holder` names, which is
    /// used up (`consume`). Nil when `maxPhones` are paired, or `holder` is not a code that enrols
    /// (the codes stay).
    public mutating func enrol(with holder: Holder = .code)
        -> (id: String, credential: RemotePairing, used: RemotePairing, code: RemotePairing)?
    {
        guard phones.count < Self.maxPhones, let (used, code) = consume(holder), let (id, credential) = addPhone()
        else { return nil }
        return (id, credential, used, code)
    }

    /// Uses up the code `holder` names and remembers it as used: the code on screen (QR or typed) is
    /// replaced by a new one, a grace code or a transfer secret just ends. Returns the used secret
    /// and the code of that kind on screen afterwards; nil when `holder` is not a code that enrols.
    public mutating func consume(_ holder: Holder) -> (used: RemotePairing, code: RemotePairing)? {
        let used: RemotePairing
        switch holder {
        case .code:
            used = code
            code = RemotePairing.generate()
        case .graceCode:
            guard let graceCode else { return nil }
            used = graceCode
            self.graceCode = nil
        case .typedCode:
            used = typedCode
            typedCode = RemotePairing.generate()
            usedCodes = Array((usedCodes + [used]).suffix(Self.maxUsedCodes))
            return (used, typedCode)
        case .typedGraceCode:
            guard let typedGraceCode else { return nil }
            used = typedGraceCode
            self.typedGraceCode = nil
            usedCodes = Array((usedCodes + [used]).suffix(Self.maxUsedCodes))
            return (used, typedCode)
        case .transfer(let id):
            guard let transfer = transfers.removeValue(forKey: id) else { return nil }
            used = transfer.secret
        case .phone, .usedCode, .pending:
            return nil
        }
        usedCodes = Array((usedCodes + [used]).suffix(Self.maxUsedCodes))
        return (used, code)
    }

    /// A new phone with a random id and credential, from the browser `mark` names when the session
    /// carried one; nil when `maxPhones` are paired.
    public mutating func addPhone(mark: String? = nil) -> (id: String, credential: RemotePairing)? {
        guard phones.count < Self.maxPhones else { return nil }
        var id: String
        repeat { id = Base64URL.encode(RemoteChannel.randomBytes(9)) } while phones[id] != nil
        let credential = RemotePairing.generate()
        phones[id] = credential
        if let mark { setMark(mark, for: id) }
        return (id, credential)
    }

    /// The phone that enrolled or last connected from the browser `mark` names.
    public func phone(marked mark: String) -> String? {
        marks.first { $0.value == mark }?.key
    }

    /// Phone `id` connects from the browser `mark` names: the mark moves to it from any other phone,
    /// since one browser holds one pairing per TV page. False when nothing changed.
    @discardableResult
    public mutating func setMark(_ mark: String, for id: String) -> Bool {
        guard phones[id] != nil, marks[id] != mark else { return false }
        marks = marks.filter { $0.value != mark }
        marks[id] = mark
        return true
    }

    /// A transfer secret for `phone`'s Home Screen copy, valid until `until`. It replaces one the
    /// same phone asked for before; nil past `maxTransfers` or for a phone that is not paired.
    public mutating func issueTransfer(for phone: String, until: Double) -> (id: String, secret: RemotePairing)? {
        guard phones[phone] != nil else { return nil }
        transfers = transfers.filter { $0.value.phone != phone }
        guard transfers.count < Self.maxTransfers else { return nil }
        let id = Base64URL.encode(RemoteChannel.randomBytes(9))
        let secret = RemotePairing.generate()
        transfers[id] = Transfer(secret: secret, until: until, phone: phone)
        return (id, secret)
    }

    /// Drops the transfer secrets that expired by `now`; true when any did.
    public mutating func endTransfers(at now: Double) -> Bool {
        let open = transfers.filter { $0.value.until > now }
        defer { transfers = open }
        return open.count != transfers.count
    }

    /// The rotation on screen: `newCode` replaces the code, which still enrols until `until`.
    public mutating func rotate(to newCode: RemotePairing, graceUntil until: Double) {
        graceCode = code
        graceUntil = until
        code = newCode
    }

    /// The typed code's rotation on screen: `newCode` replaces it, and the old one still enrols
    /// until `until`.
    public mutating func rotateTyped(to newCode: RemotePairing, graceUntil until: Double) {
        typedGraceCode = typedCode
        typedGraceUntil = until
        typedCode = newCode
    }

    /// Ends the grace of each grace code (QR and typed) once `now` has reached it; true when one
    /// ended now.
    public mutating func endGrace(at now: Double) -> Bool {
        var ended = false
        if graceCode != nil, now >= graceUntil {
            graceCode = nil
            ended = true
        }
        if typedGraceCode != nil, now >= typedGraceUntil {
            typedGraceCode = nil
            ended = true
        }
        return ended
    }

    /// Revokes one phone, and any transfer secret it asked for.
    public mutating func remove(_ id: String) {
        phones[id] = nil
        marks[id] = nil
        transfers = transfers.filter { $0.value.phone != id }
    }

    /// A new QR code: the old one no longer enrols, nor does its grace code. Enrolled phones keep
    /// their credentials.
    public mutating func replaceCode(with code: RemotePairing) {
        self.code = code
        graceCode = nil
    }

    /// A new typed code: the old one no longer enrols, nor does its grace code.
    public mutating func replaceTypedCode(with code: RemotePairing) {
        typedCode = code
        typedGraceCode = nil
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

/// What a phone tells about itself when it enrols, and the address the TV saw it at, for Settings'
/// list of paired phones (docs/remote.md, Paired phones). All of it is short text, cleaned like the
/// name; the address is kept only when it is a private IPv4 address of the home network.
public struct PhoneDetails: Sendable, Equatable {
    /// The most characters kept of the system and browser names.
    public static let maxDetailLength = 24

    public var name: String
    /// "iOS 27.2", "Android 15", from the user agent; empty when the phone sent none.
    public var os: String
    /// "Safari", "Chrome"; empty when the phone sent none.
    public var browser: String
    /// The Home Screen copy of the page, not a browser tab.
    public var homeScreen: Bool
    public var address: String?
    /// The browser it enrolled from (`BrowserMark.digest`), when its session carried the cookie;
    /// set by the server, never by the phone's message.
    public var mark: String?

    public init(
        name: String, os: String = "", browser: String = "", homeScreen: Bool = false, address: String? = nil,
        mark: String? = nil
    ) {
        self.name = name
        self.os = os
        self.browser = browser
        self.homeScreen = homeScreen
        self.address = address
        self.mark = mark
    }

    /// From an `enrol` message and the address the session came from.
    public init(_ object: [String: Any], address: String?) {
        self.init(
            name: RemoteKeys.name(object["name"]), os: Self.detail(object["os"]),
            browser: Self.detail(object["browser"]), homeScreen: object["home"] as? Bool ?? false,
            address: address.flatMap(Self.lanAddress))
    }

    /// A system or browser name: letters, digits, spaces, dots and dashes only (what a user agent
    /// gives), at most `maxDetailLength`, so a record stays small whatever a phone sends.
    static func detail(_ sent: Any?) -> String {
        guard let text = sent as? String else { return "" }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " .-"))
        let kept = text.unicodeScalars.filter { $0.isASCII && allowed.contains($0) }
        let words = String(String.UnicodeScalarView(kept)).split(separator: " ")
        return String(words.joined(separator: " ").prefix(maxDetailLength))
    }

    /// `address` when it is a private IPv4 address (10/8, 172.16/12, 192.168/16, 169.254/16):
    /// the home network's. Anything else is not kept.
    public static func lanAddress(_ address: String) -> String? {
        let parts = address.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard parts.count == 4, address.split(separator: ".").count == 4 else { return nil }
        switch (parts[0], parts[1]) {
        case (10, _), (192, 168), (169, 254): return address
        case (172, 16...31): return address
        default: return nil
        }
    }
}
