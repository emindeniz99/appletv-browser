//
//  VideoStart.swift
//  BrowserCore
//
//  What a video the viewer starts does (owner, 2026-11-15): play in the page, as it always did,
//  or open straight in the browser's native player. On film sites the owner always wants the
//  native player, and reaching it took Play Video or a held Play/Pause after every start.
//  Settings holds the choice; a site may have its own (This Site), in private tabs in memory only.
//
//  Nebula has the same idea as one switch for every site, "Full Screen Player: On" (off by
//  default): a Select press on a video opens the native player before the page sees the press.
//  Here the page gets its click as usual and the browser acts once the video actually starts
//  playing, so the site's own play logic (a source set on click, a lazy player) runs first.
//

import Foundation

public enum VideoStart: String, Codable, CaseIterable, Sendable {
    /// The video plays in the page (the default).
    case page
    /// The video opens in the native player as it starts.
    case native
}

/// A video that began playing, as the video script reports it (`via: "play"` in its message):
/// its id in its frame, the event (`play` or `playing`), its size in CSS pixels and what marks a
/// preview or an ad. Only this much is sent for every start on every page; the browser asks for
/// the video's source and tracks only when it is going to open it.
public struct StartedVideo: Decodable, Equatable, Sendable {
    public var id: String
    public var event: String
    public var width: Double
    public var height: Double
    public var muted: Bool
    public var loop: Bool
    /// The video or one of its nearest ancestors is named like an ad (`PageFunctions.looksLikeAdVideo`).
    public var ad: Bool

    public init(
        id: String, event: String = "play", width: Double, height: Double, muted: Bool = false, loop: Bool = false,
        ad: Bool = false
    ) {
        self.id = id
        self.event = event
        self.width = width
        self.height = height
        self.muted = muted
        self.loop = loop
        self.ad = ad
    }

    private enum CodingKeys: String, CodingKey {
        case via, id, event, width, height, muted, loop, ad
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
    }

    /// The started video a video script message reports, or nil for any other message (a
    /// full-screen request).
    public static func of(message json: String) -> StartedVideo? {
        try? JSONDecoder().decode(StartedVideo.self, from: Data(json.utf8))
    }
}

public enum NativeOnPlay {
    /// Smaller than this is a preview or a thumbnail, as for `PageFunctions.chooseVideo`.
    public static let minimumWidth: Double = 200
    public static let minimumHeight: Double = 112

    /// Why a started video stays in the page.
    public enum Skip: String, Equatable, Sendable {
        /// The site's choice (or Settings') is to play in the page.
        case setting
        /// No click of the browser's came just before: the page started it by itself.
        case noClick
        /// Under `minimumWidth` by `minimumHeight`.
        case small
        /// Muted and looping: a preview, as `chooseVideo` skips it.
        case mutedLoop
        /// Named like an ad.
        case ad
    }

    /// Why `video`, started at `date`, stays in the page, or nil when it opens in the native
    /// player. A start counts as the viewer's only within `NativePlayback.pageRequestWindow` of
    /// the browser's last click into the page, as a page's full-screen request does. A click
    /// that opened the player is used up, so the same video starting again after the player
    /// closes (the page's own resume, the hand-back) does not open it again.
    public static func skip(_ video: StartedVideo, choice: VideoStart, at date: Date, lastClick: Date?) -> Skip? {
        guard choice == .native else { return .setting }
        guard NativePlayback.acceptsPageRequest(at: date, lastClick: lastClick) else { return .noClick }
        if video.width < minimumWidth || video.height < minimumHeight { return .small }
        if video.muted && video.loop { return .mutedLoop }
        if video.ad { return .ad }
        return nil
    }

    /// Whether the native player can play `source`. A `blob:` video with no captured stream, or
    /// a video with no source yet, stays in the page without a word, as a full-screen request
    /// with the site's player does: the viewer asked for nothing, so nothing failed.
    public static func opens(_ source: PlaybackSource) -> Bool {
        switch source {
        case .video, .stream: true
        case .inPage, .unavailable: false
        }
    }
}
