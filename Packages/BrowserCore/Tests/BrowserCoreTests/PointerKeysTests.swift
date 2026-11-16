import CoreGraphics
import Testing

@testable import BrowserCore

/// The owner found the touch surface overshoots and asked for the D-pad to move the pointer, as
/// TV Bro does on Android TV. A tap must land a small, predictable step (to reach the next link),
/// and a hold must cross the screen in a couple of seconds without ever flying past a target.
@Suite struct PointerKeysTests {
    /// The time a held button needs to move the pointer `points`, found by stepping like frames.
    private func timeToTravel(_ points: Double, scale: Double = 1) -> Double {
        var t = 0.0
        while PointerKeys.distance(heldFor: t, scale: scale) < points { t += 1.0 / 60 }
        return t
    }

    @Test("A tap moves one small step, however short the press")
    func tapMovesOneStep() {
        #expect(PointerKeys.distance(heldFor: 0) == PointerKeys.tapStep)
        #expect(PointerKeys.distance(heldFor: 0.1) == PointerKeys.tapStep)
        #expect(PointerKeys.tapStep >= 10 && PointerKeys.tapStep <= 30)
    }

    @Test("A held button glides on, faster and faster")
    func holdAccelerates() {
        let early = PointerKeys.distance(heldFor: 0.4) - PointerKeys.distance(heldFor: 0.3)
        let later = PointerKeys.distance(heldFor: 0.8) - PointerKeys.distance(heldFor: 0.7)
        #expect(PointerKeys.distance(heldFor: 0.3) > PointerKeys.tapStep)
        #expect(later > early)
    }

    @Test("The glide never passes its top speed")
    func speedIsCapped() {
        for t in stride(from: 0.0, through: 5, by: 0.05) {
            let speed = (PointerKeys.distance(heldFor: t + 0.01) - PointerKeys.distance(heldFor: t)) / 0.01
            #expect(speed <= PointerKeys.maxSpeed + 0.5)
        }
    }

    @Test("Held, it crosses a 1920-point screen in 1.2 to 2.5 seconds")
    func crossesTheScreen() {
        let t = timeToTravel(1_920)
        #expect(t >= 1.2 && t <= 2.5)
    }

    @Test("Pointer Speed scales the step and the glide")
    func scaleMultiplies() {
        #expect(PointerKeys.distance(heldFor: 0, scale: 2) == 2 * PointerKeys.tapStep)
        #expect(PointerKeys.distance(heldFor: 1, scale: 0.5) == 0.5 * PointerKeys.distance(heldFor: 1))
        #expect(PointerKeys.distance(heldFor: 1, scale: 0) == PointerKeys.distance(heldFor: 1))
    }

    @Test("A diagonal is no faster than a straight line, and opposite arrows cancel")
    func direction() {
        let diagonal = PointerKeys.direction(up: true, down: false, left: false, right: true)
        #expect(abs(hypot(diagonal.dx, diagonal.dy) - 1) < 0.0001)
        #expect(diagonal.dx > 0 && diagonal.dy < 0)
        #expect(PointerKeys.direction(up: false, down: false, left: true, right: false) == CGVector(dx: -1, dy: 0))
        #expect(PointerKeys.direction(up: true, down: true, left: false, right: false) == .zero)
    }
}
