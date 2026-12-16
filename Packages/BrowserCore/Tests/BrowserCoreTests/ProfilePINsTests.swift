import Foundation
import Testing

@testable import BrowserCore

/// A profile's PIN is a lock against the family (docs/design/profiles.md, The PIN). What the
/// Keychain keeps must not give the PIN back cheaply, and the wait after wrong PINs must make
/// trying all 10,000 take days, survive a kill, and never lock anyone out for good.
@Suite struct ProfilePINsTests {
    /// A moment on the device's clocks, an hour after boot.
    private let now = UnlockStamp(wall: Date(timeIntervalSinceReferenceDate: 784_000_000), running: 3_600, awake: 3_000)

    private struct Fixed: RandomNumberGenerator {
        var value: UInt64
        mutating func next() -> UInt64 { value }
    }

    @Test("The verifier's cost is pinned: fewer rounds or a shorter salt would make the Keychain item a shortcut")
    func constants() {
        #expect(PINVerifier.rounds == 100_000)
        #expect(PINVerifier.saltBytes == 16)
        #expect(PINVerifier.hashBytes == 32)
        #expect(PINVerifier.length == 4)
    }

    @Test("PBKDF2 is HMAC-SHA256 as published, so the hash is the standard one and not a home-made variant")
    func knownVectors() throws {
        // PBKDF2-HMAC-SHA256 vectors for P = "password", S = "salt" (as in RFC 6070's SHA-1 set).
        let one = try #require(PINVerifier.derive("password", salt: Data("salt".utf8), rounds: 1))
        #expect(one.hex == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
        let two = try #require(PINVerifier.derive("password", salt: Data("salt".utf8), rounds: 2))
        #expect(two.hex == "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43")
        let many = try #require(PINVerifier.derive("password", salt: Data("salt".utf8), rounds: 4096))
        #expect(many.hex == "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
    }

    @Test("Only four ASCII digits are a PIN, so one PIN is never two different strings")
    func format() {
        #expect(PINVerifier.isValid("0000"))
        #expect(PINVerifier.isValid("2580"))
        for bad in ["", "123", "12345", "12a4", " 123", "١٢٣٤", "１２３４", "12.4", "-123"] {
            #expect(!PINVerifier.isValid(bad), "\(bad)")
        }
        #expect(PINRecord.make(pin: "12a4") == nil, "a PIN the pad cannot type is never set")
    }

    @Test("A new PIN gets a random salt, so the same PIN in two profiles gives two different hashes")
    func saltIsRandom() throws {
        let first = try #require(PINRecord.make(pin: "1234"))
        let second = try #require(PINRecord.make(pin: "1234"))
        #expect(first.salt.count == 16)
        #expect(first.salt != second.salt)
        #expect(first.hash != second.hash)
        #expect(first.matches("1234") && second.matches("1234"))
    }

    @Test("The right PIN matches and every other one does not; a damaged record matches nothing")
    func matching() throws {
        var generator = Fixed(value: 0x0123_4567_89ab_cdef)
        let record = try #require(PINRecord.make(pin: "2580", using: &generator))
        #expect(record.matches("2580"))
        #expect(!record.matches("2581"))
        #expect(!record.matches("0852"))
        #expect(!record.matches("25800"), "a fifth digit is not the same PIN")
        var damaged = record
        damaged.hash = record.hash.prefix(16)
        #expect(!damaged.matches("2580"), "a truncated hash must not unlock with its first half")
        var noSalt = record
        noSalt.salt = Data()
        #expect(!noSalt.matches("2580"))
    }

    @Test("Constant-time comparison still compares: equal bytes only, any length difference fails")
    func comparison() {
        #expect(PINVerifier.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 3])))
        #expect(!PINVerifier.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 4])))
        #expect(!PINVerifier.constantTimeEqual(Data([1, 2, 3]), Data([1, 2])))
        #expect(PINVerifier.constantTimeEqual(Data(), Data()))
    }

