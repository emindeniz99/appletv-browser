//
//  SaveSchedule.swift
//  BrowserCore
//
//  When to write something that changes in bursts (the tab session). A save waits for a short
//  pause, so a burst writes once, but never longer than `maxWait` after the first unsaved
//  change: a page that keeps changing (a slideshow, a feed that rewrites its address) would
//  otherwise put the save off for as long as it runs.
//

import Foundation

public struct SaveSchedule: Sendable {
    /// The pause after the last change before saving.
    public let delay: TimeInterval
    /// The longest a change waits, however many follow it.
    public let maxWait: TimeInterval
    /// The first change not yet saved.
    public private(set) var dirtySince: Date?

    public init(delay: TimeInterval, maxWait: TimeInterval) {
        self.delay = delay
        self.maxWait = maxWait
    }

    /// Records a change at `now` and returns when to save.
    public mutating func changed(at now: Date) -> Date {
        let first = dirtySince ?? now
        dirtySince = first
        return min(now.addingTimeInterval(delay), first.addingTimeInterval(maxWait))
    }

    /// The changes are written.
    public mutating func saved() {
        dirtySince = nil
    }
}
