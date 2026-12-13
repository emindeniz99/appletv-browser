//
//  PlaybackRecovery.swift
//  BrowserCore
//
//  What the native player does when its video fails or stalls: one ladder of steps under one
//  budget per player, in place of the one-off retries it grew (another host, the server's wait,
//  Play Without Checking). Mature players work this way: hls.js has one error controller, ExoPlayer
//  one load error policy, AirSurf three reconnects counted again after three minutes of playback
//  (docs/research/2026-12-13-player-error-recovery.md, gap 5). The player reports a failure, the
//  ladder says the next step, and a broken stream ends in seconds, not minutes.
//

import Foundation

public enum PlaybackRecovery {
    /// What went wrong, read from AVFoundation's error chain and the HTTP status (`classify`).
    public enum Failure: String, Equatable, Hashable, Sendable {
        /// The connection dropped, timed out, or the network is gone.
        case network
        /// 401, 403 or 410: a signed address that expired, or access withdrawn.
        case expired
        /// 429 or a 5xx: the server is busy or restarting.
        case serverBusy
        /// 404.
        case notFound
        /// A media helper of the system crashed (`AVErrorMediaServicesWereReset`, -11819).
        case mediaServicesReset
        /// The decoder is busy for a moment (`AVErrorDecoderTemporarilyUnavailable`, -11839).
        case decoderBusy
        /// A codec or container this Apple TV cannot decode.
        case format
        /// The video is protected (FairPlay); only the page's own player can play it.
        case drm
        /// A live stream left behind its window, or a live playlist that stopped moving.
        case liveBehind
        /// Playback stopped without an error (`PlaybackWatchdog`).
        case stall
        /// The file answered with another length partway through (`PlaybackLoader.whenFileChanges`).
        case fileChanged
        /// Anything else.
        case other
    }

    /// One error of the chain AVFoundation reports: the error, then each underlying one.
    public struct ErrorCode: Equatable, Sendable {
        public var domain: String
        public var code: Int

        public init(_ domain: String, _ code: Int) {
            self.domain = domain
            self.code = code
        }
    }

    static let avFoundation = "AVFoundationErrorDomain"
    static let coreMedia = "CoreMediaErrorDomain"
    static let url = NSURLErrorDomain
    static let osStatus = NSOSStatusErrorDomain

    /// The failure an error chain and a server's status say. The status wins: AVFoundation wraps
    /// a segment's 429 in a generic URL error (`PlaybackFailure.httpStatus`). Without one, the codes
    /// decide; codes from AVFoundation's own header (tvOS 27.2 SDK, `AVError.h`) and the forum
    /// answers the research note cites for CoreMedia.
    public static func classify(_ chain: [ErrorCode], status: Int?) -> Failure {
        func has(_ domain: String, _ codes: Set<Int>) -> Bool {
            chain.contains { $0.domain == domain && codes.contains($0.code) }
        }
        // Protected content, not authorized, content key failures.
        if has(avFoundation, [-11831, -11835, -11836, -11860, -11889]) { return .drm }
        if has(avFoundation, [-11819]) { return .mediaServicesReset }
        if has(avFoundation, [-11839]) { return .decoderBusy }
        switch status {
        case 401?, 403?, 410?: return .expired
        case 404?: return .notFound
        case 408?, 429?: return .serverBusy
        case let status? where (500..<600).contains(status): return .serverBusy
        case let status? where (400..<500).contains(status): return .other
        default: break
        }
        // Content not updated (a live playlist that stopped), no longer playable.
        if has(avFoundation, [-11866, -11867]) { return .liveBehind }
        if has(url, [-1001, -1003, -1004, -1005, -1009, -1018, -1020]) { return .network }
        // What the loader fails a refused request with when the status went missing
        // (`PlaybackFailure.loaderError`); AVFoundation reported a 403 segment so (probe, `expire`).
        if has(url, [-1102]) { return .expired }
        if has(url, [-1100]) { return .notFound }
        // File format not recognized, failed to parse, decoder not found, decode failed,
        // undecodable media data, format unsupported; every variant disqualified (-12880);
        // codecs the device does not support (-15517).
        if has(avFoundation, [-11828, -11829, -11833, -11821, -11853, -11855, -11864])
            || has(coreMedia, [-12880, -15517]) || has(osStatus, [-12880, -15517])
        {
            return .format
        }
        return .other
    }

