//
//  FullScreenPlayer.swift
//  BrowserCore
//
//  What a site's own full-screen request does (owner, 2026-11-08): open the video in the
//  browser's native player over the page, as it always did, or leave the site's own player full
//  screen with its own controls. A player that goes full screen on a double click opened the
//  native player with every browser double click; Site's Player is for those sites. Settings
//  holds the choice; a site may have its own (This Site), in private tabs in memory only.
//
//  Only the page's element full screen (`requestFullscreen`) follows the choice. A video's own
//  `webkitEnterFullscreen` always opens the native player: tvOS WebKit has no video full screen,
//  only a stub that makes no player and answers "not supported"
//  (docs/research/2026-12-13-webkit-video-fullscreen.md), so there is no site's player to leave
//  it to.
//

import Foundation

public enum FullScreenPlayer: String, Codable, CaseIterable, Sendable {
    /// The page's request opens its video in the browser's player (the default).
    case native
    /// The page's request only makes the element full screen, with the site's own controls.
    case site

    /// Whether a request made through `request` opens the native player.
    public func opensNativePlayer(for request: FullScreenRequest) -> Bool {
        switch request {
        case .video: true
        case .element: self == .native
        }
    }
}

/// Which page API asked for full screen, as the video script reports it (`via` in its message).
public enum FullScreenRequest: String, Decodable, Sendable {
    /// `requestFullscreen` or `webkitRequestFullscreen`, on any element.
    case element
    /// A video's own `webkitEnterFullscreen`.
    case video

    private struct Message: Decodable {
        var via: FullScreenRequest?
    }

    /// The API a video script message came from. A message without a known `via` counts as a
    /// video's own request: it opens the native player whatever the choice, as every request
    /// did before the choice existed.
    public static func of(message json: String) -> FullScreenRequest {
        (try? JSONDecoder().decode(Message.self, from: Data(json.utf8)))?.via ?? .video
    }

    private struct FramesMessage: Decodable {
        var frames: [String]
    }

    /// The frames an element request means (`PageFunctions.fullscreenFrames`): a wrapper around
    /// another site's player frame went full screen, and the video is in one of those frames.
    /// Nil for a message that names a video. Each path names a frame below the top
    /// (`FrameClickTarget.isPath`); the others, and those past
    /// `PageFunctions.maximumFullscreenFrames`, are dropped, and nil is answered when none is left.
    public static func framePaths(message json: String) -> [String]? {
        guard let message = try? JSONDecoder().decode(FramesMessage.self, from: Data(json.utf8)) else { return nil }
        let paths = message.frames.filter(FrameClickTarget.isPath).prefix(PageFunctions.maximumFullscreenFrames)
        return paths.isEmpty ? nil : Array(paths)
    }

    /// Whether frame `path` is one of `paths` or lies inside one: the frame of a nested player
    /// (a frame inside the wrapper's frame) holds the video as well.
    public static func frame(_ path: String, isIn paths: [String]) -> Bool {
        paths.contains { path == $0 || path.hasPrefix($0 + ".") }
    }
}
