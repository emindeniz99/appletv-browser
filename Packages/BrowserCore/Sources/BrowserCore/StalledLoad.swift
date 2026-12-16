//
//  StalledLoad.swift
//  BrowserCore
//
//  A page load that has made no progress for 15 s: the reading pill then says the page is still
//  loading and where Stop is, and says nothing again once the load moves or ends. The owner's pick
//  (2026-12-17) from sofa-tv-browser (`3641a4b`, GPL-3.0, the idea only), which says it of a
//  full-screen video; here it is said of the page, since the native player has its own spinner and
//  its stall watchdog. A page playing media gets no note: a page whose stream keeps its load open
//  is not stuck.
//

import Foundation

public struct StalledLoad: Equatable, Sendable {
    /// How long a load may go without progress before the note shows.
    public static let quietTime: TimeInterval = 15

    private var progress: Double?
    /// When the load last moved, or started.
    private var since: Date?

    public init() {}

    /// The shown tab's load now: whether it is loading and its share done (0 to 1).
    public mutating func observe(isLoading: Bool, progress: Double, now: Date) {
        guard isLoading else {
            self.progress = nil
            since = nil
            return
        }
        // Any change counts: more is progress, less is a new load starting over.
        if self.progress != progress {
            self.progress = progress
            since = now
        }
    }

    /// Whether the note shows at `now`.
    public func isStalled(now: Date, playingMedia: Bool) -> Bool {
        guard let since, !playingMedia else { return false }
        return now.timeIntervalSince(since) >= Self.quietTime
    }

    /// When the load, unchanged, becomes stalled, if that is still to come after `now`.
    public func due(after now: Date) -> Date? {
        guard let since else { return nil }
        let due = since.addingTimeInterval(Self.quietTime)
        return due > now ? due : nil
    }
}
