//
//  VideoStart.swift
//  BrowserCore
//
//  What a video the viewer starts does (owner, 2026-11-15): play in the page, as it always did,
//  or open straight in the browser's native player. On film sites the owner always wants the
//  native player, and reaching it took Play Video or a held Play/Pause after every start.
//  Settings holds the choice; a site may have its own (This Site), in private tabs in memory only.
//
//  Two ways in. When Select lands on a paused video, or on its play control, and the video has
//  an address the player can open, the player opens at once and the page never gets the click
//  (`NativeOnPlay.opensAtSelect`), as Nebula's "Full Screen Player: On" does. Otherwise the page
//  gets its click as usual and the browser acts once the video starts playing
//  (`NativeOnPlay.skip`), so a player that sets its source on the click, or plays an ad first,
//  is followed.
//

import Foundation

public enum VideoStart: String, Codable, CaseIterable, Sendable {
    /// The video plays in the page (the default).
    case page
    /// The video opens in the native player as it starts.
    case native
}

/// A video that began playing, as the video script reports it (`via: "play"` in its message):
/// its id in its frame, the event (`play` or `playing`), its size in CSS pixels, its length and
/// what marks a preview or an ad. Only this much is sent for every start on every page; the
/// browser asks for the video's source and tracks only when it is going to open it.
public struct StartedVideo: Decodable, Equatable, Sendable {
    public var id: String
    public var event: String
    public var width: Double
    public var height: Double
    public var muted: Bool
    public var loop: Bool
    /// The video or one of its nearest ancestors is named like an ad (`PageFunctions.looksLikeAdVideo`).
    public var ad: Bool
    /// The length in seconds; nil while the video does not know it yet.
    public var duration: Double?
    /// A live stream: its length is infinite.
    public var live: Bool

    public init(
        id: String, event: String = "play", width: Double, height: Double, muted: Bool = false, loop: Bool = false,
        ad: Bool = false, duration: Double? = 600, live: Bool = false
    ) {
        self.id = id
        self.event = event
        self.width = width
        self.height = height
        self.muted = muted
        self.loop = loop
        self.ad = ad
        self.duration = duration
        self.live = live
    }

    private enum CodingKeys: String, CodingKey {
        case via, id, event, width, height, muted, loop, ad, duration, live
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decodeIfPresent(String.self, forKey: .via) == "play" else {
            throw DecodingError.dataCorruptedError(forKey: .via, in: c, debugDescription: "not a started video")
        }
        id = try c.decode(String.self, forKey: .id)
        event = try c.decodeIfPresent(String.self, forKey: .event) ?? "play"
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 0
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 0
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        loop = try c.decodeIfPresent(Bool.self, forKey: .loop) ?? false
        ad = try c.decodeIfPresent(Bool.self, forKey: .ad) ?? false
        duration = (try c.decodeIfPresent(Double.self, forKey: .duration)).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        live = try c.decodeIfPresent(Bool.self, forKey: .live) ?? false
    }

    /// The started video a video script message reports, or nil for any other message (a
    /// full-screen request).
    public static func of(message json: String) -> StartedVideo? {
        try? JSONDecoder().decode(StartedVideo.self, from: Data(json.utf8))
    }
}

/// What Select landed on, as the video script reports it (`__wbVideo.at`): a video, directly or
/// through its play control (`PageFunctions.selectedVideo`), with the marks a start carries.
public struct SelectedVideo: Decodable, Equatable, Sendable {
    /// `video` (the video itself, or inside it) or `control` (its play control).
    public var how: String
    public var video: PageVideo
    public var width: Double
    public var height: Double
    public var muted: Bool
    public var loop: Bool
    public var ad: Bool
    /// WebKit has media for it: it read a length, or a script gave the video a stream (`srcObject`).
    public var loaded: Bool

    public init(
        how: String = "video", video: PageVideo, width: Double, height: Double, muted: Bool = false,
        loop: Bool = false, ad: Bool = false, loaded: Bool = false
    ) {
        self.how = how
        self.video = video
        self.width = width
        self.height = height
        self.muted = muted
        self.loop = loop
        self.ad = ad
        self.loaded = loaded
    }

