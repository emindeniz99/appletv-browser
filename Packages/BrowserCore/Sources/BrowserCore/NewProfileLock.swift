//
//  NewProfileLock.swift
//  BrowserCore
//
//  The lock chosen on Add Profile, before the profile exists (docs/design/profiles.md, The PIN;
//  candidate C62). The pad's two entries become a `PINRecord` at once, salted and hashed as the
//  Keychain item holds it, so the digits or steps are never kept. The record is written only once
//  the add has given the profile its id, in the same turn, so the profile is never listed without
//  its lock: iCloud never copies it, and a refused add leaves no lock for an id nobody has.
//

import Foundation

public struct NewProfileLock: Equatable, Sendable {
    /// The lock waiting for the profile; nil for none.
    public private(set) var record: PINRecord?

    public init() {}

    /// A PIN or a pattern, nil for none: Add Profile's rows follow it as Edit Profile's follow the
    /// profile's own lock.
    public var kind: LockKind? { record?.kind }

    /// Keeps `secret` as the new profile's lock, in place of one chosen before. False, keeping the
    /// one before, when `secret` is not one `kind` can be.
    public mutating func set(_ secret: String, kind: LockKind) -> Bool {
        guard let made = PINRecord.make(secret: secret, kind: kind) else { return false }
        record = made
        return true
    }

    /// No lock after all. Nothing was written, so nothing asks for the lock first.
    public mutating func remove() { record = nil }

    public enum AddOutcome: Equatable, Sendable {
        /// Added, with the lock when one was chosen.
        case added(Profile)
        /// Added, but the lock could not be written: the person must hear that the profile is open.
        case addedWithoutLock(Profile)
        case refused(ProfileList.AddProblem)
    }

    /// Adds the profile with `add`, then writes the lock for the id it got with `write`.
    public func add(
        _ add: () -> Result<Profile, ProfileList.AddProblem>, write: (PINRecord, String) -> Bool
    ) -> AddOutcome {
        switch add() {
        case .failure(let problem): return .refused(problem)
        case .success(let profile):
            guard let record else { return .added(profile) }
            return write(record, profile.id) ? .added(profile) : .addedWithoutLock(profile)
        }
    }
}
