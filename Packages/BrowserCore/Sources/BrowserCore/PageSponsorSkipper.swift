//
//  PageSponsorSkipper.swift
//  BrowserCore
//
//  Skip Sponsored Segments in a page's own player: YouTube's in its page, and a YouTube embed in
//  a frame of another site. What to skip is `SponsorSkipper`'s, as in the native player; this adds
//  what only a page has. One `<video>` plays the video, the ads around it and, on a site that
//  changes its address without loading a page, the next video, so each time sample is first asked
//  whether it is the video the segments are for:
//
//  - YouTube's player marks itself while an ad plays (`PageVideoSample.isAd`).
//  - SponsorBlock says how long the video was that a segment was marked in
//    (`SponsorSegment.videoDuration`). A source of another length is an ad, the last video under
//    the next one's address, or a video the embed moved on to.
//
//  A sample that is not the video is dropped whole, its time too: an ad in the middle moves
//  nothing, and the video goes on from where the skipper last saw it.
//  (docs/roadmap/done/2026-12-22-sponsorblock-in-page.md)
//

import Foundation

/// Where a page's video is, from `PageScripts.mediaState` in a YouTube frame.
public struct PageVideoSample: Equatable, Sendable {
    /// The element's id within its document, and how many sources it has dropped.
    public var element: String
    public var load: Int
    /// The YouTube video the frame shows, nil on a page of no video (the site's home page).
    public var videoID: String?
    public var time: Double
    /// Nil while unknown and for a live stream.
    public var duration: Double?
    /// 0 while paused.
    public var rate: Double
    /// YouTube's player says an ad plays in the element.
    public var isAd: Bool

    public init(
        element: String, load: Int, videoID: String?, time: Double, duration: Double?, rate: Double, isAd: Bool
    ) {
        self.element = element
        self.load = load
        self.videoID = videoID
        self.time = time
        self.duration = duration
        self.rate = rate
        self.isAd = isAd
    }

    /// The event name of a posted sample, among the media state script's messages.
    public static let event = "time"

    /// Reads a posted message; nil for anything that is not a sample.
    public init?(body: Any, testServer: URL? = nil) {
        guard let message = body as? [String: Any], message["event"] as? String == Self.event,
            let element = message["id"] as? String, let time = (message["time"] as? NSNumber)?.doubleValue,
            time.isFinite
        else { return nil }
        let duration = (message["duration"] as? NSNumber)?.doubleValue ?? -1
        let rate = (message["rate"] as? NSNumber)?.doubleValue ?? 0
        self.init(
            element: element, load: (message["load"] as? NSNumber)?.intValue ?? 0,
            videoID: SponsorBlock.videoID(
                inFrame: (message["page"] as? String).flatMap(URL.init(string:)),
                playerLink: (message["link"] as? String).flatMap(URL.init(string:)), testServer: testServer),
            time: time, duration: duration.isFinite && duration > 0 ? duration : nil,
            rate: rate.isFinite ? rate : 0, isAd: message["ad"] as? Bool ?? false)
    }
}

/// Which segment to skip in one frame's player as its samples come in, and what Undo goes back to.
public struct PageSponsorSkipper: Sendable {
    public enum Step: Equatable, Sendable {
        /// The video started: ask for its segments (`set`).
        case lookUp(videoID: String)
        /// Move `element` to `to`, then say so (`moved`).
        case skip(SponsorSegment, element: String, to: Double)
    }

    /// How far a source's length may be from the one a segment was marked in. The API gives it to
    /// about a second.
    static let durationSlack = 2.0
    /// Seconds after a skip in which the toolbar and the page menu offer Undo Skip. Longer than the
    /// native player's 8, whose notice holds Select meanwhile: these hold no press, and reaching
    /// them takes a few.
    public static let undoOffered = 30.0

    private struct Source: Equatable {
        var element: String
        var load: Int
    }

    public private(set) var videoID: String?
    private var segments: [SponsorSegment] = []
    private var skipper = SponsorSkipper()
    private var hasAsked = false
    private var source: Source?
    /// What played as the address changed to this video: most likely still the last one.
    private var lastVideosSource: Source?
    /// The length of the source whose time `skipper` follows.
    private var followedDuration: Double?
    /// A skip or an undo is on its way: samples taken before it landed are of the old place.
    private var isMoving = false
    /// The last sample was the video, not an ad: Undo may move it.
    private var showsVideo = false
    private var lastSkip: (segment: SponsorSegment, element: String, at: Double)?

    public init() {}

    /// Takes in a sample seen at `wall` (seconds of a monotonic clock).
    public mutating func observe(_ sample: PageVideoSample, wall: Double, categories: Set<SponsorCategory>) -> Step? {
        if sample.videoID != videoID {
            let playing = source
            self = PageSponsorSkipper()
            videoID = sample.videoID
            lastVideosSource = playing
        }
        source = Source(element: sample.element, load: sample.load)
        guard let videoID else { return nil }
        let step = follow(sample, wall: wall, categories: categories)
        guard !hasAsked, sample.rate > 0 else { return step }
        hasAsked = true
        return .lookUp(videoID: videoID)
    }

    /// The answer for `videoID`, unless the frame has gone on to another video.
    public mutating func set(segments: [SponsorSegment], for videoID: String) {
        guard videoID == self.videoID else { return }
        self.segments = segments
    }

    /// The skip or undo has landed (or its element is gone).
    public mutating func moved() { isMoving = false }

    private mutating func follow(
        _ sample: PageVideoSample, wall: Double, categories: Set<SponsorCategory>
    ) -> Step? {
        guard !isMoving else { return nil }
        showsVideo = false
        guard !sample.isAd, let duration = sample.duration, let marked = segments(forSourceOf: duration) else {
            return nil
        }
        showsVideo = true
        if followedDuration.map({ abs($0 - duration) > Self.durationSlack }) ?? true {
            // Followed before the segments told an ad from the video: that time was not the video's.
            skipper = SponsorSkipper()
            followedDuration = duration
        }
        skipper.set(segments: marked, categories: categories)
        guard let skip = skipper.observe(time: sample.time, wall: wall, rate: sample.rate) else { return nil }
        isMoving = true
        lastSkip = (skip.segment, sample.element, wall)
        return .skip(skip.segment, element: sample.element, to: min(skip.to, duration))
    }

    /// The segments for a source this long, or nil when it is not the video they were marked in.
    /// Without a length in any of them the player's own word for an ad has to do, and a source that
    /// played as the address changed is not taken for the new video.
    private func segments(forSourceOf duration: Double) -> [SponsorSegment]? {
        let timed = segments.filter { $0.videoDuration != nil }
        guard !timed.isEmpty else { return segments.isEmpty || source != lastVideosSource ? segments : nil }
        let fitting = timed.filter { abs(($0.videoDuration ?? 0) - duration) <= Self.durationSlack }
        return fitting.isEmpty ? nil : fitting + segments.filter { $0.videoDuration == nil }
    }

    /// When the last skip that Undo can still take back was made.
    public var undoableSince: Double? { showsVideo ? lastSkip?.at : nil }

    /// Whether to offer Undo Skip at `wall`.
    public func offersUndo(at wall: Double) -> Bool {
        undoableSince.map { wall - $0 <= Self.undoOffered } ?? false
    }

    /// The viewer undid the last skip: where to move which element. Nil when there is none, or an
    /// ad plays in the element now.
    public mutating func undo() -> (element: String, to: Double)? {
        guard showsVideo, let last = lastSkip else { return nil }
        lastSkip = nil
        isMoving = true
        return (last.element, skipper.undo(last.segment))
    }
}
