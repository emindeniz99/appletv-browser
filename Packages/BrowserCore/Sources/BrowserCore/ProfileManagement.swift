//
//  ProfileManagement.swift
//  BrowserCore
//
//  Who may create, edit, delete and copy profiles from the phone (docs/remote.md, Profiles on the
//  phone). The TV's own Profiles screens need no gate: the Siri Remote is in the room with the
//  open profile. A phone is not a profile's owner (owner, 2026-11-08), so every action on a
//  profile with a PIN first needs that profile's PIN, typed on the phone's own pad and checked on
//  the TV with the same attempt count and waits as the TV's pad. The right PIN lets that one
//  phone session act on that one profile for a few minutes (`ProfileGrants`): a copy from a
//  profile with a PIN into another with a PIN asks for both.
//
//  Guest manages nothing, and nothing manages Guest. A PIN, Ask at Launch and Lock After are set
//  on the TV only, as Settings on the phone decided; nothing here touches them.
//

import Foundation

/// The profiles one phone session has typed the PIN of, each for `lifetime` seconds.
public struct ProfileGrants: Sendable, Equatable {
    /// How long a right PIN lets the session act on its profile.
    public static let lifetime: Double = 300

    /// Session, then profile id, then the time (system uptime) the grant ends.
    private var grants: [Int: [String: Double]] = [:]

    public init() {}

    public func has(_ client: Int, _ id: String, now: Double) -> Bool {
        (grants[client]?[id]).map { now < $0 } ?? false
    }

    /// The right PIN of `id`, typed on session `client`'s pad.
    public mutating func grant(_ client: Int, _ id: String, now: Double) {
        grants[client, default: [:]][id] = now + Self.lifetime
    }

    /// The session closed.
    public mutating func forget(client: Int) { grants[client] = nil }

    /// The profile's PIN changed or went, or the profile did: every session must type it again.
    public mutating func forget(profile id: String) {
        for client in grants.keys { grants[client]?[id] = nil }
    }

    /// A switch to a profile with a PIN, Lock After or the TV's sleep: the sessions lock again,
    /// and so do their grants.
    public mutating func removeAll() { grants = [:] }

    public var isEmpty: Bool { grants.values.allSatisfy(\.isEmpty) }
}

public enum ProfileManagement {
    /// What a phone asks to do.
    public enum Action: Sendable, Equatable {
        case add
        /// A new name, symbol or colour for the profile.
        case edit(String)
        case delete(String)
        /// Sections of `from` written into `to`, or what that would do (`preview`).
        case copy(from: String, to: String)
    }

    /// Why the TV refuses an action; each is a notice code the panel has a sentence for.
    public enum Refusal: String, Sendable, CaseIterable {
        /// Guest is active, or the action names Guest.
        case guest = "guest-profiles"
        /// The id names no profile.
        case gone = "profile-gone"
        /// The default profile is never deleted (Reset Everything covers it).
        case isDefault = "profile-default"
        /// A copy from a profile into itself.
        case same = "copy-same"
        /// `ProfileList.maxOthers` profiles besides the default one.
        case full = "profiles-full"
    }

    public enum Decision: Sendable, Equatable {
        case allowed
        /// The profile's PIN first, on this session's pad.
        case needsPIN(String)
        case refused(Refusal)
    }

    /// Whether session `client` may do `action` now. Refusals come first and depend only on what
    /// the phone already sees (the ids and names in its state); the PINs come last, in the
    /// action's order (a copy's source before its target), so the phone learns that a profile has
    /// a PIN only by acting on it, as it does by switching to it.
    public static func decide(
        _ action: Action, list: ProfileList, activeID: String, client: Int, grants: ProfileGrants, now: Double
    ) -> Decision {
        if activeID == Profile.guestID { return .refused(.guest) }
        let ids: [String]
        switch action {
        case .add:
            return list.canAdd ? .allowed : .refused(.full)
        case .edit(let id):
            ids = [id]
        case .delete(let id):
            if id == Profile.defaultID { return .refused(.isDefault) }
            ids = [id]
        case .copy(let from, let to):
            if from == to { return .refused(.same) }
            ids = [from, to]
        }
        if ids.contains(Profile.guestID) { return .refused(.guest) }
        let profiles = ids.compactMap(list.profile)
        guard profiles.count == ids.count else { return .refused(.gone) }
        if let locked = profiles.first(where: { $0.hasPIN && !grants.has(client, $0.id, now: now) }) {
            return .needsPIN(locked.id)
        }
        return .allowed
    }

    /// A profile's place for the diagnostics log, never its name: "profile 3".
    public static func logName(_ id: String, in list: ProfileList) -> String {
        "profile \(list.number(of: id) ?? 0)"
    }
}
