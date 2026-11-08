import CoreGraphics
import Foundation
import Testing

@testable import BrowserCore

/// Scroll at Screen Edges from the phone's touchpad: pushing the pointer past an edge scrolls,
/// faster the further it is pushed, as the Siri Remote's resting finger does (owner, 2026-11-08).
@Suite struct EdgePushTests {
    let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let speed: CGFloat = 1800

    @Test("A push down at the bottom edge scrolls down; a further push scrolls faster")
    func pushScrolls() {
        var edge = EdgePush()
        let bottom = CGPoint(x: 960, y: 1076)
        edge.move(from: bottom, by: CGVector(dx: 0, dy: 20), in: screen, at: 0)
        let first = edge.scroll(at: 0.01, dt: 0.1, pointer: bottom, in: screen, maxSpeed: speed)
        #expect(first.dy > 0 && first.dx == 0)
        for step in 1...10 { edge.move(from: bottom, by: CGVector(dx: 0, dy: 20), in: screen, at: Double(step) * 0.02) }
        let further = edge.scroll(at: 0.21, dt: 0.1, pointer: bottom, in: screen, maxSpeed: speed)
        #expect(further.dy > first.dy * 2, "pushed further, faster: \(first.dy) then \(further.dy)")
        for step in 11...40 {
            edge.move(from: bottom, by: CGVector(dx: 0, dy: 20), in: screen, at: Double(step) * 0.02)
        }
        let full = edge.scroll(at: 0.81, dt: 0.1, pointer: bottom, in: screen, maxSpeed: speed)
        #expect(abs(full.dy - speed * 0.1) < 0.001, "never past the remote's edge speed")
    }

    @Test("Every edge scrolls its own way")
    func directions() {
        let cases: [(CGPoint, CGVector, (CGVector) -> Bool)] = [
            (CGPoint(x: 960, y: 4), CGVector(dx: 0, dy: -30), { $0.dy < 0 && $0.dx == 0 }),
            (CGPoint(x: 4, y: 540), CGVector(dx: -30, dy: 0), { $0.dx < 0 && $0.dy == 0 }),
            (CGPoint(x: 1916, y: 540), CGVector(dx: 30, dy: 0), { $0.dx > 0 && $0.dy == 0 }),
            (CGPoint(x: 4, y: 4), CGVector(dx: -30, dy: -30), { $0.dx < 0 && $0.dy < 0 }),
        ]
        for (pointer, move, expected) in cases {
            var edge = EdgePush()
            edge.move(from: pointer, by: move, in: screen, at: 0)
            let scroll = edge.scroll(at: 0.01, dt: 0.1, pointer: pointer, in: screen, maxSpeed: speed)
            #expect(expected(scroll), "\(pointer) \(move): \(scroll)")
        }
    }

    @Test("Moves in the middle of the screen, or along an edge, scroll nothing")
    func noPush() {
        var edge = EdgePush()
        edge.move(from: CGPoint(x: 960, y: 540), by: CGVector(dx: 0, dy: 40), in: screen, at: 0)
        #expect(edge.scroll(at: 0.01, dt: 0.1, pointer: CGPoint(x: 960, y: 580), in: screen, maxSpeed: speed) == .zero)
        // Sideways along the bottom edge is not a push down.
        edge.move(from: CGPoint(x: 960, y: 1076), by: CGVector(dx: 40, dy: 0), in: screen, at: 0.02)
        #expect(
            edge.scroll(at: 0.03, dt: 0.1, pointer: CGPoint(x: 1000, y: 1076), in: screen, maxSpeed: speed) == .zero)
    }

    @Test("A move away from the edge, or a pause in the pushes, stops the scroll")
    func stops() {
        var edge = EdgePush()
        let bottom = CGPoint(x: 960, y: 1076)
        edge.move(from: bottom, by: CGVector(dx: 0, dy: 50), in: screen, at: 0)
        edge.move(from: bottom, by: CGVector(dx: 0, dy: -5), in: screen, at: 0.05)
        #expect(edge.scroll(at: 0.06, dt: 0.1, pointer: CGPoint(x: 960, y: 1071), in: screen, maxSpeed: speed) == .zero)

        var paused = EdgePush()
        paused.move(from: bottom, by: CGVector(dx: 0, dy: 50), in: screen, at: 0)
        #expect(paused.scroll(at: 0.2, dt: 0.1, pointer: bottom, in: screen, maxSpeed: speed).dy > 0)
        #expect(
            paused.scroll(at: 0.2 + EdgePush.holdTime, dt: 0.1, pointer: bottom, in: screen, maxSpeed: speed) == .zero,
            "a finger that stopped moving on the phone stops the page")
        #expect(paused.push == .zero)
    }

    @Test("A pointer that left the edge some other way stops the scroll on that axis")
    func leftTheEdge() {
        var edge = EdgePush()
        edge.move(from: CGPoint(x: 960, y: 1076), by: CGVector(dx: 0, dy: 50), in: screen, at: 0)
        // The remote moved the pointer up meanwhile.
        #expect(edge.scroll(at: 0.05, dt: 0.1, pointer: CGPoint(x: 960, y: 500), in: screen, maxSpeed: speed) == .zero)
    }
}
