//
//  ProfilePIN.swift
//  Browser
//
//  A profile's PIN or pattern in the Keychain (docs/design/profiles.md, The PIN, The pattern):
//  one generic password per profile, service `<bundle id>.profile-pin`, account the profile's id
//  ("default" for the default profile), after first unlock and this device only. The item holds
//  the verifier, whether it is a PIN or a pattern and its length, and the count of wrong tries
//  (`PINRecord` in BrowserCore), never the PIN or the steps, and the count is written
//  at every wrong PIN, so killing the app does not reset the wait. It also holds the last moment
//  the profile was open and unlocked, so a launch within Lock After opens it without the PIN
//  (`ProfileRelaunch`). Guest never has a PIN.
//
//  Nothing here logs: not the digits, not whether a check was right.
//

import BrowserCore
import Foundation
import Security

@MainActor
enum ProfilePIN {
    typealias Check = PINOutcome

    private static var service: String { ProfilePaths.pinService(bundleID: ProfileStorage.bundleID) }

    /// Whether profile `id` has a PIN item in the Keychain.
    static func hasPIN(_ id: String) -> Bool {
        guard id != Profile.guestID else { return false }
        var query = match(id)
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess
    }

    /// What locks a profile: a PIN, or a pattern of 4 to 6 steps.
    struct Lock: Hashable {
        var kind: LockKind
        var length: Int

        static let pin = Lock(kind: .pin, length: PINVerifier.length)
        static func pattern(_ length: Int) -> Lock { Lock(kind: .pattern, length: length) }
    }

    /// The lock of profile `id`, nil when it has none that reads.
    static func lock(of id: String) -> Lock? {
        guard id != Profile.guestID, let record = read(id) else { return nil }
        return Lock(kind: record.kind, length: record.length)
    }

    /// Sets (or replaces) the PIN of profile `id` and marks the profile as locked. False when the
    /// PIN is not four digits, `id` is Guest, or the Keychain refused.
    static func set(_ pin: String, for id: String) -> Bool { set(pin, kind: .pin, for: id) }

    /// Sets (or replaces) the lock of profile `id`, a PIN or a pattern (`UDLR` letters), and marks
    /// the profile as locked. False when `secret` is not one `kind` can be, `id` is Guest, or the
    /// Keychain refused.
    static func set(_ secret: String, kind: LockKind, for id: String) -> Bool {
        guard let record = PINRecord.make(secret: secret, kind: kind) else { return false }
        return set(record, for: id)
    }

    /// Writes `record` as the lock of profile `id` and marks the profile as locked: also the lock
    /// Add Profile made before the profile had an id (`NewProfileLock`). False when `id` is Guest
    /// or the Keychain refused.
    static func set(_ record: PINRecord, for id: String) -> Bool {
        guard id != Profile.guestID, write(record, for: id) else { return false }
        Profiles.shared.setHasPIN(true, for: id)
        return true
    }

    /// Removes the PIN of profile `id`.
    static func remove(for id: String) {
        SecItemDelete(match(id) as CFDictionary)
        Profiles.shared.setHasPIN(false, for: id)
    }

    /// Checks `pin` for profile `id` and writes the count back. A profile with no readable PIN
    /// item fails closed: wrong, and nothing counted. Deleting the profile is the way past it,
    /// as for a forgotten PIN.
    static func check(_ pin: String, for id: String, now: UnlockStamp = .now()) -> Check {
        guard id != Profile.guestID, var record = read(id) else { return .wrong(wait: nil) }
        let before = record
        let outcome = record.check(pin, now: now, scale: TestMode.timeScale)
        if outcome == .right, openedByArgument == id { openedByArgument = nil }
        if record != before { _ = write(record, for: id) }
        return outcome
    }

    /// Seconds before profile `id`'s pad takes digits again, nil when it does now. A wait the
    /// device's clock cannot time (after a restart) starts again here and is written back.
    static func waitRemaining(for id: String, now: UnlockStamp = .now()) -> TimeInterval? {
        guard id != Profile.guestID, var record = read(id) else { return nil }
        if record.restartUntimedWait(now: now) { _ = write(record, for: id) }
        let remaining = record.remaining(now: now, scale: TestMode.timeScale)
        return remaining > 0 ? remaining : nil
    }

    // MARK: Unlocked within Lock After

    /// The profile this launch's `-WBProfile` opened without asking, until its PIN is typed right. The
    /// argument ends with the launch and so must what it unlocked: written down, it opened the profile
    /// for whoever came next (docs/bugs/2027-01-02-test-launch-leaves-a-profile-unlocked.md). Only the
    /// scene sets it, as it opens that profile; every note goes through `markUnlocked`.
    static var openedByArgument: String?

    /// Notes that profile `id` is open and unlocked now: its PIN was right, or the app leaves the
    /// front with it unlocked. A launch within Lock After opens it without the PIN
    /// (`ProfileRelaunch`). Nothing for a profile without a PIN item.
    /// Nothing either for one that only a launch argument opened (`openedByArgument`).
    static func markUnlocked(_ id: String) {
        guard id != Profile.guestID, id != openedByArgument, var record = read(id) else { return }
        record.unlocked = UnlockStamp.now()
        _ = write(record, for: id)
    }

    /// Forgets the last unlock: the profile locked, or it was left for another one.
    static func clearUnlocked(_ id: String) {
        guard id != Profile.guestID, var record = read(id), record.unlocked != nil else { return }
        record.unlocked = nil
        _ = write(record, for: id)
    }

    /// Why a launch now asks for profile `id`'s PIN, nil when its last unlock still holds.
    static func relaunchReason(_ id: String, lockAfter: LockAfter) -> ProfileRelaunch.Reason? {
        ProfileRelaunch.reason(
            stamp: id == Profile.guestID ? nil : read(id)?.unlocked, now: UnlockStamp.now(), lockAfter: lockAfter,
            scale: TestMode.timeScale, testLimit: TestMode.profileLockSeconds)
    }

    // MARK: Keychain

    private static func match(_ id: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: id,
        ]
    }

    private static func read(_ id: String) -> PINRecord? {
        var query = match(id)
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return PINRecord.decoded(result as? Data)
    }

    /// Updates the item in place, so no moment exists in which the profile has no PIN item (a
    /// delete followed by an add would leave one, and a kill there would unlock the profile).
    private static func write(_ record: PINRecord, for id: String) -> Bool {
        guard let data = record.encoded() else { return false }
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(match(id) as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = match(id)
        add.merge(update) { $1 }
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}
