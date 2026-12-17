//
//  RequestRepeats.swift
//  BrowserCore
//
//  The same address asked for again and again by the native player. After a long seek on a film
//  site's stream, AVFoundation asked the browser's loader for the same four I-frame byte ranges
//  about 55 times a second for 40 s while the picture stood still, and with the address log on the
//  loop filled both 128 KB diagnostics files in 20 s
//  (docs/bugs/2026-12-05-film-source-stalls-after-seek.md). The loader counts each address and
//  range here: past `limit` in one second it refuses the request rather than redirect AVFoundation
//  to the server once more, logs the loop once as it starts and once with its count when it ends,
//  and leaves the refused requests out of the address log.
//

public struct RequestRepeats: Sendable {
    /// The time a count covers, in seconds.
    public static let window: Double = 1
    /// Requests for one address and range answered within one `window`. AVFoundation asks for a
    /// segment again after it cancelled one, a few times when seeking; ten a second is a loop.
    public static let limit = 10
    /// A loop has ended once its address has not been asked for this long.
    public static let quiet: Double = 2

    public enum Verdict: Equatable, Sendable {
        /// Answer it as usual.
        case answer
        /// Refuse it: past `limit` this second. `startsLoop` the first time for a loop, to log it.
        case refuse(startsLoop: Bool)
    }

    /// A loop that ended, for its one log line: what was asked for (the caller's label, never the
    /// address), how many times in all from the loop's first second, how many were refused, and
    /// over how long.
    public struct Loop: Equatable, Sendable {
        public var label: String
        public var requests: Int
        public var refused: Int
        public var seconds: Double

        /// The loop's one line in the diagnostics log, with its count and no address.
        public var logLine: String {
            "Native player loader: the same \(label) was asked for \(requests) times in \(Int(seconds.rounded(.up))) s; "
                + "\(refused) refused"
        }
    }

    /// The line logged once when a loop starts.
    public static func startLine(label: String) -> String {
        "Native player loader: the same \(label) asked for more than \(limit) times in a second; "
            + "refusing the repeats until it slows"
    }

    private struct Entry {
        var label: String
        var windowStart: Double
        var inWindow: Int
        /// Since the start of the window that turned into a loop.
        var loop: (start: Double, requests: Int, refused: Int)?
        var last: Double
    }

    private var entries: [String: Entry] = [:]
    /// Loops that went quiet and came back, kept for `ended`.
    private var finished: [Loop] = []

    public init() {}

    /// A request for `key` (the address and the range) at `now`, in seconds of a monotonic clock.
    public mutating func record(_ key: String, label: String, at now: Double) -> Verdict {
        var entry =
            entries[key] ?? Entry(label: label, windowStart: now, inWindow: 0, loop: nil, last: now)
        if let loop = entry.loop, now - entry.last >= Self.quiet {
            // A loop that went quiet and came back is a new one; `ended` reports the old one.
            finished.append(
                Loop(
                    label: entry.label, requests: loop.requests, refused: loop.refused,
                    seconds: entry.last - loop.start))
            entry.loop = nil
        }
        if now - entry.windowStart >= Self.window {
            entry.windowStart = now
            entry.inWindow = 0
        }
        entry.inWindow += 1
        entry.last = now
        let verdict: Verdict
        if entry.inWindow > Self.limit {
            let starts = entry.loop == nil
            // The window's answered requests belong to the loop too.
            if starts { entry.loop = (entry.windowStart, Self.limit, 0) }
            verdict = .refuse(startsLoop: starts)
        } else {
            verdict = .answer
        }
        if var loop = entry.loop {
            loop.requests += 1
            if case .refuse = verdict { loop.refused += 1 }
            entry.loop = loop
        }
        entries[key] = entry
        prune(at: now)
        return verdict
    }

    /// Loops that have ended by `now` (quiet for `quiet` seconds), each once; every loop when
    /// `now` is nil (the player closed).
    public mutating func ended(at now: Double?) -> [Loop] {
        var done = finished
        finished = []
        for (key, entry) in entries {
            guard let loop = entry.loop, now.map({ $0 - entry.last >= Self.quiet }) ?? true else { continue }
            done.append(
                Loop(
                    label: entry.label, requests: loop.requests, refused: loop.refused,
                    seconds: entry.last - loop.start))
            entries[key]?.loop = nil
        }
        return done
    }

    /// Forgets addresses whose count is over and that are in no loop, so a film's hundreds of
    /// segments do not pile up.
    private mutating func prune(at now: Double) {
        guard entries.count > 64 else { return }
        entries = entries.filter { $0.value.loop != nil || now - $0.value.windowStart < Self.window }
    }
}
