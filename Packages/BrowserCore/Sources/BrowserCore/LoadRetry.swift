import Foundation

/// When the browser's loader asks again for a playlist, a key or an initialization section that
/// failed, before it fails AVFoundation's request.
///
/// A playlist or a key that answers 503 once, or a connection that drops on it, ended the whole
/// video: AVFoundation fails the item at the first failed request the loader passes on, and the
/// player's ladder then starts the item over (`PlaybackRecovery`). Players that ride out such
/// blips retry the request itself first: hls.js asks for a playlist or a key up to twice more,
/// ExoPlayer three times with a growing wait
/// (docs/research/2026-12-13-player-error-recovery.md, gap 3).
public enum LoadRetry {
    /// How many times one request is asked again.
    public static let maxRetries = 2

    /// Statuses that may pass: a timeout, too early, rate limited, and the server-side failures
    /// of a busy or restarting host. 401, 403, 404 and 410 are answers, not blips.
    public static let passingStatuses: Set<Int> = [408, 425, 429, 500, 502, 503, 504]

    /// Connection failures that may pass.
    public static let passingErrors: Set<URLError.Code> = [
        .timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet, .cannotFindHost,
        .dnsLookupFailed,
    ]

    /// The seconds to wait before the `attempt`th retry (from 0), or nil to fail now: retries are
    /// spent, or the failure is no blip. A `Retry-After` within `SegmentRetry.maxWait` is waited
    /// for; one beyond it fails at once. Otherwise 1 s, then 2 s.
    public static func delay(
        attempt: Int, status: Int?, error: URLError.Code?, retryAfter: String?, now: Date
    ) -> TimeInterval? {
        guard attempt < maxRetries else { return nil }
        let backoff = TimeInterval(1 << attempt)
        if let status {
            guard passingStatuses.contains(status) else { return nil }
            guard let retryAfter, !retryAfter.isEmpty else { return backoff }
            // SegmentRetry reads the header the same way; it takes only 429 and 503.
            return SegmentRetry.delay(status: 503, retryAfter: retryAfter, now: now)
        }
        guard let error, passingErrors.contains(error) else { return nil }
        return backoff
    }
}