    /// The marks as a start reports them, so the same preview rules apply.
    var marks: StartedVideo {
        StartedVideo(
            id: video.id, width: width, height: height, muted: muted, loop: loop, ad: ad, duration: video.duration,
            live: false)
    }
}

public enum NativeOnPlay {
    /// Smaller than this is a preview or a thumbnail, as for `PageFunctions.chooseVideo`.
    public static let minimumWidth: Double = 200
    public static let minimumHeight: Double = 112
    /// A video this long or shorter that starts after the click may be an ad before the film
    /// (a pre-roll its player does not name): it stays in the page, and the film after it opens.
    public static let shortClip: TimeInterval = 60

    /// Why a started video stays in the page.
    public enum Skip: String, Equatable, Sendable {
        /// The site's choice (or Settings') is to play in the page.
        case setting
        /// No click of the browser's came just before, and no ad is holding the window open:
        /// the page started it by itself.
        case noClick
        /// Under `minimumWidth` by `minimumHeight`.
        case small
        /// Muted and looping: a preview, as `chooseVideo` skips it.
        case mutedLoop
        /// Named like an ad. It holds the click's window open for the film after it (`PrerollHold`).
        case ad
        /// `play` before the video knows its length: decided at its `playing`, by when it does,
        /// so a short pre-roll is not opened. The click stays unused.
        case waiting
        /// `shortClip` or shorter: maybe a pre-roll. It holds the window open, as an ad does.
        case shortClip

        /// Whether the film may still come after it in the same player (`PrerollHold`).
        public var holdsForTheFilm: Bool { self == .ad || self == .shortClip }
    }

    /// Why `video`, started at `date`, stays in the page, or nil when it opens in the native
    /// player. A start counts as the viewer's within `NativePlayback.pageRequestWindow` of the
    /// browser's last click into the page, as a page's full-screen request does, or while an ad
    /// before it holds that window open in its player (`held`). A click that opened the player is
    /// used up, so the same video starting again after the player closes (the page's own resume,
    /// the hand-back) does not open it again.
    public static func skip(
        _ video: StartedVideo, choice: VideoStart, at date: Date, lastClick: Date?, held: Bool = false
    ) -> Skip? {
        guard choice == .native else { return .setting }
        guard held || NativePlayback.acceptsPageRequest(at: date, lastClick: lastClick) else { return .noClick }
        if let skip = previewSkip(video) { return skip }
        guard !video.live else { return nil }
        guard let duration = video.duration else { return video.event == "play" ? .waiting : nil }
        return duration <= shortClip ? .shortClip : nil
    }

    private static func previewSkip(_ video: StartedVideo) -> Skip? {
        if video.width < minimumWidth || video.height < minimumHeight { return .small }
        if video.muted && video.loop { return .mutedLoop }
        if video.ad { return .ad }
        return nil
    }

    /// Whether the native player can play `source`. A `blob:` video with no captured stream, or
    /// a video with no source yet, stays in the page: the viewer asked for nothing, so nothing
    /// failed. Only in the page's full screen does one line say why (`VideoReason`, C22).
    public static func opens(_ source: PlaybackSource) -> Bool {
        switch source {
        case .video, .stream: true
        case .inPage, .unavailable: false
        }
    }

    /// Whether Select on `selected` opens the native player at once, before the page gets the
    /// click: the site asks for the native player, the video is paused (Select on a playing one
    /// is for the page's own controls), it is no preview or ad, and the player can open its
    /// address now (`source`). Otherwise the page gets the click and `skip` decides at the start.
    /// A short video does not wait here: it is what the viewer pointed at, not what played first.
    public static func opensAtSelect(_ selected: SelectedVideo, choice: VideoStart, source: PlaybackSource) -> Bool {
        choice == .native && selected.video.paused && previewSkip(selected.marks) == nil && opens(source)
    }

