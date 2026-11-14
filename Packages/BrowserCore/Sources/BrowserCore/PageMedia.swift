//
//  PageMedia.swift
//  BrowserCore
//
//  What the page's audio and video are doing, for the screen saver, Now Playing and background
//  audio. A script in WebKit's client world (`PageScripts.mediaState`) reports each media
//  element's play, pause, end, seek, rate and volume events, from every frame; this keeps the
//  latest report per element and answers the questions the app asks:
//
//  - `keepsScreenAwake`: the reports say something plays that a person is watching or listening
//    to. A muted loop (a page's moving background, a GIF-like preview) does not count.
//  - `verdict(webKit:at:)`: what the app does about it, the reports weighed against WebKit's own
//    state: whether the screen stays awake and the audio session stays active.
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

    /// A muted loop: a page's moving background or a GIF-like preview, which nobody watches.
    public var isBackgroundLoop: Bool { isMuted && loops }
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
    /// When the reports last went from "something plays" to "nothing plays", for the screen and
    /// for sound; nil while something plays or nothing ever did in this document.
    fileprivate var watchedEnded: Date?
    fileprivate var audibleEnded: Date?

    public init() {}

    /// Takes in a report. "ended" and "emptied" end the element's turn; "unload" forgets the
    /// frame's document.
    public mutating func record(_ report: PageMediaReport, at now: Date) {
        let wasWatched = keepsScreenAwake
        let wasAudible = isPlayingAudio
        take(report, at: now)
        if keepsScreenAwake { watchedEnded = nil } else if wasWatched { watchedEnded = now }
        if isPlayingAudio { audibleEnded = nil } else if wasAudible { audibleEnded = now }
    }

    private mutating func take(_ report: PageMediaReport, at now: Date) {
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
        watchedEnded = nil
        audibleEnded = nil
    }

    /// The reports say something plays that someone is watching or listening to.
    public var keepsScreenAwake: Bool {
        items.values.contains { $0.report.isPlaying && !$0.report.isBackgroundLoop }
    }

    /// A video plays that someone is watching (not a muted loop): nothing of the browser shows
    /// over it by itself, such as the reading pill (DESIGN.md, When the toolbar shows).
    public var isPlayingVideo: Bool {
        items.values.contains { $0.report.isPlaying && $0.report.isVideo && !$0.report.isBackgroundLoop }
    }

    /// The reports say something audible plays.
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

/// What the app does about the page's media at one moment (`PageMediaSession.verdict`).
public struct PageMediaVerdict: Equatable, Sendable {
    /// The screen saver waits (`isIdleTimerDisabled`).
    public var keepsScreenAwake: Bool
    /// The audio session stays active, so the sound can go on in the background.
    public var playsAudio: Bool
    /// Seconds after which to ask again: the verdict leans on a grace period that runs out, or on
    /// WebKit's state where the reports disagree, and WebKit sends nothing when its state changes.
    /// Nil when it holds until the next report.
    public var recheckAfter: TimeInterval?

    public init(keepsScreenAwake: Bool, playsAudio: Bool, recheckAfter: TimeInterval? = nil) {
        self.keepsScreenAwake = keepsScreenAwake
        self.playsAudio = playsAudio
        self.recheckAfter = recheckAfter
    }
}

extension PageMediaSession {
    /// How long the reports must say nothing plays, with WebKit not saying "playing", before the
    /// screen may sleep and the audio session goes. A page's player can send "pause" and
    /// "playing" again within a second while its video goes on (2026-11-08, the owner's TV went
    /// to the screen saver during a page video while the log flapped between the two).
    public static let settleTime: TimeInterval = 5

    /// The page's reports weighed against WebKit's own state (`WKMediaPlaybackState`, nil when
    /// this WebKit cannot tell). The reports come from the page, which gets them wrong both
    /// ways; WebKit gets "paused" wrong:
    ///
    /// - WebKit `none` or `suspended`: nothing plays, whatever a report left behind (a report
    ///   lost with its frame, an element WebKit suspended without a `pause` event). The screen
    ///   may sleep at once.
    /// - WebKit `playing`: something plays, even when the reports say it stopped. A page's
    ///   player sent `pause` and `playing` back and forth while its video played on the owner's
    ///   TV (2026-11-08) and the screen saver came on. One exception: when what the reports say
    ///   plays is only muted loops, WebKit's "playing" is that loop, and a muted loop never kept
    ///   the TV awake, so the reports decide as below.
    /// - WebKit `paused` (or unknown): the reports decide, with `settleTime` of grace after they
    ///   last said something played. WebKit's "paused" is not trusted alone: for an HLS video
    ///   that started loading on Play (source B on the film site, simulator, 2026-11-08) it
    ///   answered "paused" for 12 s while the video played; a real pause reaches the reports as a
    ///   `pause` event.
    public func verdict(webKit state: MediaPlaybackState?, at now: Date) -> PageMediaVerdict {
        if state == MediaPlaybackState.none || state == .suspended {
            return PageMediaVerdict(keepsScreenAwake: false, playsAudio: false)
        }
        func grace(_ ended: Date?) -> TimeInterval? {
            guard let ended else { return nil }
            let left = Self.settleTime - now.timeIntervalSince(ended)
            return left > 0 ? left : nil
        }
        let watchedGrace = grace(watchedEnded)
        let audibleGrace = grace(audibleEnded)
        let playing = items.values.filter(\.report.isPlaying)
        let awake: Bool
        let audio: Bool
        if state == .playing, playing.isEmpty {
            // WebKit hears something the reports say stopped, or never reported.
            awake = true
            audio = true
        } else {
            awake = keepsScreenAwake || watchedGrace != nil
            audio = isPlayingAudio || audibleGrace != nil
        }
        // Whatever the reports alone would not give needs a second look: a grace period runs
        // out, or WebKit stops without telling anyone.
        var waits: [TimeInterval] = []
        if awake && !keepsScreenAwake { waits.append(watchedGrace ?? Self.settleTime) }
        if audio && !isPlayingAudio { waits.append(audibleGrace ?? Self.settleTime) }
        return PageMediaVerdict(keepsScreenAwake: awake, playsAudio: audio, recheckAfter: waits.min())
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
