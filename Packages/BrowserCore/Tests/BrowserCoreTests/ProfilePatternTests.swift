import Foundation
import Testing

@testable import BrowserCore

/// A direction pattern instead of the PIN (docs/design/profiles.md, The pattern): fewer presses
/// than the pad and nothing on screen tells the directions. What must hold: one swipe is one step
/// however long, a ring click is never counted twice, Back takes a step off before it leaves, and
/// the pattern is kept and tried exactly like a PIN, waits included.
@Suite struct ProfilePatternTests {
    private let now = UnlockStamp(wall: Date(timeIntervalSinceReferenceDate: 784_000_000), running: 3_600, awake: 3_000)

    @Test("A pattern is 4 to 6 of U, D, L and R; a PIN is not a pattern, nor the other way round")
    func validity() {
        #expect(PatternLock.lengths == 4...6 && PatternLock.defaultLength == 4)
        #expect(LockKind.pattern.isValid("UDLR"))
        #expect(LockKind.pattern.isValid("UUDDLR"))
        #expect(!LockKind.pattern.isValid("UDL"), "3 steps is too short")
        #expect(!LockKind.pattern.isValid("UDLRUDL"), "7 steps is too long")
        #expect(!LockKind.pattern.isValid("udlr"), "the letters are upper case only, so one pattern is one string")
        #expect(!LockKind.pattern.isValid("1234") && !LockKind.pin.isValid("UDLR"))
        #expect(PatternLock.count(length: 4) == 256)
        #expect(PatternLock.count(length: 5) == 1_024)
        #expect(PatternLock.count(length: 6) == 4_096)
    }

    @Test("Even odds by non-stop guessing with the PIN's waits: about 1.2, 5.2 and 21 days, and 52 for the PIN")
    func guessing() {
        let day: TimeInterval = 86_400
        func days(_ space: Int) -> Double { PatternLock.guessingTime(tries: space / 2) / day }
        // The design doc's table: 930 s for the first ten tries, then 900 s a try.
        #expect(PatternLock.guessingTime(tries: 11) == 930 + 900)
        #expect(abs(days(256) - 1.24) < 0.01)
        #expect(abs(days(1_024) - 5.24) < 0.01)
        #expect(abs(days(4_096) - 21.24) < 0.01)
        #expect(abs(days(10_000) - 51.99) < 0.01)
    }

    @Test("A pattern is stored as a PIN is: salted, hashed, never the steps; its kind and length come back")
    func stored() throws {
        let record = try #require(PINRecord.make(secret: "UDLRU", kind: .pattern))
        #expect(record.kind == .pattern && record.length == 5)
        #expect(!String(decoding: try #require(record.encoded()), as: UTF8.self).contains("UDLRU"))
        let decoded = try #require(PINRecord.decoded(record.encoded()))
        #expect(decoded == record && decoded.kind == .pattern && decoded.length == 5)
        #expect(decoded.matches("UDLRU"))
        #expect(!decoded.matches("UDLRD") && !decoded.matches("UDLR"), "another pattern, or a shorter one")
        // A PIN's record has no kind key: those made before patterns read as PINs.
        let pin = try #require(PINRecord.make(pin: "1234"))
        #expect(pin.kind == .pin && pin.length == 4)
        #expect(!String(decoding: try #require(pin.encoded()), as: UTF8.self).contains("\"k\""))
        #expect(PINRecord.make(secret: "UDL", kind: .pattern) == nil)
        #expect(PINRecord.make(secret: "1234", kind: .pattern) == nil)
    }

    @Test("A wrong pattern counts as a wrong PIN: five free, then 30 s doubling, and the right one resets")
    func waits() throws {
        var record = try #require(PINRecord.make(secret: "UUDD", kind: .pattern))
        for _ in 0..<4 { #expect(record.check("LLRR", now: now) == .wrong(wait: nil)) }
        #expect(record.check("LLRR", now: now) == .wrong(wait: 30))
        #expect(record.check("UUDD", now: now + 10) == .waiting(20), "during the wait not even the right one")
        #expect(record.check("LLRR", now: now + 30) == .wrong(wait: 60))
        #expect(record.check("UUDD", now: now + 90) == .right)
        #expect(record.failures == 0)
    }

    @Test("A ring click is one step; one swipe is one step however long; a diagonal or short one is none")
    func clicksAndSwipes() {
        var input = PatternInput()
        #expect(input.handle(.click(.up), at: 0, entered: 0) == .step(.up))
        #expect(input.handle(.swipe(dx: 300, dy: 10), at: 5, entered: 1) == .step(.right))
        #expect(input.handle(.swipe(dx: -1_800, dy: 40), at: 6, entered: 2) == .step(.left), "a long swipe: one step")
        #expect(input.handle(.swipe(dx: 20, dy: 600), at: 7, entered: 3) == .step(.down), "y grows downwards")
        #expect(input.handle(.swipe(dx: 0, dy: -200), at: 8, entered: 4) == .step(.up))
        #expect(input.handle(.swipe(dx: 400, dy: 380), at: 9, entered: 5) == .none, "diagonal")
        #expect(input.handle(.swipe(dx: 100, dy: 0), at: 10, entered: 5) == .none, "a slipping thumb")
        #expect(PatternInput.direction(dx: .nan, dy: 500) == nil)
    }

    @Test("A swipe within 0.3 s of a ring click is the same thumb and adds nothing")
    func swipeAfterClick() {
        var input = PatternInput()
        #expect(input.handle(.click(.left), at: 10, entered: 0) == .step(.left))
        #expect(input.handle(.swipe(dx: -400, dy: 0), at: 10.2, entered: 1) == .none)
        #expect(input.handle(.swipe(dx: -400, dy: 0), at: 10.31, entered: 1) == .step(.left))
        // A clock that went back is no reason to drop a step.
        #expect(input.handle(.swipe(dx: 0, dy: 400), at: 9, entered: 2) == .step(.down))
    }

    @Test("Back takes the last step off, and with none typed leaves the pad; Play/Pause only takes one off")
    func backAndPlayPause() {
        var input = PatternInput()
        #expect(input.handle(.back, at: 0, entered: 2) == .removeLast)
        #expect(input.handle(.back, at: 0, entered: 0) == .cancel)
        #expect(input.handle(.playPause, at: 0, entered: 1) == .removeLast)
        #expect(input.handle(.playPause, at: 0, entered: 0) == .none)
    }
}
