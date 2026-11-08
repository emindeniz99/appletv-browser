//
//  PageMedia.swift
//  BrowserCore
//
//  What the page's audio and video are doing, for the screen saver, Now Playing and background
//  audio. A script in WebKit's client world (`PageScripts.mediaState`) reports each media
//  element's play, pause, end, seek, rate and volume events, from every frame; this keeps the
//  latest report per element and answers the questions the app asks:
//
//  - `keepsScreenAwake`: something plays that a person is watching or listening to. A muted
//    loop (a page's moving background, a GIF-like preview) does not count.
//  - `nowPlaying`: the media Now Playing shows: the one that started playing last, among those
//    that make sound; still there while paused, gone once it ends or its frame unloads.
//

import Foundation

/// One report from the media state script.
public struct PageMediaReport: Equatable, Sendable {
    /// A token for the frame's document, new for every document.
    public var frame: String
    /// The element's id within that document.
    public var id: String
    /// The DOM event that sent it ("play", "pause", "ended", …; "unload" for the document).
    public var event: String
    public var isPlaying: Bool
    /// Seconds into the media.
    public var time: Double
    /// Nil while unknown and for a live stream.
    public var duration: Double?
    public var rate: Double
    public var isVideo: Bool
    public var isMuted: Bool
    public var loops: Bool

    public init(
        frame: String, id: String, event: String, isPlaying: Bool, time: Double, duration: Double?, rate: Double,
        isVideo: Bool, isMuted: Bool, loops: Bool
    ) {
        self.frame = frame
        self.id = id
        self.event = event
        self.isPlaying = isPlaying
        self.time = time
        self.duration = duration
        self.rate = rate
        self.isVideo = isVideo
        self.isMuted = isMuted
        self.loops = loops
    }

    /// Reads a posted message; nil for anything that is not a report.
    public init?(body: Any) {
        guard let message = body as? [String: Any], let frame = message["frame"] as? String,
            let event = message["event"] as? String
        else { return nil }
        func number(_ key: String) -> Double? {
            guard let value = (message[key] as? NSNumber)?.doubleValue, value.isFinite else { return nil }
            return value
        }
        self.init(
            frame: frame, id: message["id"] as? String ?? "", event: event,
            isPlaying: message["playing"] as? Bool ?? false, time: max(0, number("time") ?? 0),
            duration: number("duration").flatMap { $0 > 0 ? $0 : nil }, rate: number("rate") ?? 1,
            isVideo: message["video"] as? Bool ?? false, isMuted: message["muted"] as? Bool ?? false,
            loops: message["loop"] as? Bool ?? false)
    }

    /// Makes sound a person chose to hear: not muted.
    public var isAudible: Bool { !isMuted }
}

/// The page's media, element by element, for one tab.
public struct PageMediaSession: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public var report: PageMediaReport
        /// When the report arrived, to move the position on while it plays.
        public var received: Date
        /// When it last started playing, to tell which started last.
        public var started: Date?

        /// Where it is at `now`: the reported time, moved on at its rate while it plays, and
        /// never past its end.
        public func position(at now: Date) -> Double {
            var time = report.time
            if report.isPlaying { time += max(0, now.timeIntervalSince(received)) * report.rate }
            if let duration = report.duration { time = min(time, duration) }
            return time
        }
    }

    fileprivate var items: [String: Item] = [:]
    /// The report taken in last, so the diagnostics log can say which event changed the state.
    public private(set) var latest: PageMediaReport?

    public init() {}

    /// Takes in a report. "ended" and "emptied" end the element's turn; "unload" forgets the
    /// frame's document.
    public mutating func record(_ report: PageMediaReport, at now: Date) {
        latest = report
        if report.event == "unload" {
            items = items.filter { $0.value.report.frame != report.frame }
            return
        }
        let key = report.frame + ":" + report.id
        if report.event == "ended" || report.event == "emptied" {
            items[key] = nil
            return
        }
        var started = items[key]?.started
        if report.isPlaying, items[key]?.report.isPlaying != true { started = now }
        items[key] = Item(report: report, received: now, started: started)
    }

    /// A new document in the main frame: everything the old one played is gone.
    public mutating func clear() {
        items = [:]
        latest = nil
    }

    /// Something plays that someone is watching or listening to.
    public var keepsScreenAwake: Bool {
        items.values.contains { $0.report.isPlaying && !($0.report.isMuted && $0.report.loops) }
    }

    /// Something audible plays: the audio session should be active.
    public var isPlayingAudio: Bool {
        items.values.contains { $0.report.isPlaying && $0.report.isAudible }
    }

    /// What Now Playing shows: the audible element that started playing last (paused or not).
    public var nowPlaying: Item? {
        items.values.filter { $0.report.isAudible && $0.started != nil }.max {
            ($0.started ?? .distantPast) < ($1.started ?? .distantPast)
        }
    }
}

/// What WebKit itself says the page's media is doing (`WKMediaPlaybackState`), for the whole
/// web view, every frame included.
public enum MediaPlaybackState: Int, Equatable, Sendable {
    case none = 0
    case playing, paused, suspended
}

extension PageMediaSession {
    /// The session as WebKit confirms it. The script's reports come from the page, which can
    /// leave one saying "playing" (a report lost with its frame, an element WebKit suspended
    /// without a `pause` event); when WebKit says the page has no media or its media is
    /// suspended, every element counts as paused, so the screen may sleep and Now Playing
    /// shows a clock stopped where it was at `now`.
    ///
    /// WebKit's `paused` is not trusted: for an HLS video that started loading on Play (source B
    /// on the film site, simulator, 2026-11-08) it answered "paused" from the first frames on,
    /// for every request over the next 12 s, while the video played and its time advanced; the
    /// session then said "stopped" for the whole film and the TV could sleep under it. A real
    /// pause sends the page a `pause` event, which the reports carry. Nil (a WebKit that cannot
    /// tell), `playing` and `paused` keep the reports.
    public func confirmed(by state: MediaPlaybackState?, at now: Date) -> PageMediaSession {
        guard let state, state == .suspended || state == MediaPlaybackState.none else { return self }
        var confirmed = self
        for (key, item) in items where item.report.isPlaying {
            var paused = item
            paused.report.time = item.position(at: now)
            paused.report.isPlaying = false
            paused.received = now
            confirmed.items[key] = paused
        }
        return confirmed
    }
}

/// Commands from Control Center, the iPhone remote and Siri for the page's Now Playing media.
public enum PageMediaCommand: Equatable, Sendable {
    case play, pause, togglePlayPause
    /// Move by this many seconds (negative goes back).
    case skip(Double)
    /// Go to this many seconds.
    case seek(Double)

    /// The script for the media state script's command function, for element `id`.
    public func script(id: String) -> String {
        let (name, value): (String, Double) =
            switch self {
            case .play: ("play", 0)
            case .pause: ("pause", 0)
            case .togglePlayPause: ("toggle", 0)
            case .skip(let seconds): ("skip", seconds)
            case .seek(let seconds): ("seek", seconds)
            }
        return "(function(){ return window.__wbMediaCommand ? window.__wbMediaCommand("
            + "\(JavaScript.stringLiteral(id)), '\(name)', \(value.isFinite ? value : 0)) : '0'; })();"
    }
}
