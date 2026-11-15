import Testing

@testable import BrowserCore

/// A phone that asked to switch to a profile with a PIN keeps its session unlocked only when it
/// typed the right PIN on the TV's pad itself
/// (docs/bugs/2026-11-15-tv-pin-unlocks-asking-phone.md): the old rule counted the phone's digits
/// since its request, so four wrong digits from the phone and the right PIN typed at the TV
/// unlocked that phone's session too.
@Suite struct PinEntryTypistsTests {
    @Test("Every digit of the entry from one phone session: that session typed it")
    func phoneAlone() {
        var entry = PinEntryTypists()
        for _ in 0..<4 { entry.typed(by: 7) }
        #expect(entry.phone == 7)
    }

    @Test("Four wrong digits from the phone, then the right PIN at the TV: no phone typed the right entry")
    func wrongFromPhoneThenRightOnTheTV() {
        var entry = PinEntryTypists()
        for _ in 0..<4 { entry.typed(by: 7) }
        // The fourth digit checked, and was wrong: the pad starts a new entry.
        entry.clear()
        for _ in 0..<4 { entry.typed(by: nil) }
        #expect(entry.phone == nil, "the phone rode on the PIN typed at the TV")
    }

    @Test("An entry shared between the phone and the TV, or two phones, belongs to none of them")
    func mixed() {
        var shared = PinEntryTypists()
        shared.typed(by: 7)
        shared.typed(by: 7)
        shared.typed(by: nil)
        shared.typed(by: nil)
        #expect(shared.phone == nil)
        var twoPhones = PinEntryTypists()
        twoPhones.typed(by: 7)
        twoPhones.typed(by: 8)
        twoPhones.typed(by: 7)
        twoPhones.typed(by: 7)
        #expect(twoPhones.phone == nil)
    }

    @Test("A digit typed at the TV and deleted again leaves the phone's own entry its own")
    func deletedDigit() {
        var entry = PinEntryTypists()
        entry.typed(by: nil)
        entry.deletedLast()
        for _ in 0..<4 { entry.typed(by: 7) }
        #expect(entry.phone == 7)
        entry.clear()
        #expect(entry.phone == nil, "an empty entry was typed by nobody")
    }
}
