//
//  PointerClicks.swift
//  BrowserCore
//
//  Click timing for the pointer: which clicks make a double click, and how long a pressed
//  Select holds the pointer still.
//

import CoreGraphics

/// Counts clicks the way a browser sets `detail`: a click within `interval` seconds and
/// `distance` points of the one before is its second click (a double click). The first click is
/// never delayed; only the second learns that it is one.
public struct ClickCounter: Sendable {
    public static let interval: Double = 0.3
    public static let distance: CGFloat = 10

    private var last: (time: Double, point: CGPoint, count: Int)?

    public init() {}

    /// Registers a click at `time` (seconds) and `point` (screen points) and returns its count:
    /// 1, or 2 for the second click of a double click. A third quick click starts over at 1, so
    /// three clicks never make two double clicks.
    public mutating func register(at time: Double, point: CGPoint) -> Int {
        var count = 1
        if let last, last.count == 1, time - last.time <= Self.interval, time >= last.time,
            hypot(point.x - last.point.x, point.y - last.point.y) <= Self.distance
        {
            count = 2
        }
        last = (time, point, count)
        return count
    }

    /// Forgets the last click, so the next one is a first click.
    public mutating func reset() { last = nil }
}

/// Holds the pointer still from the moment Select is pressed until its click has been sent, so
/// a thumb that slides while pressing the clickpad cannot move the click off its target (after
/// Nebula's BrowserRemoteInputController). A freeze that is never released ends by itself after
/// `safety` seconds, so a lost press can never leave the pointer stuck.
public struct PointerFreeze: Sendable {
    public static let safety: Double = 1.2

    private var until: Double?

    public init() {}

    public mutating func freeze(at time: Double) { until = time + Self.safety }

    public mutating func release() { until = nil }

    public func isFrozen(at time: Double) -> Bool {
        guard let until else { return false }
        return time < until
    }
}
