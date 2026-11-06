//
//  PageVideo.swift
//  BrowserCore
//
//  A `<video>` on a web page, as the page script reports it, and the rules for moving its
//  playback into the native player and back. WebKit's own video full screen fails on tvOS, so
//  the browser plays the video's source in AVPlayer and hands the position back afterwards.
//

import Foundation

/// What the page script reads from one `<video>` element.
public struct PageVideo: Decodable, Equatable, Sendable {
    /// The element's id in the page script's registry, used to find it again for the handback.
    public var id: String
    /// `currentSrc`, or `src` when the element has not picked a source yet.
    public var src: String
    /// The `src` of each `<source>` child, in document order.
    public var sources: [String]
    /// `currentTime` in seconds.
    public var time: Double
    /// `duration` in seconds, or nil while unknown or for a live stream.
    public var duration: Double?
    public var paused: Bool
    /// The page's title, shown in the player's info panel.
    public var title: String

    public init(
        id: String, src: String, sources: [String] = [], time: Double = 0, duration: Double? = nil,
        paused: Bool = true, title: String = ""
    ) {
        self.id = id
        self.src = src
        self.sources = sources
        self.time = time
        self.duration = duration
        self.paused = paused
        self.title = title
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        src = try container.decodeIfPresent(String.self, forKey: .src) ?? ""
        sources = try container.decodeIfPresent([String].self, forKey: .sources) ?? []
        time = try container.decodeIfPresent(Double.self, forKey: .time) ?? 0
        // JSON has no NaN or Infinity; the script sends -1 for an unknown or live duration.
        let duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        self.duration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        paused = try container.decodeIfPresent(Bool.self, forKey: .paused) ?? true
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case id, src, sources, time, duration, paused, title
    }

    /// The first source AVPlayer can open. Only http(s) URLs qualify: a `blob:` source is a
    /// Media Source stream that exists only inside the page, and `data:` or `mediastream:`
    /// sources have no URL to fetch.
    public var playableURL: URL? {
        ([src] + sources).lazy.compactMap(Self.playable).first
    }

    static func playable(_ string: String) -> URL? {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https", url.host() != nil
        else { return nil }
        return url
    }

    /// Where the native player starts: where the page video is, except that a video that
    /// played to its end starts over, as a play button on an ended video does.
    public var startTime: Double {
        guard time.isFinite, time > 0 else { return 0 }
        if let duration, time >= duration - 1 { return 0 }
        return time
    }
}

/// What asked for the native player.
public enum NativePlaybackTrigger: Equatable, Sendable {
    /// The page's own full-screen button (`webkitEnterFullscreen`).
    case pageFullScreen
    /// The user chose Play Video or held Play/Pause.
    case userRequest
}

public enum NativePlayback {
    /// How long after the browser clicks into a page that page may still open the native
    /// player. A page's full-screen request normally follows the click on its button within a
    /// moment; without the limit, any script (an ad in a frame, say) could take over the screen.
    public static let pageRequestWindow: TimeInterval = 5

    /// Whether a full-screen request from the page counts as the user's.
    public static func acceptsPageRequest(at date: Date, lastClick: Date?) -> Bool {
        guard let lastClick else { return false }
        let elapsed = date.timeIntervalSince(lastClick)
        return elapsed >= 0 && elapsed <= pageRequestWindow
    }

    /// Whether the native player starts playing. Asking for the player is asking to watch,
    /// so it plays; the page's full-screen button keeps the state the video had, because a
    /// paused video that goes full screen stays paused in every browser.
    public static func autoplays(trigger: NativePlaybackTrigger, pageWasPaused: Bool) -> Bool {
        switch trigger {
        case .userRequest: true
        case .pageFullScreen: !pageWasPaused
        }
    }

    /// The position written back into the page video when the native player closes, or nil
    /// to leave the page video where it was (the player never learned a usable time).
    public static func handbackTime(nativeTime: Double, duration: Double?) -> Double? {
        guard nativeTime.isFinite, nativeTime >= 0 else { return nil }
        guard let duration, duration.isFinite, duration > 0 else { return nativeTime }
        return min(nativeTime, duration)
    }
}
