//
//  PairedPhones.swift
//  BrowserCore
//
//  The phones paired with the phone remote, as Settings > Phone Remote lists them (docs/remote.md):
//  the name (the phone's, or one given on the TV), its system and browser as its user agent says,
//  whether it is the Home Screen copy of the page, the home-network address it was last seen at,
//  when it was paired and last seen, the transport it used last, and until when its shared links
//  open without the TV asking (Accept for a Day, docs/design/open-on-tv.md), and a digest of the
//  browser it pairs from (`BrowserMark`), so that browser pairing again replaces it. Each
//  phone's credential is in the Keychain, not here; this list lives in UserDefaults within
//  `DefaultsBudget.pairedPhones`, with one-letter keys and whole seconds. Nothing in it names a
//  site or the phone's owner.
//

import Foundation

public struct PairedPhone: Codable, Sendable, Equatable, Identifiable {
    public enum Transport: String, Codable, Sendable {
        /// WebTransport from the public page, pinned to the TV's certificate.
        case secure
        /// The TV's own page and its WebSocket.
        case home
    }

    /// The server's id for the phone (`RemoteKeys`), never shown.
    public var id: String
    /// What the phone calls itself ("iPhone · Safari"), or the name given on the TV; empty when
    /// it sent nothing.
    public var name: String
    /// "iOS 27.2", from the user agent; nil when unknown.
    public var os: String?
    /// "Safari"; nil when unknown.
    public var browser: String?
    /// The Home Screen copy of the page; nil means a browser tab.
    public var homeScreen: Bool?
    /// The private IPv4 address it was last seen at; never another kind.
    public var address: String?
    /// Seconds since 1970.
    public var paired: Int
    public var seen: Int
    public var transport: Transport
    /// Seconds since 1970 until which this phone's shared links open without the TV asking
    /// (Accept for a Day); nil when it asks.
    public var sharesUntil: Int?
    /// The browser it paired or last connected from (BrowserRemote's `BrowserMark.digest`, 22
    /// characters); nil when its sessions carried no mark. Never shown.
    public var mark: String?

    public init(
        id: String, name: String, paired: Date, seen: Date? = nil, transport: Transport, os: String? = nil,
        browser: String? = nil, homeScreen: Bool = false, address: String? = nil, mark: String? = nil
    ) {
        self.id = id
        self.name = name
        self.os = os.flatMap { $0.isEmpty ? nil : $0 }
        self.browser = browser.flatMap { $0.isEmpty ? nil : $0 }
        self.homeScreen = homeScreen ? true : nil
        self.address = address
        self.paired = Int(paired.timeIntervalSince1970)
        self.seen = Int((seen ?? paired).timeIntervalSince1970)
        self.transport = transport
        self.mark = mark
    }

    public var pairedDate: Date { Date(timeIntervalSince1970: TimeInterval(paired)) }
    public var seenDate: Date { Date(timeIntervalSince1970: TimeInterval(seen)) }
    /// Until when its shared links open without asking, if that is still ahead of `date`.
    public func sharesWithoutAsking(at date: Date) -> Date? {
        sharesUntil.map { Date(timeIntervalSince1970: TimeInterval($0)) }.flatMap { $0 > date ? $0 : nil }
    }

    private enum CodingKeys: String, CodingKey {
        case id = "i"
        case name = "n"
        case paired = "p"
        case seen = "s"
        case transport = "t"
        case os = "o"
        case browser = "b"
        case homeScreen = "h"
        case address = "a"
        case sharesUntil = "u"
        case mark = "m"
    }
}

public struct PairedPhoneList: Sendable, Equatable {
    /// Newest paired first.
    public private(set) var phones: [PairedPhone]

    public init(_ phones: [PairedPhone] = []) {
        self.phones = DefaultsBudget.trimmed(phones, to: DefaultsBudget.pairedPhones)
    }

    /// A newly paired phone, first.
    public mutating func add(_ phone: PairedPhone) {
        self.phones = DefaultsBudget.trimmed(
            [phone] + phones.filter { $0.id != phone.id }, to: DefaultsBudget.pairedPhones)
    }

