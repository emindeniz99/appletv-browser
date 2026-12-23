//
//  PlayerNotices.swift
//  BrowserCore
//
//  What the native player says over the picture for a few seconds, and the end of the video that
//  waits for one of them. There are two kinds: Undo Skip with its badge, which the viewer can choose,
//  and a line that only tells something. Both show in the same place, and only Undo Skip holds the
//  end. A line once held it too, through a task the two shared, and the film stood still
//  (docs/bugs/2026-12-23-film-stands-still-before-its-end.md). So each has its own text and time here,
//  and the end asks for Undo Skip by name.
//

import Foundation

public struct PlayerNotices: Sendable {
    /// Seconds a notice shows.
    public static let shown = 8.0
    /// The most seconds the end waits, whatever became of the notice it waits for. Longer than a
    /// notice shows, so it ends a wait only when something else failed to.
    public static let longestHold = 10.0
    /// The speed that holds the picture still. Paused or ended, AVKit brings up its transport bar,
    /// which hides the contextual action, and Select plays the video on or again (tvOS 27.2).
    /// AVFoundation plays no sound this slowly.
    public static let holdRate: Float = 0.01

    private struct Notice {
        var text: String
        var until: Double
    }

    private var line: Notice?
    private var undo: Notice?
    /// The end waits: the speed to play on at, and since when.
    private var hold: (rate: Float, since: Double)?
    /// The last skip's notice has held the end already; it does so once.
    private var hasHeldEnd = false

    public init() {}

    // Every `now` is in seconds of one monotonic clock.

    /// A line for the viewer to read. An Undo Skip on screen keeps the place while it shows.
    public mutating func show(line text: String, at now: Double) {
        line = Notice(text: text, until: now + Self.shown)
    }

    /// Something was skipped: `text` names it beside Undo Skip.
    public mutating func offerUndo(_ text: String, at now: Double) {
        undo = Notice(text: text, until: now + Self.shown)
        hasHeldEnd = false
    }

    /// The viewer chose Undo Skip.
    public mutating func undone() { undo = nil }

    public func offersUndo(at now: Double) -> Bool { undo.map { now < $0.until } ?? false }

    /// The badge's text, nil for no badge.
    public func badge(at now: Double) -> String? {
        [undo, line].lazy.compactMap { $0 }.first { now < $0.until }?.text
    }

    /// When the next notice goes, nil when none shows.
    public func nextChange(after now: Double) -> Double? {
        [undo, line].compactMap { $0?.until }.filter { $0 > now }.min()
    }

    /// The end waits now.
    public var isHoldingEnd: Bool { hold != nil }

    /// The video plays at `time` of `duration` at `rate`: whether its end waits from now on, at
    /// `holdRate`, until `releaseEnd` answers. The end closes the player, and many videos end on
    /// their sponsor read (docs/bugs/2026-12-22-sponsor-skip-to-the-end-has-no-undo.md).
    public mutating func holdEnd(time: Double, duration: Double, rate: Float, at now: Double) -> Bool {
        guard offersUndo(at: now), !hasHeldEnd, hold == nil, rate > Self.holdRate,
            time >= duration - SponsorSkipper.lastSecond, time < duration
        else { return false }
        hasHeldEnd = true
        hold = (rate, now)
        return true
    }

    /// The speed the held video plays on at, once: when Undo Skip is no longer offered, the wait has
    /// taken `longestHold`, or the viewer moved the video back. Nil while it waits, and when nothing
    /// is held.
    public mutating func releaseEnd(movedBack: Bool = false, at now: Double) -> Float? {
        guard let hold, movedBack || !offersUndo(at: now) || now - hold.since >= Self.longestHold else { return nil }
        self.hold = nil
        return hold.rate
    }
}
