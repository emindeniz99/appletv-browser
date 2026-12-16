//
//  ProfilePINs.swift
//  BrowserCore
//
//  A profile's PIN (docs/design/profiles.md, The PIN): four digits, a lock against the family,
//  not encryption. The Keychain keeps a verifier, never the PIN: a random 16-byte salt and
//  PBKDF2-SHA256 with 100,000 rounds over the digits, with the count of wrong PINs and the time
//  of the last one on the device's clocks, so killing the app does not reset the wait and setting
//  the clock does not end it. The app reads and writes the
//  Keychain item (`ProfilePIN`); the rules are here.
//

import CommonCrypto
import Foundation

public enum PINVerifier {
    /// Digits in a PIN.
    public static let length = 4
    /// PBKDF2 rounds. Slow enough that the Keychain item is no shortcut past the pad, fast
    /// enough that the fourth digit answers at once on the TV.
    public static let rounds = 100_000
    public static let saltBytes = 16
    /// SHA-256's output: a longer key adds nothing to a four-digit secret.
    public static let hashBytes = 32

    /// Exactly four ASCII digits. Arabic-Indic or full-width digits are refused, so the same
    /// PIN can never be two strings.
    public static func isValid(_ pin: String) -> Bool {
        pin.utf8.count == length && pin.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
    }

    /// PBKDF2-HMAC-SHA256 of `pin` (its UTF-8 bytes). Nil when CommonCrypto refuses.
    public static func derive(_ pin: String, salt: Data, rounds: Int = rounds, length: Int = hashBytes) -> Data? {
        guard rounds > 0, rounds <= Int(UInt32.max), length > 0 else { return nil }
        let password = Array(pin.utf8).map { CChar(bitPattern: $0) }
        var key = [UInt8](repeating: 0, count: length)
        let saltBytes = [UInt8](salt)
        let status = password.withUnsafeBufferPointer { passwordBuffer in
            saltBytes.withUnsafeBufferPointer { saltBuffer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2), passwordBuffer.baseAddress, passwordBuffer.count,
                    saltBuffer.baseAddress, saltBuffer.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(rounds), &key, key.count)
            }
        }
        return status == kCCSuccess ? Data(key) : nil
    }

    /// Equal bytes, compared in a time that depends only on the length: no early exit tells
    /// how many leading bytes were right.
    public static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (left, right) in zip(lhs, rhs) { difference |= left ^ right }
        return difference == 0
    }
}

/// How long the pad waits after wrong PINs: nothing for the first four, 30 seconds after the
/// fifth, then twice as long after each further one, at most 15 minutes. A right PIN resets
/// the count (`PINRecord`).
public enum PINBackoff {
    /// Wrong PINs allowed before the first wait.
    public static let freeTries = 5
    public static let firstWait: TimeInterval = 30
    public static let longestWait: TimeInterval = 15 * 60

    /// The wait after the `failures`-th wrong PIN in a row. `scale` is 1, or a test launch's time
    /// scale (`TestTimeScale`), which shortens every wait alike.
    public static func wait(after failures: Int, scale: Double = 1) -> TimeInterval {
        guard failures >= freeTries else { return 0 }
        // 2^5 × 30 s is already past the cap; stopping there keeps a huge count from overflowing.
        let doublings = min(failures - freeTries, 6)
        return min(longestWait, firstWait * Double(1 << doublings)) * scale
    }

    /// Seconds left before the pad takes digits again, 0 when it does. The wait runs on the
    /// device's continuous clock (`UnlockStamp.running`), which counts sleep and which nobody can
    /// set: moving the wall clock, by hand or by network time, used to end it
    /// (docs/bugs/2026-12-17-pin-wait-follows-the-wall-clock.md). A last failure this boot's clock
    /// cannot time (none, a restart since, clocks that disagree) leaves the whole wait;
    /// `PINRecord.restartUntimedWait` starts it from then. Never negative or infinite.
    public static func remaining(
        failures: Int, since lastFailure: UnlockStamp?, now: UnlockStamp, scale: Double = 1
    ) -> TimeInterval {
        let wait = wait(after: failures, scale: scale)
        guard wait > 0 else { return 0 }
        guard let lastFailure, now.isSameBoot(as: lastFailure) else { return wait }
        return min(wait, max(0, wait - (now.running - lastFailure.running)))
    }
}