    /// What the player does next.
    public enum Step: Equatable, Sendable {
        /// A new item at the position, through the same loader, after `after` seconds.
        case recreate(after: TimeInterval)
        /// A new item at the position: the loader now sends the failed host's segments to the
        /// stream's other hosts (`SegmentMirrors`).
        case otherHosts
        /// The server's own wait (`SegmentRetry`), then a new item at the position.
        case waitForServer
        /// Wait until the network is back and the video's host answers, up to `maxNetworkWait`,
        /// then a new item at the position. AVFoundation rides out about 30 s of a dropped network
        /// by itself, then fails and never asks again (the research note's probe, `outage`).
        case waitForNetwork
        /// A new loader for the video's own address, so every playlist is fetched afresh, then a
        /// new item at the position: a playlist's signed segment addresses expired. Without the
        /// loader, a new item: AVFoundation fetches the playlists again for it.
        case reloadFromRoot
        /// Ask the page for the video's address again (its player's frame reloaded, as AirSurf
        /// does), then a new item at the position: the page's own address expired too.
        case freshLink
        /// A new player and item at the position: the system's media helper restarted.
        case newPlayer
        /// The same video once more with AVFoundation's own loading, as with Check Video Streams
        /// off, from the position: the last step before the alert for a video the browser's
        /// loader loaded (`Context.canPlayDirectly`). It replaced the alert's Play Without Checking
        /// button (owner, 2026-12-13): the viewer had nothing to judge it by.
        case playDirectly
        /// Nothing more to try: the alert, with what the failure says.
        case giveUp(Failure)
    }

    /// What the player knows when a failure comes.
    public struct Context: Equatable, Sendable {
        /// The video loads through the browser (Check Video Streams).
        public var usesLoader: Bool
        /// The failed request was on a host of a stream spread over several, and another may still
        /// work (`PlaybackLoader.segmentFailed`).
        public var otherHostMayWork: Bool
        /// The page can be asked for a fresh address (`Step.freshLink`).
        public var canAskPage: Bool
        /// The system says the network is there (`NWPathMonitor`).
        public var networkUp: Bool
        /// The video loads through the browser's loader, which refused nothing the stream named:
        /// playing it without the loader is one more try. After a refusal it is what a hostile page
        /// wants, so never (docs/engine.md, Check Video Streams).
        public var canPlayDirectly: Bool

        public init(
            usesLoader: Bool = false, otherHostMayWork: Bool = false, canAskPage: Bool = false, networkUp: Bool = true,
            canPlayDirectly: Bool = false
        ) {
            self.usesLoader = usesLoader
            self.otherHostMayWork = otherHostMayWork
            self.canAskPage = canAskPage
            self.networkUp = networkUp
            self.canPlayDirectly = canPlayDirectly
        }
    }

    /// The longest one wait for the network lasts. ffmpeg's `reconnect_delay_max` is 120 s too.
    public static let maxNetworkWait: TimeInterval = 120

    /// How long to wait before asking the host again, the `attempt`th time (from 0): 1, 2 and
    /// 4 seconds, then every 5.
    public static func networkProbeDelay(attempt: Int) -> TimeInterval {
        min(5, pow(2, Double(max(0, min(attempt, 8)))))
    }

    /// The steps one player takes, under one budget: at most `maxSteps`, all failures together,
    /// within `maxRecoveryTime` of the first failure, not counting the time spent waiting for the
    /// network (`waitedForNetwork`). After `renewAfter` seconds of playback past
    /// the last step the budget is whole again: a film that played on for minutes has a new
    /// problem, not the old one.
    public struct Ladder: Sendable {
        public static let maxSteps = 5
        public static let maxRecoveryTime: TimeInterval = 45
        public static let renewAfter: TimeInterval = 180

        public private(set) var stepsTaken = 0
        private var firstFailureAt: Double?
        /// Seconds spent waiting for the network: they do not count against `maxRecoveryTime`,
        /// which is for a broken stream, not a broken network.
        private var waited: TimeInterval = 0
        private var playedDirectly = false
        private var lastStepAt: Double?
        private var rungs: [Failure: Int] = [:]

        public init() {}

        /// Playback moved on at `now`.
        public mutating func playing(at now: Double) {
            guard let lastStepAt, now - lastStepAt >= Self.renewAfter else { return }
            self = Ladder()
        }

        /// The player waited `seconds` for the network.
        public mutating func waitedForNetwork(_ seconds: TimeInterval) {
            waited += max(0, seconds)
        }

