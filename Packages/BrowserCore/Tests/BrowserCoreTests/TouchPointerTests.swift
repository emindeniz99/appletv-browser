import CoreGraphics
import Testing

@testable import BrowserCore

/// The owner found the pointer too sensitive on the touch surface: small corrections overshot a
/// link, and pressing the clickpad nudged the pointer off its target. Slow swipes must be finer
/// than normal ones, fast flicks only somewhat faster, and the first touch must not move anything.
@Suite struct TouchPointerTests {
    /// Moves through the dead zone, then returns the move for one step at `speed`.
    private func step(speed: Double, multiplier: Double = 1) -> CGVector {
        var pointer = TouchPointer()
        pointer.begin()
        _ = pointer.move(dx: 10, dy: 0, dt: 0.02, multiplier: multiplier)
        let dt = 1.0 / 60
        return pointer.move(dx: speed * dt, dy: 0, dt: dt, multiplier: multiplier)
    }

    @Test("Slow swipes move the pointer at about a third of the thumb's travel")
    func precisionZone() {
        #expect(TouchPointer.gain(speed: 50) == TouchPointer.precisionGain)
        #expect(TouchPointer.gain(speed: TouchPointer.precisionSpeed) == TouchPointer.precisionGain)
        #expect(TouchPointer.precisionGain >= 0.2 && TouchPointer.precisionGain <= 0.5)
    }

    @Test("The gain never falls as the swipe speeds up, and ends at a soft cap")
    func monotonicAndCapped() {
        var last = 0.0
        for speed in stride(from: 0.0, through: 20_000, by: 25) {
            let gain = TouchPointer.gain(speed: speed)
            #expect(gain >= last)
            last = gain
        }
        #expect(TouchPointer.gain(speed: TouchPointer.normalSpeed) == 1)
        #expect(TouchPointer.gain(speed: 20_000) == TouchPointer.maxGain)
        #expect(TouchPointer.maxGain < 2.6, "softer than the old curve's 2.6")
    }

    @Test("The first few points after the thumb lands move nothing")
    func deadZone() {
        var pointer = TouchPointer()
        pointer.begin()
        #expect(pointer.move(dx: 3, dy: 0, dt: 0.016, multiplier: 1.6) == .zero)
        #expect(pointer.move(dx: 0, dy: -4, dt: 0.016, multiplier: 1.6) == .zero)
        #expect(pointer.move(dx: 2, dy: 0, dt: 0.016, multiplier: 1.6) == .zero, "leaving the zone drops its travel")
        #expect(pointer.move(dx: 6, dy: 0, dt: 0.016, multiplier: 1.6).dx > 0)
        pointer.begin()
        #expect(pointer.move(dx: 5, dy: 0, dt: 0.016, multiplier: 1.6) == .zero, "each touch starts a new zone")
    }

    @Test("Pointer Speed multiplies the move")
    func multiplier() {
        let normal = step(speed: 600, multiplier: 1)
        let fast = step(speed: 600, multiplier: 2)
        #expect(abs(fast.dx - 2 * normal.dx) < 0.0001)
    }

    @Test("A slow swipe moves less per touch point than a fast one")
    func slowIsFiner() {
        let slow = step(speed: 150)
        let fast = step(speed: 3_000)
        #expect(slow.dx / (150.0 / 60) < fast.dx / (3_000.0 / 60))
    }
}
