//
//  PlaybackResume.swift
//  BrowserCore
//
//  Where to pick a video up again. When the native player closes before the end, the browser
//  remembers the position for that video on that page (BrowserStore keeps it, in Caches, for
//  normal tabs only); when the same video opens again from its start, the player starts there.
//

import Foundation

public enum PlaybackResume {
    /// The store keeps the positions of this many videos, the newest; older ones go.
    public static let maxEntries = 500
    /// Past this share of its duration a video counts as watched, and its position goes.
    public static let finishedFraction = 0.95
    /// A position before this many seconds is not worth offering, and a page video already
    /// past it did not open "from the start".
    public static let minimumPosition: Double = 5

    /// The key of one video on one page: the page address as history compares it (without a
    /// fragment), and the video's source as it stays from one visit to the next
    /// (`sourceIdentity`). Nil without a page address.
    ///
    /// The page address keeps its query, so YouTube's watch pages (`?v=…`) stay apart although
    /// every one of their files is `/videoplayback` on googlevideo.com. Two videos on one page
    /// whose sources differ only in the query share a position.
    public static func key(pageURL: URL?, videoURL: URL) -> String? {
        guard let pageURL else { return nil }
        return "\(withoutFragment(pageURL).normalizedForComparison)\n\(sourceIdentity(videoURL))"
    }

    /// A video source without what changes on every visit: the query (signed tokens, expiry
    /// times), the fragment (a media fragment like `#t=30` only moves the start), the port and
    /// the host within its site (googlevideo.com serves from rotating `rr3---sn-….googlevideo.com`
    /// hosts). What stays is the site (`MediaRequest.site(of:)`) and the path.
    static func sourceIdentity(_ url: URL) -> String {
        let site = url.host().map { MediaRequest.site(of: $0) } ?? ""
        let path = url.path(percentEncoded: true)
        return site + (path.isEmpty ? "/" : path)
    }

    /// What to do with the saved position when the player closes at `time` of `duration`.
    public enum Closing: Equatable, Sendable {
        /// Remember `time`.
        case save(Double)
        /// Forget the video: it was watched to the end (past `finishedFraction`), barely started,
        /// or is a live stream with no duration to come back to.
        case remove
        /// Leave what is saved: the player never learned a usable time.
        case keep
    }

    public static func closing(time: Double?, duration: Double?) -> Closing {
        guard let time, time.isFinite, time >= 0 else { return .keep }
        guard let duration, duration.isFinite, duration > 0 else { return .remove }
        if time >= duration * finishedFraction || time < minimumPosition { return .remove }
        return .save(time)
    }

    /// Where the player should start instead of the page's own position, or nil to start where
    /// the page video is. Only a video that opens from its start resumes: one the page has
    /// already played into keeps the page's time.
    public static func resumeTime(saved: Double?, pageStart: Double, duration: Double?) -> Double? {
        guard let saved, saved.isFinite, saved >= minimumPosition, pageStart < minimumPosition else { return nil }
        if let duration, duration.isFinite, duration > 0, saved >= duration * finishedFraction { return nil }
        return saved
    }

    /// While the native player plays, the position is saved every `Checkpoints.interval` seconds
    /// too, so a crash or a kill of the app keeps it (after Nebula's 10 s save).
    public struct Checkpoints: Sendable {
        /// Seconds of playback between saves.
        public static let interval: Double = 10
        /// The wall-clock time of the last save, or of the start of playback before the first.
        private var last: Double?

        public init() {}

        /// Called with each time sample: the position to save now, or nil. Nothing is saved while
        /// paused, sooner than `interval` after playback started or the last save, or when closing
        /// the player at this point would not save either (`closing`): the first seconds, the
        /// last 5 % and live streams. A save never removes what is already stored.
        public mutating func position(at wall: Double, time: Double, duration: Double?, isPlaying: Bool) -> Double? {
            guard isPlaying else { return nil }
            guard let last else {
                self.last = wall
                return nil
            }
            guard wall - last >= Self.interval else { return nil }
            self.last = wall
            guard case .save(let position) = PlaybackResume.closing(time: time, duration: duration) else { return nil }
            return position
        }
    }

    private static func withoutFragment(_ url: URL) -> URL {
        guard url.fragment != nil, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        components.fragment = nil
        return components.url ?? url
    }
}

/// A video to pick up again, as the start page's Continue Watching row shows it.
public struct WatchEntry: Identifiable, Equatable, Sendable {
    /// `PlaybackResume.key` of the video.
    public let key: String
    /// The page the video plays on.
    public let page: URL
    public let title: String
    /// Where it stopped and how long it is, in seconds.
    public let position: Double
    public let duration: Double
    public let updated: Date

    public var id: String { key }

    public init(key: String, page: URL, title: String, position: Double, duration: Double, updated: Date) {
        self.key = key
        self.page = page
        self.title = title
        self.position = position
        self.duration = duration
        self.updated = updated
    }

    /// How much has been watched, from 0 to 1.
    public var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, position / duration))
    }

    /// The time left, rounded up to a whole minute, at least one.
    public var minutesLeft: Int {
        max(1, Int(saturating: (max(0, duration - position) / 60).rounded(.up)))
    }
}
