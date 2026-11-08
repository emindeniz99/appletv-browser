//
//  ArrowTouchGuard.swift
//  BrowserCore
//
//  Keeps a thumb on the touch surface from moving the pointer while the clickpad's edges move
//  it. Pressing an edge, the owner's thumb brushes the surface: the touch moves arrive just
//  before the press registers, while it is held, and just after it ends, and the pointer slid
//  away from where the arrows put it (docs/bugs/2026-11-07-stray-thumb-moves-pointer.md).
//

import CoreGraphics

public struct ArrowTouchGuard: Sendable {
    /// Touch moves this many seconds before an arrow press are undone when it begins: the thumb
    /// rolls on the surface while it pushes the edge down, before the press reaches the app.
    public static let rewindWindow: Double = 0.15
    /// For this long after the last arrow comes up, touch must travel `settleDistance` before it
    /// moves the pointer again.
    public static let settleTime: Double = 0.5
    /// The travel, in touch points, that starts the pointer moving within `settleTime` of an
    /// arrow press. A fresh touch needs only `TouchPointer.deadZone` (8).
    public static let settleDistance: Double = 60

    private var recent: [(time: Double, move: CGVector)] = []
    private var isHeld = false
    private var settlingSince: Double?
    private var settleTravel: Double = 0

    public init() {}

    /// The pointer moved by `move` at `time` because of touch.
    public mutating func recordTouchMove(_ move: CGVector, at time: Double) {
        recent.removeAll { time - $0.time > Self.rewindWindow }
        recent.append((time, move))
    }

    /// An arrow press began at `time`. Returns the move that takes back what touch did in the
    /// last `rewindWindow` seconds. From now until the arrows are released, touch moves nothing.
    public mutating func arrowBegan(at time: Double) -> CGVector {
        isHeld = true
        settlingSince = nil
        var undo = CGVector.zero
        for entry in recent where time - entry.time <= Self.rewindWindow && entry.time <= time {
            undo.dx -= entry.move.dx
            undo.dy -= entry.move.dy
        }
        recent.removeAll()
        return undo
    }

    /// The last held arrow came up at `time`.
    public mutating func arrowsReleased(at time: Double) {
        guard isHeld else { return }
        isHeld = false
        settlingSince = time
        settleTravel = 0
    }

    /// Whether a touch step of (`dx`, `dy`) touch points at `time` may move the pointer: never
    /// while an arrow is held, and within `settleTime` after one only once the touch has
    /// travelled `settleDistance` since it came up.
    public mutating func admits(dx: Double, dy: Double, at time: Double) -> Bool {
        if isHeld { return false }
        guard let since = settlingSince else { return true }
        if time - since > Self.settleTime {
            settlingSince = nil
            return true
        }
        settleTravel += hypot(dx, dy)
        guard settleTravel > Self.settleDistance else { return false }
        settlingSince = nil
        return true
    }
}
