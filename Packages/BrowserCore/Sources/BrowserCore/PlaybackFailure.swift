//
//  PlaybackFailure.swift
//  BrowserCore
//
//  What the native player tells the user when AVPlayer cannot play a video: the error and the
//  host it came from. A failure can arrive before the player is on screen, and an alert
//  presented on a player that is still animating in is lost, so it waits until the player shows
//  (after Eugene's AppleTVBrowser, `pendingFailureError` in its video playback coordinator).
//

import Foundation

public struct PlaybackFailure: Equatable, Sendable {
    /// The error the native player's loader fails a request with after a server answered
    /// `status` (nil: no answer): 404 and 410 apart, as HLS treats a 404 as temporary and a 410
    /// as permanent.
    public static func loaderError(status: Int?) -> URLError {
        let code: URLError.Code =
            switch status {
            case 404?: .fileDoesNotExist
            case 410?: .resourceUnavailable
            case 401?, 403?: .noPermissionsToReadFile
            default: .badServerResponse
            }
        return URLError(code)
    }

    /// The error's own description, in the system's language.
    public var reason: String
    /// The host the video came from, or empty when it has none.
    public var host: String
    /// The HTTP status a server answered, when AVFoundation's error names one (`httpStatus`).
    public var status: Int?
    /// The host whose server answered `status`, when the player knows it: a segment's host, which
    /// may not be the video's own.
    public var failingHost: String?

    public init(reason: String, url: URL?, status: Int? = nil, failingHost: String? = nil) {
        self.reason = reason
        host = url?.host() ?? ""
        self.status = status
        self.failingHost = failingHost
    }

    /// The alert's message: the reason, then the host on its own line.
    public var message: String {
        host.isEmpty ? reason : "\(reason)\n\(host)"
    }

    /// The message with `statusLine` (what the server answered, in the viewer's language) after
    /// the reason, and the host that answered in place of the video's.
    public func message(statusLine: String?) -> String {
        guard let statusLine else { return message }
        let shown = failingHost ?? host
        return shown.isEmpty ? "\(reason)\n\(statusLine)" : "\(reason)\n\(statusLine)\n\(shown)"
    }

    /// The HTTP status AVFoundation's texts name: `HTTP 429: (unhandled)` in a CoreMedia error's
    /// description or an error log event's comment. A failed segment reaches the player as a
    /// generic URL error (`-1008` for 429, `-1100` for 404) wrapping one of these.
    public static func httpStatus(in texts: [String]) -> Int? {
        for text in texts {
            var rest = text[...]
            while let found = rest.range(of: "HTTP ") {
                let digits = rest[found.upperBound...].prefix(while: \.isNumber)
                if digits.count == 3, let status = Int(digits), (100..<600).contains(status) { return status }
                rest = rest[found.upperBound...]
            }
        }
        return nil
    }

    /// Holds a failure until the player is on screen, and lets one alert through per session:
    /// AVPlayer can report the same failure as the item's status and again as a failure to play
    /// to the end.
    public struct Pending: Sendable {
        private var isVisible = false
        private var held: PlaybackFailure?
        private var hasShown = false

        public init() {}

        /// A failure arrived: returns it when it should show now, or nil when it waits for the
        /// player or one was already shown.
        public mutating func failed(_ failure: PlaybackFailure) -> PlaybackFailure? {
            guard !hasShown else { return nil }
            guard isVisible else {
                if held == nil { held = failure }
                return nil
            }
            hasShown = true
            return failure
        }

        /// The player is on screen: returns the failure that waited for it, if any.
        public mutating func playerAppeared() -> PlaybackFailure? {
            isVisible = true
            guard let held, !hasShown else { return nil }
            hasShown = true
            self.held = nil
            return held
        }

        /// The viewer chose Play Without Checking: the same video plays again in the same player,
        /// and a failure of that try gets its own alert, once, as the first did.
        public mutating func retried() {
            hasShown = false
            held = nil
        }
    }

    /// Whether Can't Play This Video offers Play Without Checking: a video the browser's loader
    /// loaded (Check Video Streams on) plays once with AVFoundation's own loading. Never after the
    /// loader refused something the stream named (an address that is not http(s), a redirect to
    /// one, a playlist in a file's place, a playlist it could not read the same way AVFoundation
    /// would): for those, playing without the check is the attack the check stops
    /// (docs/engine.md, "Check Video Streams").
    public static func offersPlayWithoutChecking(loaderUsed: Bool, loaderRefused: Bool) -> Bool {
        loaderUsed && !loaderRefused
    }
}