    /// A newly paired phone, first, in place of `old`: it paired from the browser `old` had paired
    /// from, which lost its storage. `old` goes before the list is trimmed, so a full list keeps
    /// every other phone, and the new one keeps the name `old` had, which may be one given on the TV.
    public mutating func add(_ phone: PairedPhone, replacing old: String) {
        var phone = phone
        if let previous = phones.first(where: { $0.id == old }), !previous.name.isEmpty {
            phone.name = previous.name
        }
        phones.removeAll { $0.id == old }
        add(phone)
    }

    /// Phone `id` connected from the browser `mark` names; no other phone keeps that mark.
    public mutating func setMark(_ mark: String, for id: String) {
        guard phones.contains(where: { $0.id == id }) else { return }
        for index in phones.indices {
            if phones[index].id == id {
                phones[index].mark = mark
            } else if phones[index].mark == mark {
                phones[index].mark = nil
            }
        }
    }

    /// Each phone's mark, by id, for the server's keys (`RemoteKeys.marks`).
    public var marks: [String: String] {
        Dictionary(
            phones.compactMap { phone in phone.mark.map { (phone.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    /// The phone opened or closed a session over `transport` at `date`, from `address` when the TV
    /// knows it (a private IPv4 address).
    public mutating func seen(
        _ id: String, at date: Date, over transport: PairedPhone.Transport, from address: String? = nil
    ) {
        guard let index = phones.firstIndex(where: { $0.id == id }) else { return }
        phones[index].seen = Int(date.timeIntervalSince1970)
        phones[index].transport = transport
        if let address { phones[index].address = address }
    }

    /// A new name: the phone's own, or one given on the TV. At most `maxNameLength` characters; an
    /// empty one is ignored. False when the list would no longer fit its share.
    @discardableResult
    public mutating func rename(_ id: String, to name: String) -> Bool {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNameLength))
        guard !name.isEmpty, let index = phones.firstIndex(where: { $0.id == id }) else { return false }
        var renamed = phones
        renamed[index].name = name
        guard DefaultsBudget.fits(renamed, in: DefaultsBudget.pairedPhones) else { return false }
        phones = renamed
        return true
    }

    /// How long Accept for a Day lets a phone's shared links open without asking.
    public static let shareTrust: TimeInterval = 24 * 60 * 60

    /// Accept for a Day: phone `id`'s shared links open without asking until `shareTrust` after
    /// `date`. False when the phone is not listed or the list would no longer fit its share.
    @discardableResult
    public mutating func trustShares(_ id: String, from date: Date) -> Bool {
        guard let index = phones.firstIndex(where: { $0.id == id }) else { return false }
        var trusted = phones
        trusted[index].sharesUntil = Int(date.addingTimeInterval(Self.shareTrust).timeIntervalSince1970)
        guard DefaultsBudget.fits(trusted, in: DefaultsBudget.pairedPhones) else { return false }
        phones = trusted
        return true
    }

    /// Ask Again: phone `id`'s shared links ask again; with no id, every phone's.
    public mutating func askAgain(_ id: String? = nil) {
        for index in phones.indices where id == nil || phones[index].id == id {
            phones[index].sharesUntil = nil
        }
    }

    /// Whether phone `id`'s shared links open without asking at `date`.
    public func trustsShares(_ id: String, at date: Date) -> Bool {
        phones.first { $0.id == id }?.sharesWithoutAsking(at: date) != nil
    }

    /// The longest name kept, as the server keeps a phone's own (`RemoteKeys.maxNameLength`).
    public static let maxNameLength = 40

    public mutating func remove(_ id: String) {
        phones.removeAll { $0.id == id }
    }

    /// The list for the phones whose credentials the TV holds: a record without a credential is
    /// dropped, and a credential without a record (its record trimmed or lost) gets one with no
    /// name, paired `now`, so every phone that can connect is listed and can be removed.
    public func matching(_ ids: Set<String>, now: Date) -> PairedPhoneList {
        let kept = phones.filter { ids.contains($0.id) }
        let known = Set(kept.map(\.id))
        let missing = ids.subtracting(known).sorted().map {
            PairedPhone(id: $0, name: "", paired: now, transport: .home)
        }
        return PairedPhoneList(kept + missing)
    }

    public func encoded() -> Data {
        (try? JSONEncoder().encode(phones)) ?? Data("[]".utf8)
    }

    public static func decoded(_ data: Data?) -> PairedPhoneList {
        PairedPhoneList(data.flatMap { try? JSONDecoder().decode([PairedPhone].self, from: $0) } ?? [])
    }
}
