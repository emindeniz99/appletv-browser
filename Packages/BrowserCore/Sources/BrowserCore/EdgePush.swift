//
//  EdgePush.swift
//  BrowserCore
//
//  Scroll at Screen Edges for the phone's touchpad (owner, 2026-11-08: "like the remote"). With
//  the Siri Remote a finger resting on the touch surface while the pointer is at an edge keeps
//  the page scrolling (docs/remote-controls.md, Touch rest). The phone sends pointer moves only
//  while its finger moves, so there is no rest to see: here the moves that push the pointer
//  against an edge build up a push on that axis, and while pushes keep coming the page scrolls
//  that way, faster the further the pointer has been pushed past the edge. A move away from the
//  edge, or no push for `holdTime`, ends it. The phone's screen does not change.
//

import CoreGraphics
import Foundation

public struct EdgePush: Sendable, Equatable {
    /// How close to an edge the pointer must be, as the remote's rule (BrowserViewController).
    public static let margin: CGFloat = 70
    /// The push, in points past the edge, at which scrolling reaches full speed.
    public static let fullPush: CGFloat = 240
    /// How long scrolling goes on after the last push toward the edge.
    public static let holdTime: TimeInterval = 0.3
    /// The share of full speed a first push gets, so a short nudge still moves the page.
    public static let startShare: CGFloat = 0.2

    /// Points pushed past each edge since the push began: negative is left or up.
    public private(set) var push = CGVector.zero
    private var lastPush: TimeInterval = -.infinity

    public init() {}

    /// A pointer move from the phone: `pointer` is where the pointer was before it, `delta` the
    /// move, `bounds` the screen. A move toward an edge the pointer is near adds to that axis'
    /// push; a move the other way ends it.
    public mutating func move(from pointer: CGPoint, by delta: CGVector, in bounds: CGRect, at now: TimeInterval) {
        push.dx = Self.next(push.dx, move: delta.dx, near: Self.edge(pointer.x, bounds.minX, bounds.maxX))
        push.dy = Self.next(push.dy, move: delta.dy, near: Self.edge(pointer.y, bounds.minY, bounds.maxY))
        if push != .zero { lastPush = now }
    }

    /// The scroll for a frame of `dt` seconds at `now`, at most `maxSpeed` points a second on an
    /// axis (the remote's edge speed). Zero, and the push forgotten, once pushes stopped coming
    /// or the pointer left the edge.
    public mutating func scroll(
        at now: TimeInterval, dt: TimeInterval, pointer: CGPoint, in bounds: CGRect,
        maxSpeed: CGFloat
    ) -> CGVector {
        guard now - lastPush <= Self.holdTime else {
            push = .zero
            return .zero
        }
        if Self.edge(pointer.x, bounds.minX, bounds.maxX) != Int(push.dx.sign == .minus ? -1 : 1) { push.dx = 0 }
        if Self.edge(pointer.y, bounds.minY, bounds.maxY) != Int(push.dy.sign == .minus ? -1 : 1) { push.dy = 0 }
        return CGVector(dx: Self.speed(push.dx, maxSpeed) * dt, dy: Self.speed(push.dy, maxSpeed) * dt)
    }

    /// -1 near the low edge, 1 near the high one, 0 between.
    static func edge(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> Int {
        if value <= low + margin { return -1 }
        if value >= high - margin { return 1 }
        return 0
    }

    private static func next(_ push: CGFloat, move: CGFloat, near edge: Int) -> CGFloat {
        guard edge != 0, move != 0 else { return move == 0 ? push : 0 }
        // Toward the edge adds; away from it ends the push.
        guard (move < 0) == (edge < 0) else { return 0 }
        let total = push + move
        return max(-fullPush, min(fullPush, total))
    }

    private static func speed(_ push: CGFloat, _ maxSpeed: CGFloat) -> CGFloat {
        guard push != 0 else { return 0 }
        let share = startShare + (1 - startShare) * min(1, abs(push) / fullPush)
        return (push < 0 ? -1 : 1) * maxSpeed * share
    }
}
