//
//  PendingPreviews.swift
//  BrowserRemote
//
//  A file from the phone, read and previewed, waiting for its Restore or Add (docs/remote.md,
//  Backup and Restore; Bookmarks on the phone). The app keeps the read file, not its text, until
//  the phone answers, so what waits is bounded here: one per session (a new file replaces it),
//  `maxCount` in all (the newest win), none past `lifetime`, and none once its session ended. A
//  backup is up to 24 MB of JSON, and a paired phone that reconnected in a loop used to leave one
//  per session for ten minutes (the second security review, finding 7, 2026-11-16).
//

import Foundation

public struct PendingPreviews<Value> {
    private struct Entry {
        var id: String
        var value: Value
        var at: Double
    }

    /// How long a preview waits, in seconds.
    public let lifetime: Double
    /// The most previews that wait at once, across every session.
    public let maxCount: Int
    private var entries: [Int: Entry] = [:]

    public init(lifetime: Double, maxCount: Int = 2) {
        self.lifetime = lifetime
        self.maxCount = maxCount
    }

    /// How many wait now.
    public var count: Int { entries.count }

    /// `value`, the file `id` that `session` sent, waits from `now`: it replaces what that session
    /// had, and the oldest of the others go past `maxCount`.
    public mutating func put(_ value: Value, id: String, for session: Int, now: Double) {
        prune(now)
        entries[session] = Entry(id: id, value: value, at: now)
        while entries.count > maxCount, let oldest = entries.min(by: { $0.value.at < $1.value.at })?.key {
            entries[oldest] = nil
        }
    }

    /// The file `id` from `session`, taken out; nil when it is not the one waiting, or went.
    public mutating func take(_ id: String, for session: Int, now: Double) -> Value? {
        prune(now)
        guard let entry = entries[session], entry.id == id else { return nil }
        entries[session] = nil
        return entry.value
    }

    /// What `session` has waiting goes, whatever its id (a new file is on its way, or was not read).
    public mutating func drop(session: Int) {
        entries[session] = nil
    }

    /// The phone cancelled file `id`.
    public mutating func cancel(_ id: String, for session: Int) {
        if entries[session]?.id == id { entries[session] = nil }
    }

    /// Every preview goes (another profile is active).
    public mutating func removeAll() {
        entries = [:]
    }

    private mutating func prune(_ now: Double) {
        entries = entries.filter { now - $0.value.at < lifetime }
    }
}
