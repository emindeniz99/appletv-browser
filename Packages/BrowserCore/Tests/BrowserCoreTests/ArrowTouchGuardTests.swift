import CoreGraphics
import Testing

@testable import BrowserCore

/// Pressing the clickpad's edges to step the pointer, the owner's thumb brushed the touch surface
/// and the pointer slid off where the arrows put it. The brush comes just before the press
/// registers, while it is held and just after it, so touch must be taken back, ignored and then
/// held to a larger dead zone, in that order. A deliberate swipe must still move the pointer.
@Suite struct ArrowTouchGuardTests {
    private func admit(_ guarded: inout ArrowTouchGuard, _ dx: Double, _ dy: Double, _ time: Double) -> Bool {
        guarded.admits(dx: dx, dy: dy, at: time)
    }

    @Test("An arrow press undoes the touch moves of the moment before it")
    func rewind() {
        var guarded = ArrowTouchGuard()
        guarded.recordTouchMove(CGVector(dx: 30, dy: 0), at: 10.0)
        guarded.recordTouchMove(CGVector(dx: 4, dy: -2), at: 10.9)
        guarded.recordTouchMove(CGVector(dx: 6, dy: -3), at: 10.95)
        let undo = guarded.arrowBegan(at: 11.0)
        #expect(undo == CGVector(dx: -10, dy: 5), "only the last 0.15 s, not the swipe a second earlier")
    }

    @Test("A second press does not undo the first press's rewind again")
    func rewindOnce() {
        var guarded = ArrowTouchGuard()
        guarded.recordTouchMove(CGVector(dx: 5, dy: 0), at: 10.0)
        _ = guarded.arrowBegan(at: 10.05)
        guarded.arrowsReleased(at: 10.1)
        #expect(guarded.arrowBegan(at: 10.12) == .zero)
    }

    @Test("Touch moves nothing while an arrow is held")
    func held() {
        var guarded = ArrowTouchGuard()
        _ = guarded.arrowBegan(at: 10)
        #expect(!admit(&guarded, 200, 0, 10.5))
        #expect(!admit(&guarded, 0, 200, 12))
    }

    @Test("Right after an arrow, a brush stays still but a real swipe moves")
    func settle() {
        var guarded = ArrowTouchGuard()
        _ = guarded.arrowBegan(at: 10)
        guarded.arrowsReleased(at: 10.1)
        #expect(!admit(&guarded, 20, 0, 10.15))
        #expect(!admit(&guarded, 0, 25, 10.2), "45 points of brushing is still under the bar")
        #expect(admit(&guarded, 30, 0, 10.25), "past 60 points the touch is a swipe")
        #expect(admit(&guarded, 2, 0, 10.3), "and once moving, it keeps moving")
    }

    @Test("Half a second after the arrow, touch moves as usual")
    func settleEnds() {
        var guarded = ArrowTouchGuard()
        _ = guarded.arrowBegan(at: 10)
        guarded.arrowsReleased(at: 10.1)
        #expect(!admit(&guarded, 10, 0, 10.3))
        #expect(admit(&guarded, 3, 0, 10.7))
    }

    @Test("Without an arrow press, touch is never held back")
    func noArrow() {
        var guarded = ArrowTouchGuard()
        #expect(admit(&guarded, 1, 0, 10))
        guarded.arrowsReleased(at: 10)
        #expect(admit(&guarded, 1, 0, 10.1), "a release with no press starts no settling")
    }
}