    @Test("Four wrong PINs cost nothing, the fifth waits 30 s, each further one doubles it up to 15 minutes")
    func backoff() {
        #expect(PINBackoff.wait(after: 0) == 0)
        #expect(PINBackoff.wait(after: 4) == 0, "a typo or two must never make anyone wait")
        #expect(PINBackoff.wait(after: 5) == 30)
        #expect(PINBackoff.wait(after: 6) == 60)
        #expect(PINBackoff.wait(after: 7) == 120)
        #expect(PINBackoff.wait(after: 8) == 240)
        #expect(PINBackoff.wait(after: 9) == 480)
        #expect(PINBackoff.wait(after: 10) == 900, "960 s is past the cap")
        #expect(PINBackoff.wait(after: 11) == 900)
        #expect(PINBackoff.wait(after: Int.max) == 900, "a huge count neither overflows nor locks for ever")
        #expect(PINBackoff.wait(after: -3) == 0)
    }

    @Test("The wait counts down from the last failure and ends")
    func remaining() {
        let last = now
        #expect(PINBackoff.remaining(failures: 5, since: last, now: last) == 30)
        #expect(PINBackoff.remaining(failures: 5, since: last, now: last + 10) == 20)
        #expect(PINBackoff.remaining(failures: 5, since: last, now: last + 30) == 0)
        #expect(PINBackoff.remaining(failures: 5, since: last, now: last + 3_600) == 0, "never negative")
        #expect(PINBackoff.remaining(failures: 4, since: last, now: last) == 0)
    }

    @Test("A test launch's time scale shortens every wait alike, the cap included; the count is the same")
    func scaledWaits() throws {
        #expect(PINBackoff.wait(after: 4, scale: 0.25) == 0, "the free tries stay free")
        #expect(PINBackoff.wait(after: 5, scale: 0.25) == 7.5)
        #expect(PINBackoff.wait(after: 6, scale: 0.25) == 15)
        #expect(PINBackoff.wait(after: 11, scale: 0.25) == 225, "15 minutes at 0.25")
        let last = now
        #expect(PINBackoff.remaining(failures: 5, since: last, now: last + 5, scale: 0.25) == 2.5)
        var record = try #require(PINRecord.make(pin: "1234"))
        for _ in 0..<4 { _ = record.check("0000", now: last, scale: 0.25) }
        #expect(record.check("0000", now: last, scale: 0.25) == .wrong(wait: 7.5))
        #expect(record.check("1234", now: last + 5, scale: 0.25) == .waiting(2.5), "the PIN is not looked at")
        #expect(record.check("1234", now: last + 7.5, scale: 0.25) == .right)
    }

    /// The wait ran on the wall clock, which network time or a clock set by hand moves: a clock
    /// moved forward ended it (docs/bugs/2026-12-17-pin-wait-follows-the-wall-clock.md).
    @Test("Moving the clock forward does not end the wait; it starts again in full")
    func clockMovedForward() throws {
        var record = try #require(PINRecord.make(pin: "1234"))
        for _ in 1...5 { _ = record.check("0000", now: now) }
        // A second later on the device, a day later on the wall clock.
        var moved = now + 1
        moved.wall += 86_400
        #expect(record.check("1234", now: moved) == .waiting(30), "the right PIN, a second into a 30 s wait")
        // The wait now runs from the moment the change was seen, on the device's clock.
        #expect(record.check("1234", now: moved + 29) == .waiting(1))
        #expect(record.check("1234", now: moved + 30) == .right)
    }

    @Test("Setting the clock back never makes the wait longer than the wait itself, negative or infinite")
    func clockMovedBack() throws {
        var record = try #require(PINRecord.make(pin: "1234"))
        for _ in 1...5 { _ = record.check("0000", now: now) }
        var back = now + 10
        back.wall -= 86_400 * 365
        #expect(record.check("1234", now: back) == .waiting(30), "starts again, one wait at most")
        #expect(record.check("1234", now: back + 30) == .right)
        var odd = now
        odd.running = .nan
        let remaining = PINBackoff.remaining(failures: 6, since: odd, now: now)
        #expect(remaining.isFinite && remaining >= 0 && remaining <= PINBackoff.longestWait)
    }

    @Test("Time asleep counts: a TV that slept through the wait wakes with it over")
    func sleepCounts() throws {
        var record = try #require(PINRecord.make(pin: "1234"))
        for _ in 1...5 { _ = record.check("0000", now: now) }
        // 40 s on the continuous clock, 1 s awake: the uptime stood still while the TV slept.
        let woke = UnlockStamp(wall: now.wall + 40, running: now.running + 40, awake: now.awake + 1)
        #expect(record.remaining(now: woke) == 0)
        #expect(record.check("1234", now: woke) == .right)
    }

