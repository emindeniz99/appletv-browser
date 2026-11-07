import Testing

@testable import BrowserCore

/// Left and Right change a Settings choice in place. On a scale (cursor speed, zoom) one press is
/// one step, and the ends stop rather than wrap, so holding Right never jumps from the fastest
/// speed back to the slowest.
@Suite struct ChoiceStepTests {
    @Test("Right and Left move one choice")
    func steps() {
        #expect(ChoiceStep.index(from: 1, count: 4, direction: 1) == 2)
        #expect(ChoiceStep.index(from: 1, count: 4, direction: -1) == 0)
    }

    @Test("The ends stop: no change past the first or the last")
    func ends() {
        #expect(ChoiceStep.index(from: 3, count: 4, direction: 1) == nil)
        #expect(ChoiceStep.index(from: 0, count: 4, direction: -1) == nil)
    }

    @Test("A value that matches no choice starts at the end the press points away from")
    func unmatched() {
        #expect(ChoiceStep.index(from: nil, count: 4, direction: 1) == 0)
        #expect(ChoiceStep.index(from: nil, count: 4, direction: -1) == 3)
        #expect(ChoiceStep.index(from: 9, count: 4, direction: 1) == 0)
    }

    @Test("No choices, or no direction, changes nothing")
    func nothing() {
        #expect(ChoiceStep.index(from: nil, count: 0, direction: 1) == nil)
        #expect(ChoiceStep.index(from: 1, count: 4, direction: 0) == nil)
    }
}
