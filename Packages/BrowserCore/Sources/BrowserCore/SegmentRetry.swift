import Foundation

/// How long the native player waits before playing on after a segment's host said "later".
///
/// AVFoundation fetches a stream's segments itself (the loader can only redirect them) and ends
/// playback at the first one refused. A host on its own has no other host to move to
/// (`SegmentMirrors`), but a 429 (rate limited) or a 503 (busy, often during a deploy) passes:
/// `Retry-After` says when. The loader asks the refusing segment again, waits what this says, and
/// the player plays on from where it stopped. A wait longer than `maxWait` is not worth a frozen
/// picture, so it fails, and the alert says what the server answered
/// (docs/bugs/2026-12-13-segment-mirror-rate-limited.md).
public enum SegmentRetry {
    /// The longest wait the player sits through before it fails.
    public static let maxWait: TimeInterval = 10

    /// The wait when the server says "later" without saying when, or in a form not understood.
    public static let defaultWait: TimeInterval = 1

    /// How many times one player plays on after a refusal before it fails.
    public static let maxRetries = 3

    /// Whether `status` says "later": 429 or 503.
    public static func isLater(status: Int?) -> Bool { status == 429 || status == 503 }

    /// The seconds to wait before asking again, or nil when the answer is a failure: not a 429 or a
    /// 503, or a `Retry-After` beyond `maxWait`. `retryAfter` is the header's value: seconds, or an
    /// HTTP date.
    public static func delay(status: Int?, retryAfter: String?, now: Date) -> TimeInterval? {
        guard isLater(status: status) else { return nil }
        let value = retryAfter?.trimmingCharacters(in: .whitespaces) ?? ""
        let wait: TimeInterval
        if let seconds = Int(value), seconds >= 0 {
            wait = TimeInterval(seconds)
        } else if let date = httpDate(value) {
            wait = max(0, date.timeIntervalSince(now))
        } else {
            wait = defaultWait
        }
        return wait <= maxWait ? wait : nil
    }

    /// A `Retry-After` for the log: the seconds, or what kind of text it was, never a server's own
    /// words (docs/bugs/2026-12-22-playlist-tag-names-reach-the-log.md).
    public static func forLog(retryAfter: String) -> String {
        let value = retryAfter.trimmingCharacters(in: .whitespaces)
        if let seconds = Int(value) { return "\(seconds) s" }
        return httpDate(value) == nil ? "unreadable" : "a date"
    }

    /// An HTTP date (RFC 9110's IMF-fixdate), nil for anything else.
    private static func httpDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.date(from: text)
    }
}