    @Test("A relaunch keeps the wait; a restart starts it again in full, once")
    func relaunchAndRestart() throws {
        var record = try #require(PINRecord.make(pin: "1234"))
        for _ in 1...5 { _ = record.check("0000", now: now) }
        // A relaunch on the same boot: the record comes back from the Keychain, the clock runs on.
        var relaunched = try #require(PINRecord.decoded(record.encoded()))
        let sameBoot = relaunched.restartUntimedWait(now: now + 10)
        #expect(!sameBoot, "nothing to write on the same boot")
        #expect(relaunched.remaining(now: now + 10) == 20)
        // A restart: the continuous clock began again from zero.
        let booted = UnlockStamp(wall: now.wall + 15, running: 90, awake: 90)
        let afterRestart = relaunched.restartUntimedWait(now: booted)
        #expect(afterRestart, "the app writes the new start back")
        #expect(relaunched.remaining(now: booted) == 30)
        let again = relaunched.restartUntimedWait(now: booted + 10)
        #expect(!again, "once: then it counts down")
        #expect(relaunched.remaining(now: booted + 10) == 20)
    }

    @Test("A record from before the change keeps its count, and a wait it was in starts again in full")
    func recordWithWallTime() throws {
        var record = try #require(PINRecord.make(pin: "1234"))
        record.failures = 5
        let encoded = try #require(record.encoded())
        var json = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        json["t"] = 700_000_000.0
        var old = try #require(PINRecord.decoded(try JSONSerialization.data(withJSONObject: json)))
        #expect(old.failures == 5 && old.lastFailure == nil)
        let restarted = old.restartUntimedWait(now: now)
        #expect(restarted)
        #expect(old.remaining(now: now) == 30)
        // No wait running: nothing to start.
        var free = try #require(PINRecord.make(pin: "1234"))
        free.failures = 4
        let nothing = free.restartUntimedWait(now: now)
        #expect(!nothing)
    }

    @Test("Five wrong PINs start the wait; during it even the right PIN is not looked at; then it works and resets")
    func checking() throws {
        var record = try #require(PINRecord.make(pin: "1234"))
        for attempt in 1...4 {
            let free = record.check("0000", now: now)
            #expect(free == .wrong(wait: nil), "attempt \(attempt) is free")
        }
        let fifth = record.check("0000", now: now)
        #expect(fifth == .wrong(wait: 30))
        #expect(record.failures == 5)
        let duringWait = record.check("1234", now: now + 10)
        #expect(duringWait == .waiting(20), "no guess is checked during the wait")
        #expect(record.failures == 5, "a try during the wait is not counted either")
        let sixth = record.check("0000", now: now + 30)
        #expect(sixth == .wrong(wait: 60), "the sixth doubles it")
        let right = record.check("1234", now: now + 90)
        #expect(right == .right)
        #expect(record.failures == 0 && record.lastFailure == nil, "a right PIN resets the count")
        let afterReset = record.check("0000", now: now + 91)
        #expect(afterReset == .wrong(wait: nil), "and the free tries are back")
    }

    @Test("The record survives the Keychain round trip with its count, so killing the app does not reset the wait")
    func roundTrip() throws {
        var record = try #require(PINRecord.make(pin: "1234"))
        for _ in 1...5 { _ = record.check("9999", now: now) }
        let data = try #require(record.encoded())
        let decoded = try #require(PINRecord.decoded(data))
        #expect(decoded == record)
        #expect(decoded.remaining(now: now + 5) == 25)
        let keys = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]).keys
        #expect(Set(keys) == ["s", "h", "f", "c"], "compact keys, and nothing that holds the PIN")
        #expect(PINRecord.decoded(Data("{}".utf8)) == nil)
        #expect(PINRecord.decoded(nil) == nil)
    }
}

extension UnlockStamp {
    /// `seconds` later on every clock: the TV awake, its clock untouched.
    static func + (stamp: UnlockStamp, seconds: TimeInterval) -> UnlockStamp {
        UnlockStamp(wall: stamp.wall + seconds, running: stamp.running + seconds, awake: stamp.awake + seconds)
    }
}

extension Data {
    fileprivate var hex: String { map { String(format: "%02x", $0) }.joined() }
}
