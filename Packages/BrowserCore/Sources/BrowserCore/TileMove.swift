//
//  TileMove.swift
//  BrowserCore
//
//  Move on a grid of site tiles (DESIGN.md, The start page: Edit in place; Bookmarks), as the Apple
//  TV Home Screen rearranges apps: the held tile lifts and the tiles jiggle, Left, Right, Up and
//  Down (pressed or swiped) carry it one cell across the grid and its rows, and Select or Back
//  drops it where it is. The app writes each step to the store, so the others make room as it
//  passes; `TileMove` says where a step goes, `TileJiggle` how a tile shakes meanwhile.
//

import Foundation

public struct TileMove: Equatable, Sendable {
    public enum Heading: Equatable, Sendable { case left, right, up, down }

    public let id: UUID
    /// The place it was lifted from, in the grid's reading order.
    public let origin: Int

    public init(id: UUID, origin: Int) {
        self.id = id
        self.origin = origin
    }

    /// The place one cell `heading` of `position`, in a grid of `count` tiles laid out `columns` to a
    /// row in reading order; nil at an edge, where nothing moves. Left and Right stay in the row, as
    /// the focus engine does: the first column goes no further left and the last no further right.
    /// Down onto a shorter last row lands on its last tile, the nearest one below.
    public static func target(from position: Int, heading: Heading, columns: Int, count: Int) -> Int? {
        guard columns > 0, count > 1, (0..<count).contains(position) else { return nil }
        let column = position % columns
        switch heading {
        case .left:
            return column == 0 ? nil : position - 1
        case .right:
            return column == columns - 1 || position == count - 1 ? nil : position + 1
        case .up:
            return position < columns ? nil : position - columns
        case .down:
            let lastRow = (count - 1) / columns
            return position / columns == lastRow ? nil : min(position + columns, count - 1)
        }
    }

    /// One place earlier or later in reading order (`delta` -1 or 1), across rows: VoiceOver's and
    /// the phone's Move Left and Move Right, which cannot press arrows. Nil past either end.
    public static func step(from position: Int, by delta: Int, count: Int) -> Int? {
        let next = position + delta
        guard (0..<count).contains(position), (0..<count).contains(next), next != position else { return nil }
        return next
    }
}

/// The jiggle of the tiles while one is carried. tvOS publishes no numbers for its Home Screen's
/// jiggle and none were found for it; these are iOS SpringBoard's as reverse-engineered and
/// published (docs/roadmap/done/2026-11-15-rearrange-like-home-screen.md): a rotation of ±0.03525565
/// radians (about 2°) and a 1-point shake, a 0.25 s cycle, linear between keyframes, each tile
/// starting at its own point in the cycle so they do not move in step. Under Reduce Motion
/// nothing jiggles (`MotionPolicy`).
public enum TileJiggle {
    /// Radians either side of upright.
    public static let angle = 0.03525565
    /// Seconds per cycle.
    public static let period = 0.25
    /// The shake's keyframes in points, over one cycle, as SpringBoard's.
    static let shake: [(x: Double, y: Double)] = [(-1, -1), (0, 0), (-1, 0), (0, -1), (-1, -1)]

    /// Where in the cycle a tile starts: 0 to 0.24 s, fixed per tile so a redraw does not restart it.
    public static func phase(for id: UUID) -> Double {
        let byte = withUnsafeBytes(of: id.uuid) { $0[15] }
        return Double(byte % 25) / 100
    }

    /// The tile's turn (radians) and shake (points) at `time` seconds; none under Reduce Motion.
    public static func pose(at time: Double, phase: Double, reduceMotion: Bool) -> (
        angle: Double, x: Double, y: Double
    ) {
        guard !reduceMotion else { return (0, 0, 0) }
        var t = (time + phase).truncatingRemainder(dividingBy: period) / period
        if t < 0 { t += 1 }
        // The turn: -angle, +angle, -angle over one cycle.
        let turn = t < 0.5 ? -angle + 4 * angle * t : 3 * angle - 4 * angle * t
        let segments = Double(shake.count - 1)
        let index = min(Int(t * segments), shake.count - 2)
        let local = t * segments - Double(index)
        let a = shake[index]
        let b = shake[index + 1]
        return (turn, a.x + (b.x - a.x) * local, a.y + (b.y - a.y) * local)
    }
}