    /// How long the page has to act on a Select before `opensAfterSelect` is asked.
    public static let dashWait = VideoActivation.activationWait

    /// Whether Select on `selected` opens the native player after all, `dashWait` after the page got
    /// the click: the video's own address is a DASH manifest, which WebKit cannot play (it shows a
    /// crossed-out play sign), and nothing else came of the click. A page that plays DASH itself is
    /// left alone: by then its script has given the video a `blob:` address or a stream, or has
    /// fetched the manifest (`captured`).
    public static func opensAfterSelect(_ selected: SelectedVideo, captured: [CapturedStream]) -> Bool {
        guard !selected.loaded, previewSkip(selected.marks) == nil,
            !selected.video.src.lowercased().hasPrefix("blob:"),
            case .native(let url) = selected.video.playback, PlaylistSniff.isDASH(url)
        else { return false }
        return !captured.contains { $0.kind == .dash }
    }
}

/// The click's window held open after an ad started in a player (owner, 2026-11-15): the film
/// that follows a pre-roll starts long after the click, and it should open in the native player
/// while the ad never does. The hold covers the frame the ad played in (its player), lasts
/// `window` after the latest ad there (an ad pod renews it) and never past `cap` after the click
/// that started it. A start the hold lets through still passes every other test of `skip`. The
/// film opening, or a new document, ends it.
public struct PrerollHold: Equatable, Sendable {
    public static let window: TimeInterval = 90
    public static let cap: TimeInterval = 180

    /// The frame the ad played in, as `frameKey` names it.
    public var frame: String
    public var until: Date
    public var click: Date

    public init(frame: String, until: Date, click: Date) {
        self.frame = frame
        self.until = until
        self.click = click
    }

    /// A hold for an ad that started at `date` in `frame`: a new one after `click`, or `current`
    /// renewed when it covers the same frame.
    public static func after(ad date: Date, in frame: String, current: PrerollHold?, click: Date?) -> PrerollHold? {
        if let current, current.frame == frame, current.admits(frame: frame, at: date) {
            return PrerollHold(frame: frame, until: min(date + window, current.click + cap), click: current.click)
        }
        guard let click else { return nil }
        return PrerollHold(frame: frame, until: min(date + window, click + cap), click: click)
    }

    /// Whether a start in `frame` at `date` still counts as the viewer's.
    public func admits(frame: String, at date: Date) -> Bool {
        frame == self.frame && date >= click && date <= until
    }

    /// One frame's name for the hold: the main frame, or a subframe's document address.
    public static func frameKey(isMainFrame: Bool, documentURL: URL?) -> String {
        isMainFrame ? "main" : documentURL?.absoluteString ?? "frame"
    }
}

/// A video whose `play` came within the click's window before it knew its length
/// (`NativeOnPlay.Skip.waiting`): its own `playing` still counts as the viewer's start when it
/// comes later, up to `limit` after the click, as long as that click was not used. A film from a
/// slow host starts playing well after the click: on the Internet Archive in the simulator its
/// `playing` came 21 s after the click, past the 5 s window, so the film the viewer
/// started stayed in the page (docs/bugs/2026-12-06-play-video-misses-internet-archive-player.md).
/// Only that video's `playing`, in the same frame, is let through; every other test of `skip`
/// still applies, so a short pre-roll is still kept out.
public struct AwaitedStart: Equatable, Sendable {
    public static let limit: TimeInterval = 30

    /// The frame, as `PrerollHold.frameKey` names it, and the video's id there.
    public var frame: String
    public var id: String
    public var click: Date

    public init(frame: String, id: String, click: Date) {
        self.frame = frame
        self.id = id
        self.click = click
    }

    /// Whether `video`'s report from `frame` at `date` is the awaited `playing`, while the click
    /// that let its `play` through is still the last one and unused (`lastClick`).
    public func admits(_ video: StartedVideo, frame: String, at date: Date, lastClick: Date?) -> Bool {
        video.event == "playing" && video.id == id && frame == self.frame && lastClick == click
            && date >= click && date <= click + Self.limit
    }
}
