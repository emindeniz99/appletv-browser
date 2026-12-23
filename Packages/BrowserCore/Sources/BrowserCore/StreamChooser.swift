//
//  StreamChooser.swift
//  BrowserCore
//
//  Video Streams (C20): the streams a page loaded, for the viewer to pick the film over a pre-roll
//  or a trailer. The browser plays one captured stream by itself (`StreamCapture.preferred`, the
//  newest), which on a page with an ad before the film can be the ad. The chooser lists them
//  longest first and leaves out what lasts no longer than a pre-roll, by the same length as When
//  You Start a Video's (`NativeOnPlay.shortClip`). The lengths and picture sizes come from the
//  app, which reads each stream through the native player's loader.
//

import Foundation

/// What the app found out about one captured stream; nil fields were not found.
public struct StreamDetails: Equatable, Sendable {
    /// Its length in seconds; nil when unknown and for a live stream.
    public var duration: Double?
    public var isLive: Bool
    /// The largest picture it offers, in pixels (a master playlist's tallest variant).
    public var width: Int?
    public var height: Int?

    public init(duration: Double? = nil, isLive: Bool = false, width: Int? = nil, height: Int? = nil) {
        self.duration = duration
        self.isLive = isLive
        self.width = width
        self.height = height
    }

    /// The picture's size as a TV names it: "4K", "1080p", "720p"; nil when unknown. By the width
    /// where it reaches a standard one, so a film cropped to 1920 by 800 still reads 1080p.
    public var resolutionName: String? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        switch width {
        case 3840...: return "4K"
        case 2560...: return "1440p"
        case 1920...: return "1080p"
        case 1280...: return "720p"
        default: return "\(height)p"
        }
    }
}

/// One row of the chooser.
public struct StreamChoice: Equatable, Sendable {
    public var stream: CapturedStream
    public var details: StreamDetails
    /// The native player plays this one now.
    public var isPlaying: Bool

    public init(stream: CapturedStream, details: StreamDetails, isPlaying: Bool) {
        self.stream = stream
        self.details = details
        self.isPlaying = isPlaying
    }

    /// The host the stream came from, without its path or query: an address's path and query can
    /// carry a token (as `DiagnosticsLog.stream` cuts them).
    public var host: String { URLResolver.displayHost(stream.url) }

    var isDASH: Bool { stream.kind == .dash || PlaylistSniff.isDASH(stream.url) }
}

public enum StreamChooser {
    /// At most this many of the newest streams are read for their length: each costs a request.
    public static let readLimit = 12
    /// At most this many rows.
    public static let rowLimit = 8
    /// Two streams from one host whose lengths differ by less than this are one film: a master
    /// playlist and its variants, or its audio playlist.
    public static let sameLength: TimeInterval = 1

    /// The streams worth reading, newest first: each address once, at most `readLimit`.
    public static func candidates(_ capture: StreamCapture) -> [CapturedStream] {
        var seen = Set<URL>()
        var found: [CapturedStream] = []
        for stream in capture.recent(StreamCapture.capacity) {
            guard seen.insert(stream.url).inserted else { continue }
            found.append(stream)
            if found.count == readLimit { break }
        }
        return found
    }

    /// Whether the page loaded something to choose from: two streams, or one besides `playing`.
    public static func offers(_ capture: StreamCapture, playing: URL? = nil) -> Bool {
        let streams = candidates(capture)
        guard let playing else { return streams.count >= 2 }
        return streams.contains { $0.url != playing }
    }

    /// The rows for `candidates` once read (`details` by address): live streams first, then the
    /// longest first, then those whose length is unknown, newest first. A stream of
    /// `NativeOnPlay.shortClip` or shorter is left out, as When You Start a Video leaves a pre-roll
    /// in the page, unless it plays now, so the viewer sees where they are. Streams from one host
    /// of the same length are one row, the one the page loaded first (a master playlist before its
    /// variants), or the one playing; HLS before DASH, which the browser converts first.
    public static func choices(
        _ candidates: [CapturedStream], details: [URL: StreamDetails], playing: URL?
    ) -> [StreamChoice] {
        let all = candidates.map {
            StreamChoice(stream: $0, details: details[$0.url] ?? StreamDetails(), isPlaying: $0.url == playing)
        }
        // Oldest first, so the first of a group is the one the page loaded first.
        var kept: [StreamChoice] = []
        for choice in all.sorted(by: { $0.stream.date < $1.stream.date }) {
            if let duration = choice.details.duration, duration <= NativeOnPlay.shortClip, !choice.isPlaying {
                continue
            }
            if let index = kept.firstIndex(where: { isSameFilm($0, choice) }) {
                let winsOverDASH = kept[index].isDASH && !choice.isDASH && !kept[index].isPlaying
                if choice.isPlaying || winsOverDASH { kept[index] = choice }
                continue
            }
            kept.append(choice)
        }
        return Array(kept.sorted(by: comesFirst).prefix(rowLimit))
    }

    private static func isSameFilm(_ a: StreamChoice, _ b: StreamChoice) -> Bool {
        guard a.stream.url.host() == b.stream.url.host() else { return false }
        if a.details.isLive || b.details.isLive { return false }
        guard let first = a.details.duration, let second = b.details.duration else { return false }
        return abs(first - second) < sameLength
    }

    private static func comesFirst(_ a: StreamChoice, _ b: StreamChoice) -> Bool {
        if a.details.isLive != b.details.isLive { return a.details.isLive }
        switch (a.details.duration, b.details.duration) {
        case (let first?, let second?) where first != second: return first > second
        case (.some, nil): return true
        case (nil, .some): return false
        default: return a.stream.date > b.stream.date
        }
    }
}