/// What checking a PIN gave.
public enum PINOutcome: Equatable, Sendable {
    case right
    /// Wrong; `wait` is the wait this failure started, nil while tries are still free.
    case wrong(wait: TimeInterval?)
    /// Still waiting after earlier failures: the PIN was not looked at.
    case waiting(TimeInterval)
}

/// The Keychain item of one profile's lock, a PIN or a pattern (`LockKind`), JSON with one-letter
/// keys.
public struct PINRecord: Codable, Equatable, Sendable {
    public var salt: Data
    public var hash: Data
    /// A PIN or a pattern. A PIN's record has no kind key.
    public var kind: LockKind
    /// How many digits or steps the lock has: 4 for a PIN, 4 to 6 for a pattern. The pad shows
    /// that many dots, so it is no secret.
    public var length: Int
    /// Wrong PINs in a row.
    public var failures: Int
    /// The last wrong PIN, on the device's clocks (`c`). Builds before 2026-12-17 kept it on the
    /// wall clock alone (`t`), which is no longer read: such a record keeps its count, and a wait
    /// it was in starts again in full (`restartUntimedWait`).
    public var lastFailure: UnlockStamp?
    /// The last moment the profile was open and unlocked on this TV (`ProfileRelaunch`). Kept in
    /// this item, so it lives exactly as long as the PIN, never reaches a backup, iCloud or another
    /// profile, and a new PIN starts without one.
    public var unlocked: UnlockStamp?

    public init(
        salt: Data, hash: Data, kind: LockKind = .pin, length: Int = PINVerifier.length, failures: Int = 0,
        lastFailure: UnlockStamp? = nil, unlocked: UnlockStamp? = nil
    ) {
        self.salt = salt
        self.hash = hash
        self.kind = kind
        self.length = length
        self.failures = failures
        self.lastFailure = lastFailure
        self.unlocked = unlocked
    }

