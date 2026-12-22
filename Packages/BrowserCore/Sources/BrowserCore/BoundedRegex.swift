//
//  BoundedRegex.swift
//  BrowserCore
//
//  A regular expression from a downloaded filter list, which must not be able to hang the app: a
//  short one (`(a+)+$`) can take a backtracking engine years on one address. ICU reports its
//  progress every few thousand steps when asked (`.reportProgress`), and stops when told to, so a
//  test ends within `limit` of processor time whatever the pattern. Swift's own Regex and
//  JavaScriptCore have no such stop (docs/research/2026-12-22-removeparam-and-redirect.md).
//

import Foundation
import Synchronization

public final class BoundedRegex: Sendable {
    /// Processor time one test may take. An ordinary pattern on an address takes well under a tenth
    /// of a millisecond, and never reaches the first report.
    public static let limit: Duration = .milliseconds(10)
    static let maxPatternBytes = 1024
    /// A longer text is not tried.
    static let maxTextLength = 4096

    private let regex: NSRegularExpression
    private let overran = Mutex(false)

    /// Nil for a pattern ICU cannot compile, or one too long.
    public init?(_ pattern: String, ignoresCase: Bool = false) {
        guard pattern.utf8.count <= Self.maxPatternBytes,
            let regex = try? NSRegularExpression(pattern: pattern, options: ignoresCase ? [.caseInsensitive] : [])
        else { return nil }
        self.regex = regex
    }

    /// Whether a test ran past `limit`. The pattern is not tried again, so it costs its limit once
    /// and not at every page.
    public var isStopped: Bool { overran.withLock { $0 } }

    /// Whether the pattern is found in `text`. Nil when nobody knows: the test took longer than
    /// `limit`, now or before, or was still running at `deadline` (`threadTime`), which one
    /// caller's tests share, or `text` is too long to try.
    public func matches(_ text: String, deadline: Duration = .seconds(1 << 40)) -> Bool? {
        let start = Self.threadTime()
        guard !isStopped, start < deadline, text.utf16.count <= Self.maxTextLength else { return nil }
        var found: Bool? = false
        regex.enumerateMatches(
            in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)
        ) { result, _, stop in
            if result != nil {
                found = true
                stop.pointee = true
                return
            }
            let now = Self.threadTime()
            if now - start > Self.limit {
                overran.withLock { $0 = true }
                found = nil
                stop.pointee = true
            } else if now > deadline {
                found = nil
                stop.pointee = true
            }
        }
        return found
    }

    /// The processor time this thread has used: a test is not charged for the time the system
    /// spent on something else.
    static func threadTime() -> Duration {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return .seconds(time.tv_sec) + .nanoseconds(time.tv_nsec)
    }
}
