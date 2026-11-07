import CoreGraphics
import Testing

@testable import BrowserCore

/// Web players (YouTube among them) go full screen on `dblclick`, and pages read `detail` to tell
/// a double click. Two quick clicks in one place must make one double click, and nothing else may:
/// not slow clicks, not clicks far apart, not a third click.
@Suite struct ClickCounterTests {
    let here = CGPoint(x: 500, y: 300)

    @Test("A second click soon after and close to the first is a double click")
    func doubleClick() {
        var counter = ClickCounter()
        #expect(counter.register(at: 10, point: here) == 1)
        #expect(counter.register(at: 10.25, point: CGPoint(x: 506, y: 304)) == 2)
    }

    @Test("Too slow or too far apart, each click is a single click")
    func slowOrFar() {
        var counter = ClickCounter()
        #expect(counter.register(at: 10, point: here) == 1)
        #expect(counter.register(at: 10.35, point: here) == 1)
        #expect(counter.register(at: 10.5, point: CGPoint(x: 520, y: 300)) == 1)
    }

    @Test("A third quick click starts over")
    func thirdClick() {
        var counter = ClickCounter()
        _ = counter.register(at: 10, point: here)
        _ = counter.register(at: 10.1, point: here)
        #expect(counter.register(at: 10.2, point: here) == 1)
        #expect(counter.register(at: 10.3, point: here) == 2)
    }

    @Test("After a reset the next click is a first click")
    func reset() {
        var counter = ClickCounter()
        _ = counter.register(at: 10, point: here)
        counter.reset()
        #expect(counter.register(at: 10.1, point: here) == 1)
    }
}

/// A thumb sliding on the clickpad while pressing it moved the click off its target. The pointer
/// is held from the press until the click is sent, but a press whose click never comes must not
/// leave the pointer stuck.
@Suite struct PointerFreezeTests {
    @Test("Frozen from the press until released")
    func freezeAndRelease() {
        var freeze = PointerFreeze()
        #expect(!freeze.isFrozen(at: 0))
        freeze.freeze(at: 5)
        #expect(freeze.isFrozen(at: 5.5))
        freeze.release()
        #expect(!freeze.isFrozen(at: 5.6))
    }

    @Test("A freeze nobody releases ends by itself after the safety time")
    func safetyRelease() {
        var freeze = PointerFreeze()
        freeze.freeze(at: 5)
        #expect(freeze.isFrozen(at: 5 + PointerFreeze.safety - 0.01))
        #expect(!freeze.isFrozen(at: 5 + PointerFreeze.safety))
        #expect(PointerFreeze.safety <= 1.5)
    }
}
