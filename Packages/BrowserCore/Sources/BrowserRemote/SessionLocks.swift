//
//  SessionLocks.swift
//  BrowserRemote
//
//  Each phone session's own lock while the TV's active profile has a PIN (docs/remote.md,
//  Profiles; owner, 2026-11-08): a paired phone is not the profile's owner, so every session to a
//  PIN profile starts locked. A locked session gets only the locked state (no page, tabs, titles
//  or favourites) and its PIN pad; every command but a PIN key and the keepalive answers `locked`.
//  The right PIN typed on that phone unlocks that session only. Switching to a profile with a
//  PIN, Lock After and the TV's sleep lock every session again; a profile without a PIN needs no
//  unlocking. One PIN (owner, 2026-12-17): while the TV has the active profile open with its PIN
//  typed in this run, on the TV or on a phone that opened it, every paired phone's session rides
//  on that and asks for nothing; when the TV locks, they are locked again (docs/remote.md,
//  Profiles, and its threat model). A phone that is trusted for a profile ("this phone unlocks
//  Emin", the design's option C) is a later step.
//

import Foundation

public struct SessionLocks: Sendable, Equatable {
    /// The active profile has a PIN.
    public private(set) var isRequired = false
    /// The TV has the active profile open with its PIN typed in this run (the app's
    /// `ProfileLockState.pinTyped`): every paired phone's session is open while it holds.
    public private(set) var tvUnlocked = false
    private var unlocked: Set<Int> = []
    /// The test phone of a launch with `-WBPhoneRemoteSessionUnlocked YES` (testing only): its
    /// sessions skip the lock, so checks that do not test it can drive a profile with a PIN.
    public var exemptPhone: String?

    public init() {}

    /// Whether session `client` of phone `phone` must enter the PIN before anything else. A
    /// session whose phone is not known (not a paired phone's) never rides on the TV's unlock.
    public func isLocked(_ client: Int, phone: String? = nil) -> Bool {
        guard isRequired, !unlocked.contains(client) else { return false }
        guard let phone else { return true }
        return phone != exemptPhone && !tvUnlocked
    }

    /// The active profile changed, its PIN did, or the TV locked or took its PIN: `required` when
    /// it has a PIN, `tvUnlocked` while the TV has it open with its PIN typed in this run, said
    /// again at every call. `relock` locks every session again (a switch, Lock After, the TV's
    /// sleep, a new PIN).
    public mutating func set(required: Bool, relock: Bool, tvUnlocked: Bool = false) {
        isRequired = required
        self.tvUnlocked = required && tvUnlocked
        if relock || !required { unlocked = [] }
    }

    /// The right PIN on that phone.
    public mutating func unlock(_ client: Int) {
        guard isRequired else { return }
        unlocked.insert(client)
    }

    /// The session closed; a new one from the same phone starts locked.
    public mutating func forget(_ client: Int) { unlocked.remove(client) }

    /// Whether `command` may still run for a session that is locked when the app gets to it: its
    /// own PIN key (what `gate` made of one) and the keepalive. A command that passed `gate`
    /// unlocked but reaches the app after the session locked again does not run.
    public static func runsWhileLocked(_ command: RemoteCommand) -> Bool {
        switch command {
        case .sessionPIN, .keepAlive: true
        default: false
        }
    }

    /// What a locked session's command becomes: a PIN key goes to that session's own pad
    /// (`sessionPIN`), the keepalive stays, anything else is refused.
    public static func gate(_ command: RemoteCommand) -> RemoteCommand? {
        switch command {
        case .pin(let key): .sessionPIN(key)
        case .keepAlive: .keepAlive
        default: nil
        }
    }
}

extension RemoteState {
    /// What a locked session sees: the active profile's name and picture, and its own PIN pad
    /// (a digit count), nothing of the profile's pages, tabs, favourites or screen, and no list
    /// of profiles to switch to.
    public static func sessionLocked(profile: Profile?, pin: PinPad) -> RemoteState {
        var state = RemoteState(
            page: nil, tabs: [], favorites: [], prompt: nil, media: nil, site: nil, screen: nil, profile: profile,
            profiles: [], pin: pin)
        state.phoneLocked = true
        return state
    }
}
