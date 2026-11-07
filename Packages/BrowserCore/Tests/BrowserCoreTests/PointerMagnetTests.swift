import CoreGraphics
import Testing

@testable import BrowserCore

/// Snap to Links saves the last fiddly correction onto a link: a pointer resting just beside
/// something clickable is pulled onto it. It must never pull from far away, never move a
/// pointer that already sits on a target, and never drag it sideways along a long link.
@Suite struct PointerMagnetTests {
    let button = CGRect(x: 100, y: 100, width: 40, height: 40)

    @Test("A pointer just beside a small button lands in its middle")
    func smallButtonCentre() {
        #expect(PointerMagnet.target(pointer: CGPoint(x: 160, y: 125), candidates: [button]) == CGPoint(x: 120, y: 120))
    }

    @Test("A pointer already on a clickable element stays put")
    func alreadyOn() {
        #expect(PointerMagnet.target(pointer: CGPoint(x: 105, y: 105), candidates: [button]) == nil)
    }

    @Test("Nothing within the radius, nothing moves")
    func tooFar() {
        let pointer = CGPoint(x: 140 + PointerMagnet.radius + 1, y: 120)
        #expect(PointerMagnet.target(pointer: pointer, candidates: [button]) == nil)
        #expect(PointerMagnet.target(pointer: CGPoint(x: 500, y: 500), candidates: []) == nil)
    }

    @Test("A long text link is entered where the pointer is, not at its centre")
    func longLinkNearestPoint() {
        let link = CGRect(x: 100, y: 300, width: 600, height: 30)
        let target = PointerMagnet.target(pointer: CGPoint(x: 420, y: 345), candidates: [link])
        #expect(target == CGPoint(x: 420, y: 315))
        let pastTheEnd = PointerMagnet.target(pointer: CGPoint(x: 715, y: 315), candidates: [link])
        #expect(pastTheEnd == CGPoint(x: 700 - PointerMagnet.edgeInset, y: 315))
    }

    @Test("Of two elements in reach, the nearer one wins")
    func nearestWins() {
        let near = CGRect(x: 200, y: 100, width: 40, height: 40)
        let far = CGRect(x: 100, y: 100, width: 40, height: 40)
        let target = PointerMagnet.target(pointer: CGPoint(x: 175, y: 120), candidates: [far, near], radius: 50)
        #expect(target == CGPoint(x: 220, y: 120))
    }

    @Test("Empty rectangles are ignored")
    func emptyRects() {
        let empty = CGRect(x: 150, y: 110, width: 0, height: 0)
        #expect(PointerMagnet.target(pointer: CGPoint(x: 150, y: 110), candidates: [empty]) == nil)
    }

    @Test("An element the pointer is moving away from does not pull it back")
    func notBehind() {
        // Moving right, just past the button's right edge: no pull back to the left.
        let pointer = CGPoint(x: 160, y: 120)
        #expect(PointerMagnet.target(pointer: pointer, candidates: [button], heading: CGVector(dx: 18, dy: 0)) == nil)
        // Moving left toward it, or down past it sideways, it still pulls.
        #expect(PointerMagnet.target(pointer: pointer, candidates: [button], heading: CGVector(dx: -18, dy: 0)) != nil)
        #expect(PointerMagnet.target(pointer: pointer, candidates: [button], heading: CGVector(dx: 0, dy: 18)) != nil)
    }
}
