import Testing

@testable import BrowserCore

/// The owner tapped the clickpad's right edge about ten times quickly and the pointer glided on
/// for good, as if the arrow were still held: one release never reached the browser, and only a
/// release let go of an arrow. Held arrows are kept per press: a press whose release was lost is
/// dropped when the same arrow goes down again, or as soon as UIKit says it is no longer down.
@Suite struct HeldPressesTests {
    private final class Press {
        var isDown = true
    }

    private enum Arrow { case left, right }

    @Test("A press is held until its own release")
    func heldUntilReleased() {
        var held = HeldPresses<Press, Arrow>()
        let press = Press()
        held.began(press, kind: .right)
        #expect(held.contains(.right))
        let released1 = held.ended(press)
        #expect(released1, "the last release reports that nothing is held")
        #expect(held.isEmpty)
    }

    @Test("A new press of an arrow replaces an older one whose release was lost")
    func newPressReplacesLost() {
        var held = HeldPresses<Press, Arrow>()
        let first = Press()
        let second = Press()
        held.began(first, kind: .right)
        held.began(second, kind: .right)
        let released2 = held.ended(first)
        #expect(!released2, "the stale press is gone already; its late release changes nothing")
        #expect(held.contains(.right), "the second tap is still down")
        let released3 = held.ended(second)
        #expect(released3)
        #expect(held.isEmpty)
    }

    @Test("Another arrow held at the same time stays held")
    func diagonal() {
        var held = HeldPresses<Press, Arrow>()
        let left = Press()
        let right = Press()
        held.began(left, kind: .left)
        held.began(right, kind: .right)
        #expect(held.kinds == [.left, .right])
        let released4 = held.ended(left)
        #expect(!released4)
        #expect(held.kinds == [.right])
    }

    @Test("A release that never arrived is dropped once the press is no longer down")
    func lostRelease() {
        var held = HeldPresses<Press, Arrow>()
        let tap = Press()
        held.began(tap, kind: .right)
        tap.isDown = false  // its release went elsewhere
        #expect(held.contains(.right), "without a check the lost release keeps the arrow held: the bug")
        let dropped = held.reconcile { press, _ in press.isDown }
        #expect(dropped == 1)
        #expect(held.isEmpty, "the pointer stops gliding")
    }

    @Test("Ten quick taps with one lost release end with nothing held")
    func tenTaps() {
        var held = HeldPresses<Press, Arrow>()
        for index in 0..<10 {
            let tap = Press()
            held.began(tap, kind: .right)
            tap.isDown = false
            if index != 9 { held.ended(tap) }
        }
        let dropped = held.reconcile { press, _ in press.isDown }
        #expect(dropped == 1)
        #expect(held.isEmpty)
    }

    @Test("The check keeps presses that are really down")
    func reconcileKeepsHeld() {
        var held = HeldPresses<Press, Arrow>()
        let left = Press()
        let right = Press()
        held.began(left, kind: .left)
        held.began(right, kind: .right)
        right.isDown = false
        let dropped = held.reconcile { press, _ in press.isDown }
        #expect(dropped == 1)
        #expect(held.kinds == [.left])
    }

    @Test("The same press reported twice is held once")
    func duplicateBegan() {
        var held = HeldPresses<Press, Arrow>()
        let press = Press()
        held.began(press, kind: .left)
        held.began(press, kind: .left)
        let released5 = held.ended(press)
        #expect(released5)
        #expect(held.isEmpty)
    }
}
