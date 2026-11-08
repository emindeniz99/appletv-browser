//
//  PairedPhones.swift
//  BrowserCore
//
//  The phones paired with the phone remote, as Settings > Phone Remote lists them (docs/remote.md):
//  the name the phone sent, when it was paired and last seen, and the transport it used last. Each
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
    /// What the phone calls itself ("iPhone · Safari"); empty when it sent nothing.
    public var name: String
    /// Seconds since 1970.
    public var paired: Int
    public var seen: Int
    public var transport: Transport

    public init(id: String, name: String, paired: Date, seen: Date? = nil, transport: Transport) {
        self.id = id
        self.name = name
        self.paired = Int(paired.timeIntervalSince1970)
        self.seen = Int((seen ?? paired).timeIntervalSince1970)
        self.transport = transport
    }

    public var pairedDate: Date { Date(timeIntervalSince1970: TimeInterval(paired)) }
    public var seenDate: Date { Date(timeIntervalSince1970: TimeInterval(seen)) }

    private enum CodingKeys: String, CodingKey {
        case id = "i"
        case name = "n"
        case paired = "p"
        case seen = "s"
        case transport = "t"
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

    /// The phone opened or closed a session over `transport` at `date`.
    public mutating func seen(_ id: String, at date: Date, over transport: PairedPhone.Transport) {
        guard let index = phones.firstIndex(where: { $0.id == id }) else { return }
        phones[index].seen = Int(date.timeIntervalSince1970)
        phones[index].transport = transport
    }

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
