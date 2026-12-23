//
//  VideoReason.swift
//  BrowserCore
//
//  Why the native player does not show a video (C22), in one set: what Can't Play This Video
//  says when the player opened and failed, and the line the browser shows when a video stays
//  with the site's own player. The app holds the words, one sentence per reason
//  (`VideoReason.text`, Browser/Video/VideoReason+Text.swift), so the toast and the alert never
//  name the same cause two ways.
//

import Foundation

public enum VideoReason: String, Sendable, Equatable, CaseIterable {
    // The player opened and failed (Can't Play This Video), or the browser read the stream and
    // did not open it.
    /// A container or codec Apple TV cannot decode.
    case format
    /// A live stream in DASH, which the browser turns into HLS only for a whole film.
    case liveDash
    /// A DASH film in several parts (periods), of which the player could take only one.
    case severalParts
    /// The connection dropped and did not come back while the player waited.
    case network

    // The player never opened: the video stays with the site.
    /// Protected (EME, FairPlay): only the page's own player has the keys.
    case protected
    /// A `blob:` source and no stream captured: the video exists only inside the page.
    case pageOnly
    /// No source at all yet, or one that failed to load.
    case noSource
    /// A `blob:` video in another site's frame, which the browser cannot enlarge on the page.
    case otherFrame
    /// A start shorter than `NativeOnPlay.shortClip`: maybe a pre-roll, so it stays.
    case shortClip

    /// Why the native player cannot take a video whose source is `source`
    /// (`StreamCapture.source`), or nil when it can.
    public static func staying(_ source: PlaybackSource, video: PageVideo?) -> VideoReason? {
        switch source {
        case .video, .stream: nil
        case .inPage: video?.isEncrypted == true ? .protected : .pageOnly
        case .unavailable: video?.isEncrypted == true ? .protected : .noSource
        }
    }

    /// Why a video the viewer started stays in the page (`NativeOnPlay.skip`), when it is worth
    /// a line: only a clip too short to open. The setting and a start the page made by itself
    /// are every play on every page; an ad, a preview, a small video and a start still waiting
    /// for its length are not the viewer's film.
    public static func staying(_ skip: NativeOnPlay.Skip) -> VideoReason? {
        skip == .shortClip ? .shortClip : nil
    }
}
