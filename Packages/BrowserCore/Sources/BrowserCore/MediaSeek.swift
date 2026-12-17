//
//  MediaSeek.swift
//  BrowserCore
//
//  Skipping a video back or forward by a step, as Apple's TV app does with a click on the
//  clickpad's left or right edge: Left and Right over a page's video in full screen (C19), and the
//  native player's Back 10 Seconds and Forward 10 Seconds buttons (C12), and Siri's and Control
//  Center's skip and seek commands over a page's media (C18, `RemoteSeek`). The step stays within
//  what the video can reach: 0 to its duration, or for a live stream, which has no duration, only
//  the range it can seek in, and nothing when it has none.
//

import Foundation

public enum MediaSeek {
    /// The TV app's skip, and AVKit's own Left and Right in the native player.
    public static let step: Double = 10

    /// A span of the media that can be reached by seeking (`HTMLMediaElement.seekable`,
    /// `AVPlayerItem.seekableTimeRanges`), in seconds.
    public struct Range: Equatable, Sendable {
        public var start: Double
        public var end: Double

        public init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }
    }

    /// Where a video stands, as the page or the player reports it.
    public struct State: Equatable, Sendable {
        public var time: Double
        /// Nil while unknown and for a live stream.
        public var duration: Double?
        public var seekable: [Range]
        /// The video's area on screen in CSS pixels squared: among frames that each answer, the
        /// largest is the one full screen shows.
        public var area: Double

        public init(time: Double, duration: Double?, seekable: [Range] = [], area: Double = 0) {
            self.time = time
            self.duration = duration
            self.seekable = seekable
            self.area = area
        }

        /// The page script's answer (`PageScripts.screenVideo`): `{"time": 12.5, "duration": 30,
        /// "seekable": [[0, 30]], "area": 2073600}`, with a duration of null (or not finite) for a
        /// live stream. Nil for anything else, an empty answer included: no video.
        public init?(json: String?) {
            guard let data = json?.data(using: .utf8),
                let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                let time = (object["time"] as? NSNumber)?.doubleValue, time.isFinite
            else { return nil }
            let duration = (object["duration"] as? NSNumber)?.doubleValue
            let ranges = (object["seekable"] as? [[NSNumber]] ?? []).compactMap { pair -> Range? in
                guard pair.count == 2 else { return nil }
                let start = pair[0].doubleValue
                let end = pair[1].doubleValue
                return start.isFinite && end.isFinite && end >= start ? Range(start: start, end: end) : nil
            }
            let area = (object["area"] as? NSNumber)?.doubleValue ?? 0
            self.init(
                time: time, duration: duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }, seekable: ranges,
                area: area.isFinite ? area : 0)
        }
    }

    /// The time a skip of `seconds` (negative goes back) lands on, or nil when the video cannot
    /// move that way: already at 0 or at its end, or a live stream with nothing to seek in.
    ///
    /// - A video with a duration stays within 0 and its duration: a skip near the end goes to the
    ///   end, as the TV app's does.
    /// - A live stream (no duration) stays within the span its seekable ranges cover, from the
    ///   first start to the last end; with none, it does not move at all, since setting its time
    ///   would only make the player jump or stall.
    public static func target(_ state: State, by seconds: Double) -> Double? {
        guard state.time.isFinite, seconds.isFinite, seconds != 0 else { return nil }
        let low: Double
        let high: Double
        if let duration = state.duration {
            low = 0
            high = duration
        } else {
            guard let first = state.seekable.map(\.start).min(), let last = state.seekable.map(\.end).max(),
                last > first
            else { return nil }
            low = first
            high = last
        }
        let target = min(max(state.time + seconds, low), high)
        // Less than a frame away: at an end already, nothing to do.
        return abs(target - state.time) < 0.01 ? nil : target
    }

    /// A live stream's newest reachable second (the end of its last seekable range), to say how far
    /// behind live a skip left it; nil for a video with a duration or nothing to seek in.
    public static func liveEdge(_ state: State) -> Double? {
        state.duration == nil ? state.seekable.map(\.end).max() : nil
    }

    /// Where a live stream resumes after a pause, nil to stay: a sliding window moves on while the
    /// player is paused, and AVFoundation then plays on from data it still holds, behind the window
    /// and never catching up (the research note's probe resumed 23 s behind live). A position
    /// outside the window, or within `margin` seconds of its start, goes to `liveOffset` seconds
    /// before the live edge, as hls.js does when its position falls out of the window
    /// (docs/research/2026-12-13-player-error-recovery.md, gap 4). A window long enough to rewind
    /// in (DVR) keeps a position well inside it. AVFoundation may report a paused short window as
    /// one point (start and end the same): the position is then before it.
    public static func liveResume(_ state: State, margin: Double = 10, liveOffset: Double = 6) -> Double? {
        guard state.duration == nil, let start = state.seekable.map(\.start).min(),
            let edge = state.seekable.map(\.end).max(), edge >= start, state.time < start + margin
        else { return nil }
        return max(start, edge - liveOffset)
    }

    /// What Left or Right does over a page's video in full screen: skip back or forward by
    /// `step`, unless the arrows are what moves the pointer (Click Only, Drag mode), where they
    /// keep that job. Up and Down keep theirs. Nil when the arrow keeps its page action.
    public static func arrowSkip(_ direction: LinkDirection?, arrow: ArrowPress, videoFullScreen: Bool) -> Double? {
        // In Keyboard mode the site's own player takes the arrows, as it would from a keyboard.
        guard videoFullScreen, arrow != .movePointer, arrow != .sendKey else { return nil }
        switch direction {
        case .left: return -step
        case .right: return step
        default: return nil
        }
    }

    /// A held Left or Right over a full-screen video (owner, 2026-11-16): one skip at the press,
    /// then another every `interval` while it is held. The hold ends at the release, and when a
    /// step could not move the video (either end, or a live stream's live edge: `target` is nil).
    /// A step that comes due while the one before is still being applied waits for it, so the
    /// steps never pile up.
    public struct HeldSkip: Equatable, Sendable {
        /// About as often as the toast can be read; the TV app's own scan speeds up instead.
        public static let interval: Double = 0.5

        /// Seconds each step moves (negative goes back).
        public let seconds: Double
        /// When the last step was taken, in the clock the caller uses.
        public private(set) var last: Double
        public private(set) var isEnded = false

        /// The press began at `now` and took the first step there.
        public init(seconds: Double, at now: Double) {
            self.seconds = seconds
            last = now
        }

        /// The seconds to skip now, or nil: not due yet, a step still being applied (`busy`), or
        /// ended.
        public mutating func step(at now: Double, busy: Bool) -> Double? {
            guard !isEnded, !busy, now - last >= Self.interval else { return nil }
            last = now
            return seconds
        }

        /// The release, or a step that could not move the video: no more steps.
        public mutating func end() { isEnded = true }
    }

    /// A skip or seek that Siri or Control Center sent to the page's media (C18). tvOS sends it to
    /// WebKit's Now Playing player, and WebKit calls the page's media session handler for
    /// `seekforward`, `seekbackward` or `seekto`. The browser sets those handlers, since tvOS
    /// 27.2's WebKit drops the command when the page has a handler for another action (the
    /// browser's own play and pause ones) and none for this one (simulator, 2026-11-16).
    public enum RemoteSeek: Equatable, Sendable {
        /// Seconds forward (negative: back).
        case skip(Double)
        /// A position in seconds.
        case seekTo(Double)

        /// The skip WebKit offers MediaRemote, and so what the TV shows and Siri sends when no
        /// interval is named: WebKit's `kMRMediaRemoteOptionSkipInterval` of 15 s, and its own
        /// default for a command that comes without one.
        public static let defaultSkip: Double = 15

        /// The handler's action and its details (`seekOffset`, `seekTime`), as the page script
        /// passes them on; nil for another action, or a `seekto` without a usable time.
        public init?(action: String, offset: Double?, time: Double?) {
            let offset = offset.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? Self.defaultSkip
            switch action {
            case "seekforward": self = .skip(offset)
            case "seekbackward": self = .skip(-offset)
            case "seekto":
                guard let time, time.isFinite else { return nil }
                self = .seekTo(time)
            default: return nil
            }
        }
    }

    /// Where a Siri or Control Center command lands, by the same rule as a skip on the remote
    /// (`target`): within 0 and the duration, a live stream within what it can seek in. Nil when
    /// the video stays where it is.
    public static func target(_ state: State, for command: RemoteSeek) -> Double? {
        switch command {
        case .skip(let seconds): target(state, by: seconds)
        case .seekTo(let time): target(state, by: time - state.time)
        }
    }

    /// A position as the TV shows one: "0:42", "12:05", "1:02:03".
    public static func clock(_ seconds: Double) -> String {
        let total = seconds.isFinite ? Int(max(0, seconds).rounded(.down)) : 0
        let hours = total / 3600
        let minutes = total / 60 % 60
        let secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}
