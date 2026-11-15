//
//  PinEntryTypists.swift
//  BrowserCore
//
//  Who typed the entry on the TV's PIN pad, symbol by symbol (docs/remote.md, Profiles). A phone
//  that asked to switch to a profile with a PIN keeps its session unlocked after the switch only
//  when it typed every digit or step of the entry that was right itself. The TV's remote, or
//  another phone, typing any of it unlocks the switch on the TV and no phone session: a phone that
//  had sent four wrong digits used to ride on the right PIN typed at the TV, when the phone's
//  digits since its request were only counted (docs/bugs/2026-11-15-tv-pin-unlocks-asking-phone.md).
//

public struct PinEntryTypists: Equatable, Sendable {
    /// One symbol's typist: nil for the TV, else the phone session's id.
    private var typists: [Int?] = []

    public init() {}

    /// A symbol was added: by the TV (`nil`) or by phone session `session`.
    public mutating func typed(by session: Int?) { typists.append(session) }

    /// The last symbol was deleted.
    public mutating func deletedLast() {
        if !typists.isEmpty { typists.removeLast() }
    }

    /// The entry was checked (right or wrong) or cancelled: the next one starts empty.
    public mutating func clear() { typists = [] }

    /// The phone session that typed every symbol of the entry, if one did.
    public var phone: Int? {
        guard let first = typists.first, let session = first, typists.allSatisfy({ $0 == session }) else {
            return nil
        }
        return session
    }
}