        /// The next step for `failure` at `now`.
        public mutating func next(_ failure: Failure, _ context: Context, now: Double) -> Step {
            let start = firstFailureAt ?? now
            firstFailureAt = start
            guard stepsTaken < Self.maxSteps, now - start - waited <= Self.maxRecoveryTime else {
                return lastStep(for: failure, context)
            }
            let rung = rungs[failure, default: 0]
            guard let step = Self.step(for: failure, rung: rung, context) else {
                return lastStep(for: failure, context)
            }
            rungs[failure] = rung + 1
            stepsTaken += 1
            lastStepAt = now
            return step
        }

        /// When nothing else is left: playing without the loader once, past the budget too, unless
        /// the failure is one it cannot help (the network, a protected stream); else the alert.
        private mutating func lastStep(for failure: Failure, _ context: Context) -> Step {
            guard context.canPlayDirectly, !playedDirectly, ![.network, .drm].contains(failure) else {
                return .giveUp(failure)
            }
            playedDirectly = true
            stepsTaken += 1
            return .playDirectly
        }

        /// The `rung`th step for `failure`, nil when none is left.
        static func step(for failure: Failure, rung: Int, _ context: Context) -> Step? {
            if context.otherHostMayWork, ![.mediaServicesReset, .decoderBusy, .format, .drm].contains(failure) {
                return .otherHosts
            }
            let network: [Step] = Array(repeating: .waitForNetwork, count: 3)
            // Without the loader a new item fetches every playlist afresh too.
            let page: [Step] = [.reloadFromRoot] + (context.canAskPage ? [.freshLink] : [])
            let steps: [Step] =
                switch failure {
                case .network: network
                case .stall: context.networkUp ? [.recreate(after: 0), .reloadFromRoot] : network
                case .expired, .notFound: page
                case .serverBusy: Array(repeating: .waitForServer, count: SegmentRetry.maxRetries)
                case .mediaServicesReset: [.newPlayer]
                case .decoderBusy: [.recreate(after: 1)]
                case .liveBehind, .other: [.recreate(after: 0)]
                case .format, .drm, .fileChanged: []
                }
            return steps.indices.contains(rung) ? steps[rung] : nil
        }
    }
}

/// Finds playback that stopped without an error. AVFoundation can sit waiting forever, or keep its
/// clock running with no picture, and report nothing (docs/bugs/2026-12-05-film-source-stalls-after-seek.md,
/// Apple's forum thread 689704); hls.js, Shaka and ExoPlayer all watch for it. Fed a sample every
/// second; says once when the clock has not moved for `frozenLimit` while the viewer wants the
/// video to play, or has run `runawayLimit` past what is buffered.
public struct PlaybackWatchdog: Sendable {
    /// AVFoundation itself fails a dead network after about 30 s; a frozen picture is not worth
    /// waiting that long for, and a new item at the position costs a second or two.
    public static let frozenLimit: TimeInterval = 20
    public static let runawayLimit: TimeInterval = 8
    /// How far past the buffered end the clock may run before it counts.
    public static let runawayMargin: TimeInterval = 2

    public struct Sample: Equatable, Sendable {
        public var now: Double
        /// The item's time.
        public var time: Double
        /// The viewer asked to play: a rate above zero, or waiting to play at one.
        public var wantsToPlay: Bool
        /// The end of the buffered range around `time`, nil when unknown.
        public var bufferedEnd: Double?

        public init(now: Double, time: Double, wantsToPlay: Bool, bufferedEnd: Double? = nil) {
            self.now = now
            self.time = time
            self.wantsToPlay = wantsToPlay
            self.bufferedEnd = bufferedEnd
        }
    }

    private var lastTime: Double?
    private var movedAt: Double?
    private var runawaySince: Double?

    public init() {}

    /// Starts over: the item changed, the viewer paused or sought.
    public mutating func reset() {
        self = PlaybackWatchdog()
    }

    /// Whether `sample` is a stall; true once, then the watch starts over.
    public mutating func observe(_ sample: Sample) -> Bool {
        guard sample.wantsToPlay, sample.time.isFinite else {
            reset()
            return false
        }
        if lastTime.map({ abs(sample.time - $0) > 0.05 }) ?? true { movedAt = sample.now }
        lastTime = sample.time
        if let end = sample.bufferedEnd, sample.time > end + Self.runawayMargin {
            runawaySince = runawaySince ?? sample.now
        } else {
            runawaySince = nil
        }
        let frozen = movedAt.map { sample.now - $0 >= Self.frozenLimit } ?? false
        let runaway = runawaySince.map { sample.now - $0 >= Self.runawayLimit } ?? false
        guard frozen || runaway else { return false }
        reset()
        return true
    }
}
