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
    /// The error's own description, in the system's language.
    public var reason: String
    /// The host the video came from, or empty when it has none.
    public var host: String

    public init(reason: String, url: URL?) {
        self.reason = reason
        host = url?.host() ?? ""
    }

    /// The alert's message: the reason, then the host on its own line.
    public var message: String {
        host.isEmpty ? reason : "\(reason)\n\(host)"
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