    /// The verifier of a new lock with a fresh random salt; nil unless `secret` is one `kind` can
    /// be (four ASCII digits, or 4 to 6 pattern steps).
    public static func make<G: RandomNumberGenerator>(secret: String, kind: LockKind, using generator: inout G)
        -> PINRecord?
    {
        guard kind.isValid(secret) else { return nil }
        let salt = Data((0..<PINVerifier.saltBytes).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
        guard let hash = PINVerifier.derive(secret, salt: salt) else { return nil }
        return PINRecord(salt: salt, hash: hash, kind: kind, length: secret.utf8.count)
    }

    /// With the system's generator, which is cryptographically secure on Apple platforms.
    public static func make(secret: String, kind: LockKind) -> PINRecord? {
        var generator = SystemRandomNumberGenerator()
        return make(secret: secret, kind: kind, using: &generator)
    }

    public static func make<G: RandomNumberGenerator>(pin: String, using generator: inout G) -> PINRecord? {
        make(secret: pin, kind: .pin, using: &generator)
    }

    public static func make(pin: String) -> PINRecord? { make(secret: pin, kind: .pin) }

    /// Whether `secret` is the PIN or pattern this record was made from. A record that is not whole
    /// (a short salt or hash) matches nothing, and neither does a secret of the other kind or of
    /// another length.
    public func matches(_ secret: String) -> Bool {
        guard kind.isValid(secret), secret.utf8.count == length, salt.count == PINVerifier.saltBytes,
            hash.count == PINVerifier.hashBytes, let derived = PINVerifier.derive(secret, salt: salt)
        else { return false }
        return PINVerifier.constantTimeEqual(derived, hash)
    }

    /// Seconds left before a PIN may be tried, 0 when one may; `scale` as in `PINBackoff`.
    public func remaining(now: UnlockStamp, scale: Double = 1) -> TimeInterval {
        PINBackoff.remaining(failures: failures, since: lastFailure, now: now, scale: scale)
    }

    /// Starts a running wait again in full from `now` when this boot's clock cannot time it: the
    /// Apple TV restarted since the last failure (the continuous clock starts again from zero),
    /// the wall clock was set by more than a minute (`ProfileRelaunch.clockTolerance`; a clock set
    /// back or forward never shortens the wait), or the record has no time on that clock (one
    /// written before 2026-12-17, whose `t` was the wall clock). True when it changed and must be
    /// written back. A relaunch on the same boot changes nothing: the wait runs on.
    public mutating func restartUntimedWait(now: UnlockStamp) -> Bool {
        guard PINBackoff.wait(after: failures) > 0 else { return false }
        if let lastFailure, now.isSameBoot(as: lastFailure) { return false }
        lastFailure = now
        return true
    }

    /// Checks `pin` and counts the result: during a wait nothing is checked or counted, a right
    /// PIN resets the count, a wrong one adds to it and may start a wait.
    public mutating func check(_ pin: String, now: UnlockStamp, scale: Double = 1) -> PINOutcome {
        _ = restartUntimedWait(now: now)
        let waiting = remaining(now: now, scale: scale)
        if waiting > 0 { return .waiting(waiting) }
        if matches(pin) {
            failures = 0
            lastFailure = nil
            return .right
        }
        failures = failures < Int.max ? failures + 1 : failures
        lastFailure = now
        let wait = remaining(now: now, scale: scale)
        return .wrong(wait: wait > 0 ? wait : nil)
    }

    /// The record's format (docs/storage.md, Migrations). Version 1 writes no `v`; a record whose
    /// `v` is above `current` was written by a newer build and does not read, so the profile stays
    /// locked and nothing writes over it. A step that raises `current` makes `encode` write `v`.
    public static let format = JSONFormat(key: "v", current: 1, missing: 1, steps: [])

    private enum CodingKeys: String, CodingKey {
        case version = "v"
        case salt = "s"
        case hash = "h"
        case failures = "f"
        case lastFailure = "c"
        case unlocked = "u"
        case kind = "k"
        case length = "n"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        salt = try container.decode(Data.self, forKey: .salt)
        hash = try container.decode(Data.self, forKey: .hash)
        kind = try container.decodeIfPresent(LockKind.self, forKey: .kind) ?? .pin
        length = kind == .pin ? PINVerifier.length : try container.decode(Int.self, forKey: .length)
        guard kind == .pin || PatternLock.lengths.contains(length) else {
            throw DecodingError.dataCorruptedError(forKey: .length, in: container, debugDescription: "pattern length")
        }
        failures = max(0, try container.decodeIfPresent(Int.self, forKey: .failures) ?? 0)
        // A damaged time is no time: the wait starts again in full, and the verifier still reads.
        lastFailure = try? container.decodeIfPresent(UnlockStamp.self, forKey: .lastFailure)
        // A damaged stamp is no stamp: the PIN asks, and the verifier still reads.
        unlocked = try? container.decodeIfPresent(UnlockStamp.self, forKey: .unlocked)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if Self.format.current > 1 { try container.encode(Self.format.current, forKey: .version) }
        try container.encode(salt, forKey: .salt)
        try container.encode(hash, forKey: .hash)
        if kind != .pin {
            try container.encode(kind, forKey: .kind)
            try container.encode(length, forKey: .length)
        }
        if failures > 0 { try container.encode(failures, forKey: .failures) }
        try container.encodeIfPresent(lastFailure, forKey: .lastFailure)
        try container.encodeIfPresent(unlocked, forKey: .unlocked)
    }

    /// The Keychain item's payload.
    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    /// The record in `data`, after the steps of `format` when it is older; nil when it is damaged
    /// or newer.
    public static func decoded(_ data: Data?, format: JSONFormat = PINRecord.format) -> PINRecord? {
        guard let data, case .success(let current) = format.upgrade(data) else { return nil }
        return try? JSONDecoder().decode(PINRecord.self, from: current)
    }
}
