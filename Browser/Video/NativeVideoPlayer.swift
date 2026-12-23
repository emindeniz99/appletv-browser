//
//  NativeVideoPlayer.swift
//  Browser
//
//  Plays a page's video in AVPlayerViewController. WebKit's own video full screen fails on
//  tvOS, so the browser reads the video's source and position from the page, pauses it, plays
//  the source here with the system transport bar (scrubbing, skip, info panel, Picture in
//  Picture), and gives the position back to the page when the player closes. In Picture in
//  Picture the session goes on with the full-screen player dismissed (`NativePlayerSession`). The page's
//  WebVTT subtitles are drawn over the video in the user's system caption style, with a
//  Subtitles menu in the transport bar.
//
//  Behaviour modelled on Nebula's native player (alan-maldonado/appletv-nebula-browser, which
//  has no licence, so no code of it is used): play a page's video in a native player and hand
//  the position back. Nebula draws its own transport bar; this one keeps AVKit's.
//

import AVKit
import BrowserCore
import MediaAccessibility
import UIKit

final class NativeVideoPlayer: NSObject {

    /// Finds the address, headers and cookies AVFoundation's own loading gets for Play Without
    /// Checking.
    typealias UncheckedSource = @MainActor () async -> (url: URL, headers: [String: String], cookies: [HTTPCookie])
    /// Asks the page for the video's address again (`Source.freshLink`).
    typealias FreshLink = @MainActor () async -> FreshSource?

    /// A fresh address from the page, with what to fetch it with, and a loader already prepared
    /// for it when the player loads through the browser.
    struct FreshSource {
        var url: URL
        var headers: [String: String]
        var cookies: [HTTPCookie]
        var loader: PlaybackLoader?
    }

    /// What to play and how to fetch it.
    struct Source {
        var url: URL
        var title: String
        var startTime: Double
        var autoplays: Bool
        /// Extra request headers (the page as Referer), only for the page's own site.
        var headers: [String: String]
        /// The page's cookies for the video's host, only for the page's own site.
        var cookies: [HTTPCookie]
        /// The tab's user agent; nil keeps AVFoundation's.
        var userAgent: String?
        /// The type to play the address as when its own says nothing useful (`PlaylistSniff`:
        /// an HLS playlist served as text/plain); nil leaves it to AVFoundation.
        var mimeType: String?
        /// The video's subtitle tracks, in menu order.
        var subtitles: [Subtitles] = []
        /// The track to start with; nil starts with subtitles off.
        var initialSubtitles: Int?
        /// `startTime` is a position remembered from an earlier session, not the page's own, so
        /// the player offers Start Over for a while.
        var isResuming = false
        /// The speed to start at, one of `PlaybackSpeed.rates`.
        var rate: Float = 1
        /// The subtitle delay remembered for this video (`SubtitleDelay`), in seconds.
        var subtitleDelay: Double = 0
        /// The subtitle file sent from the phone for this video before (`SubtitleFile`): added as
        /// the last track and shown.
        var subtitleFile: SubtitleFile.Entry?
        /// Remembered player choices (`PlayerChoices`) for a stream's own tracks: the audio
        /// language, and the subtitles when the video has no page subtitles of its own. The page's
        /// tracks get theirs through `initialSubtitles`.
        var audioLanguage: String?
        var streamSubtitles: PlayerChoices.Subtitles?
        /// Check Video Streams: every address the player loads goes through the browser, by
        /// this loader (`PlaybackLoader.prepare`, which has read the video's address already).
        /// Nil, the setting off: AVFoundation loads the playlist's addresses itself.
        var loader: PlaybackLoader?
        /// With `loader`: the address, headers and cookies a try without the loader gives AVFoundation,
        /// found when it is pressed (the first-hop check, `MediaRedirects.crossHostTarget`).
        var uncheckedSource: UncheckedSource?
        /// When the browser started on this video, for the time to its first picture in the log.
        var requestedAt = ContinuousClock.now
        /// Reloads the video's frame and waits for the address it loads then
        /// (`PlaybackRecovery.Step.freshLink`); nil when the page cannot be asked.
        var freshLink: FreshLink?
    }

    /// The video is a private tab's: the log gets no line that names it.
    private let isPrivate: Bool

    /// How the session ended, reported once when the player closes for good.
    struct Ending {
        /// Where the player stopped, in seconds; NaN when it never learned a time.
        var time: Double
        /// The item's duration, nil while unknown and for a live stream.
        var duration: Double?
        /// The position to write back into the page video (`NativePlayback.handbackTime`).
        var handbackTime: Double?
        /// The speed chosen in the player's speed menu when it closed.
        var rate: Float?
        /// The item was a live stream (its duration indefinite once ready).
        var isLive = false
        /// The player was playing when it closed.
        var wasPlaying = false
        /// The page video still exists to take the time back (`NativePlayerSession.handsBack`).
        var handsBack = true
        /// The subtitles the viewer chose in the player, when they changed them: Off or a track's
        /// language (`PlayerChoices`). Nil when unchanged, or a track without a language.
        var subtitles: PlayerChoices.Subtitles?
        /// The audio language the viewer chose in AVKit's menu, when they changed it.
        var audioLanguage: String?
    }

    /// One subtitle track: a WebVTT file to fetch, cues the page already had, or a file from the
    /// phone (`isFromPhone`, at most one).
    struct Subtitles {
        var name: String
        /// The track's language tag ("" for none), for Remember Subtitle Language.
        var language = ""
        var request: URLRequest?
        var cues: SubtitleTimeline?
        var isFromPhone = false
        /// A file the page's script fetched (`FetchedSubtitles`): read as SubRip or WebVTT, as a
        /// file from the phone is (`SubtitleFile.read`); a `<track>` file must be WebVTT.
        var readsAnyFormat = false
        /// The page track's name across updates (`LateSubtitles.key`); "" for the phone's file.
        var key = ""
    }

    let controller = AVPlayerViewController()
    /// A new one only after the system's media helper restarted (`replacePlayer`).
    private var player: AVPlayer
    private var statusObservation: NSKeyValueObservation?
    /// Full screen or in Picture in Picture, and whether the session has ended.
    private var session: NativePlayerSession
    /// `finish` ran: the session stopped and was reported.
    private var hasFinished = false
    /// The title the player shows (only "Private Tab" for a private tab), for the phone remote's
    /// Now Playing: in Picture in Picture the shown tab may be another one.
    let title: String
    private var timeObserver: Any?
    private var subtitles: [Subtitles]
    private var selectedSubtitles: Int?
    /// The viewer picked subtitles in this player, Off included, in its menu or from the phone:
    /// subtitles that arrive later leave that choice alone (`LateSubtitles`).
    private var viewerPickedSubtitles = false
    /// Seconds the page's cues are shown later (negative: earlier), from the Subtitle Delay menu.
    private var subtitleDelay: Double
    private var subtitleTask: Task<Void, Never>?
    private let subtitleBackground = UIView()
    private let subtitleLabel = UILabel()
    /// Pins the subtitle box to the bottom of the picture; raised while the transport bar shows.
    private var subtitleBottom: NSLayoutConstraint?
    /// Whether AVKit reported its transport bar on screen, and the lift after a jump in time,
    /// which shows AVKit's short progress bar without that report (`SubtitleLift`).
    private var isTransportBarVisible = false
    private var subtitleLift = SubtitleLift()
    private var liftEndTask: Task<Void, Never>?
    /// Select held: double speed until it is let go (`HeldDoubleSpeed`), with a badge saying so.
    private var heldSpeed = HeldDoubleSpeed()
    private let speedBadge = PaddedLabel()
    private lazy var speedHold: UILongPressGestureRecognizer = {
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handleSpeedHold(_:)))
        hold.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        hold.allowedTouchTypes = []
        hold.minimumPressDuration = HeldDoubleSpeed.minimumPressDuration
        hold.delegate = self
        return hold
    }()
    /// The user's caption style, read when the player opens and again when it changes.
    private var captionStyle = CaptionStyle(system: .current)
    private var captionStyleObserver: (any NSObjectProtocol)?
    /// Subtitle files come from an ephemeral session: no cookie jar, cache or credentials,
    /// so the only cookies sent are the page's own, set on the request.
    private static let subtitleSession = URLSession(configuration: .browserEphemeral(resourceTimeout: 20))
    /// The largest WebVTT file fetched: 2 MB, as for one sent from the phone
    /// (`SubtitleTransfer.maxFileBytes`); a film's subtitles are a few hundred KB.
    private static let maxSubtitleBytes = 2 * 1024 * 1024
    /// Presents the player again when Picture in Picture hands it back.
    var restoreUserInterface: ((AVPlayerViewController, @escaping (Bool) -> Void) -> Void)?
    /// Called with true once the video is in Picture in Picture, false once it is back full screen.
    var onPictureInPictureChange: ((Bool) -> Void)?
    /// Called once, when the player is closed for good.
    var onFinish: ((Ending) -> Void)?
    /// Called after the player closed on a protected stream (FairPlay) and handed its video back,
    /// playing: the page's own player, with the page's key server, plays it there.
    var onPlayInPage: (() -> Void)?
    /// `keepInPage` closed the player: the page's video plays on after the hand-back.
    private var handsBackPlaying = false
    /// Can't Play This Video offers Play in the Page: a format Apple TV's decoders cannot open,
    /// which the page's own player may (`onPlayInPage`).
    private var offersPage = false
    /// A decoder said it cannot open the video's format: a later try without the loader fails
    /// with a vaguer error ("Operation Stopped"), and the alert still names the format.
    private var formatFailed = false
    /// Video Streams (C20): set when the page loaded a stream besides the one playing. The
    /// transport bar's button asks the browser for its chooser, which shows over the player.
    var onChooseStream: (() -> Void)? {
        didSet { updateTransportBarMenus() }
    }
    /// The viewer chose another of the page's streams: the session ends without handing its time
    /// back, since the next player takes the page's video at once.
    private var switchesStream = false
    /// Called with the new delay each time the viewer changes it in the Subtitle Delay menu.
    var onSubtitleDelayChange: ((Double) -> Void)?
    /// Called with a file from the phone once it is added, and with nil once it is removed, to
    /// remember it for this video.
    var onSubtitleFileChange: ((SubtitleFile.Entry?) -> Void)?
    /// Called every 10 s of playback with the position to keep (`PlaybackResume.Checkpoints`) and
    /// the duration when known, so a crash or a kill of the app does not lose it.
    var onCheckpoint: ((Double, Double?) -> Void)?
    /// Skip Sponsored Segments: which marked segment to skip as the time moves. It sees the time
    /// from the start, so segments that arrive late (`skipSponsorSegments`) are judged by how
    /// playback reached them.
    private var sponsorSkipper = SponsorSkipper()
    /// The skip notice and the lines over the picture, and the end that waits for Undo Skip alone.
    private var notices = PlayerNotices()
    /// Follows `notices` as each one's time ends (`refreshNotices`).
    private var noticeTask: Task<Void, Never>?
    /// Undo Skip while it is offered.
    private var undoAction: UIAction?
    /// SponsorBlock's answer until the video's length, which tells its cut, is known.
    private var arrivedSegments: (segments: [SponsorSegment], categories: Set<SponsorCategory>)?
    /// What the last skip left out ("Skipped: Sponsor"), shown with the notice: AVKit's contextual
    /// action fits about 210 points of title and cuts the rest, so the action says only Undo Skip.
    private let skipBadge = PaddedLabel()
    private var checkpoints = PlaybackResume.Checkpoints()
    /// A failure waiting for the player to be on screen (`PlaybackFailure.Pending`).
    private var failures = PlaybackFailure.Pending()
    /// Every step this player takes after a failure or a stall, under one budget
    /// (`PlaybackRecovery.Ladder`).
    private var ladder = PlaybackRecovery.Ladder()
    /// Finds playback that stopped without an error (`PlaybackWatchdog`), sampled every second.
    private var watchdog = PlaybackWatchdog()
    private var watchdogTask: Task<Void, Never>?
    /// The item a recovery step is working on: its further failures are the same failure.
    private weak var recoveringItem: AVPlayerItem?
    private var mediaServicesObserver: (any NSObjectProtocol)?
    /// The address played; a fresh one from the page replaces it (`freshLink`).
    private var sourceURL: URL
    private let freshLink: FreshLink?
    /// Remembered choices for the stream's own tracks, applied once the item is ready.
    private let rememberedAudio: String?
    private let rememberedStreamSubtitles: PlayerChoices.Subtitles?
    /// The page subtitles the player started with, and the stream's own audio and subtitle
    /// options once applied: what the viewer changed is what differs at the end.
    private var startedSubtitles: Int?
    private var startedAudio: AVMediaSelectionOption?
    private var startedLegible: AVMediaSelectionOption?
    private var audibleGroup: AVMediaSelectionGroup?
    private var legibleGroup: AVMediaSelectionGroup?
    /// Called when the viewer chooses Open in Infuse on Can't Play This Video, with Infuse's play
    /// link (the address and the player's position).
    var onOpenInInfuse: ((URL) -> Void)?
    private var failureObserver: (any NSObjectProtocol)?
    private var endObserver: (any NSObjectProtocol)?
    private var mediaSelectionObserver: (any NSObjectProtocol)?
    /// Loads every address through the browser; nil with Check Video Streams off, and after Play
    /// Without Checking.
    private var loader: PlaybackLoader?
    private var readyObservation: NSKeyValueObservation?
    /// The asset's options (Referer, cookies, agent), for every later asset.
    private var assetOptions: [String: Any]
    /// `Source.uncheckedSource`.
    private let uncheckedSource: UncheckedSource?
    /// Where the video started, and whether it plays at once, for a try without the loader.
    private let startTime: Double
    private let autoplays: Bool

    /// `hidesNowPlaying` (Hide What's Playing from Other Devices): on tvOS AVKit always publishes
    /// the item to the system's Now Playing (`updatesNowPlayingInfoCenter` is iOS-only in the SDK,
    /// and on tvOS its setter raises "not available on this platform", however it is called:
    /// docs/bugs/2026-11-08-kvc-now-playing-crash.md), so
    /// the item carries only a neutral title, the app's name, and no site or picture
    /// (docs/privacy.md, Now Playing, says what still shows).
    init(source: Source, session: NativePlayerSession, isPrivate: Bool, hidesNowPlaying: Bool = false) {
        self.isPrivate = isPrivate
        var options: [String: Any] = [:]
        if !source.headers.isEmpty {
            // Not a documented key, but AVFoundation has honoured it since iOS 7; without it
            // there is no way to send a Referer.
            options["AVURLAssetHTTPHeaderFieldsKey"] = source.headers
        }
        if !source.cookies.isEmpty { options[AVURLAssetHTTPCookiesKey] = source.cookies }
        if let userAgent = source.userAgent { options[AVURLAssetHTTPUserAgentKey] = userAgent }
        if let mimeType = source.mimeType { options[AVURLAssetOverrideMIMETypeKey] = mimeType }
        // The asset keeps its options with the loader too: AVFoundation fetches a stream's
        // segments itself, after the loader's redirect, with them.
        let (asset, loader) = PlaybackLoader.makeAsset(url: source.url, options: options, loader: source.loader)
        self.loader = loader
        uncheckedSource = source.uncheckedSource
        freshLink = source.freshLink
        assetOptions = options
        startTime = source.startTime
        autoplays = source.autoplays
        let item = AVPlayerItem(asset: asset)
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = (hidesNowPlaying ? AppInfo.displayName : source.title) as NSString
        title.extendedLanguageTag = "und"
        item.externalMetadata = [title]
        player = AVPlayer(playerItem: item)
        if TestMode.muteMedia {
            player.isMuted = true
            Diagnostics.log(.video, "Mute flag: muted the native player")
        }
        subtitles = source.subtitles
        if let file = source.subtitleFile {
            subtitles.append(Subtitles(name: file.name, cues: SubtitleTimeline(cues: file.cues), isFromPhone: true))
        }
        subtitleDelay = SubtitleDelay.clamped(source.subtitleDelay)
        sourceURL = source.url
        rememberedAudio = source.audioLanguage
        rememberedStreamSubtitles = source.streamSubtitles
        self.session = session
        self.title = source.title
        super.init()

        watchFile()
        controller.player = player
        // Match Content (C11): with the TV's Settings > Video and Audio > Match Content on, AVKit
        // switches the TV to the video's frame rate and dynamic range while the player is full
        // screen, and back when it closes. Only an opt-in: with the setting off nothing changes.
        // Set before the player is presented, as AVKit asks.
        controller.appliesPreferredDisplayCriteriaAutomatically = true
        controller.allowsPictureInPicturePlayback = true
        controller.speeds = Self.speeds
        // `play()` starts at the default rate, and the speed menu shows it as selected.
        player.defaultRate = source.rate
        controller.delegate = self
        installSubtitleView()
        installSpeedHold()
        installSkipBadge()
        // A file sent from the phone for this video was chosen for it: it wins over the page's.
        selectSubtitles(source.subtitleFile != nil ? subtitles.count - 1 : source.initialSubtitles)
        startedSubtitles = selectedSubtitles
        observeTime()

        observe(item, start: source.startTime, isResuming: source.isResuming)
        startWatchdog()
        // A crashed media helper leaves the player unable to play anything (Apple's forum thread
        // 695621): the ladder makes a new player.
        mediaServicesObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let item = self.player.currentItem else { return }
                Diagnostics.log(.video, "Native player: the system's media services were reset")
                self.recover(
                    from: .mediaServicesReset, item: item, error: AVError(.mediaServicesWereReset) as NSError,
                    answer: (status: nil, url: nil, kind: "player"))
            }
        }
        // The time to the first picture, from the browser's start on the video: what the loader
        // costs, read on the TV from the log (docs/device-checklist.md).
        let requestedAt = source.requestedAt
        readyObservation = controller.observe(\.isReadyForDisplay, options: [.new]) { [weak self] controller, _ in
            let isReady = controller.isReadyForDisplay
            Task { @MainActor in
                guard isReady, let self, self.readyObservation != nil else { return }
                self.readyObservation = nil
                let elapsed = ContinuousClock.now - requestedAt
                let milliseconds =
                    elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000
                let loads = self.loader == nil ? "by AVFoundation" : "through the browser"
                Diagnostics.log(.video, "Native player: first picture after \(milliseconds) ms, loaded \(loads)")
                if self.loader?.lacksSubtitles == true {
                    Diagnostics.log(.video, "Native player: none of the film's subtitles can be shown")
                    self.showLine(
                        String(
                            localized: "This video's subtitles are in a format Apple TV can't show.",
                            comment:
                                "A line shown for a few seconds over a video as it starts: it has subtitles, but none the player can show"
                        ))
                }
                if TestMode.playerPause > 0 { self.pauseForTest(TestMode.playerPause) }
            }
        }
    }

    /// `TestMode.playerPause`: a pause of `seconds`, 8 s after the first picture.
    private func pauseForTest(_ seconds: Double) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            self?.player.pause()
            try? await Task.sleep(for: .seconds(seconds))
            self?.player.play()
        }
    }

    /// Watches `item`: starts it where the page was once it is ready, and reports its failures and
    /// the system's choice of subtitles. Called again for each new item.
    private func observe(_ item: AVPlayerItem, start: Double, isResuming: Bool) {
        // Seek before the first frame, so playback starts where the page was.
        let autoplays = autoplays
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            Task { @MainActor in
                if item.status == .failed, let error = item.error {
                    self?.playbackFailed(error, item: item)
                }
                guard let self, item.status == .readyToPlay, self.statusObservation != nil else { return }
                self.statusObservation = nil
                self.startPlayback(at: start, autoplays: autoplays)
                await self.applyRememberedTracks(of: item)
                self.keepGeneratedSubtitlesOff()
                if isResuming { self.offerStartOver() }
            }
        }
        if let failureObserver { NotificationCenter.default.removeObserver(failureObserver) }
        // A stream that breaks off midway (a segment that no longer loads) fails here instead.
        failureObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? any Error
            MainActor.assumeIsolated {
                self?.playbackFailed(error ?? CocoaError(.fileReadUnknown), item: item)
            }
        }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.playedToEnd(item) }
        }
        if let mediaSelectionObserver { NotificationCenter.default.removeObserver(mediaSelectionObserver) }
        // The system's own choice of subtitles (tvOS 27's generated ones among them) arrives here.
        mediaSelectionObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.mediaSelectionDidChangeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepGeneratedSubtitlesOff() }
        }
    }

    /// The video played to its end: the player closes and hands the end back to the page
    /// (`NativePlayerSession.Event.playedToEnd`).
    private func playedToEnd(_ item: AVPlayerItem) {
        guard item === player.currentItem, !hasFinished else { return }
        handle(.playedToEnd)
    }

    /// What Now Playing and the info panel show besides the title: the site, as the subtitle, and
    /// the page's image. AVKit publishes the item's metadata to Now Playing itself.
    func setNowPlaying(site: String?, artwork: UIImage?) {
        guard let item = player.currentItem else { return }
        var metadata = item.externalMetadata.filter {
            $0.identifier != .iTunesMetadataTrackSubTitle && $0.identifier != .commonIdentifierArtwork
        }
        if let site {
            let subtitle = AVMutableMetadataItem()
            subtitle.identifier = .iTunesMetadataTrackSubTitle
            subtitle.value = site as NSString
            subtitle.extendedLanguageTag = "und"
            metadata.append(subtitle)
        }
        if let data = artwork?.pngData() {
            let image = AVMutableMetadataItem()
            image.identifier = .commonIdentifierArtwork
            image.value = data as NSData
            image.dataType = kCMMetadataBaseDataType_PNG as String
            image.extendedLanguageTag = "und"
            metadata.append(image)
        }
        item.externalMetadata = metadata
    }

    /// The player is on screen: a failure that came while it was animating in shows now.
    func playerDidAppear() {
        if let failure = failures.playerAppeared() { showFailure(failure) }
        Diagnostics.log(
            .video,
            "Native player: Picture in Picture \(AVPictureInPictureController.isPictureInPictureSupported() ? "supported" : "not supported on this device")"
        )
        let matching = controller.view.window?.avDisplayManager.isDisplayCriteriaMatchingEnabled
        Diagnostics.log(
            .video,
            "Native player: match frame rate \(controller.appliesPreferredDisplayCriteriaAutomatically ? "on" : "off"), "
                + "the TV's Match Content \(matching.map { $0 ? "on" : "off" } ?? "unknown")")
    }

    /// AVPlayer cannot play the video: logs it, reads what the server answered, and hands the
    /// failure to the recovery ladder (`PlaybackRecovery`), which says the next step: play on from
    /// another of the stream's hosts, wait out the server, a new item or player at the position,
    /// or the alert.
    private func playbackFailed(_ error: any Error, item: AVPlayerItem) {
        // A failure of an item replaced since (playing on, without the loader) is old news, and
        // one being recovered already is the same failure again (status and failure to play to
        // the end both report it).
        guard item === player.currentItem, item !== recoveringItem else { return }
        let nsError = error as NSError
        Diagnostics.log(.video, "Native player failed: \(DiagnosticsLog.failure(nsError, isPrivate: isPrivate))")
        let answer = Self.serverAnswer(to: nsError, in: item, loaderStatus: loader?.lastStatus)
        if let status = answer.status {
            Diagnostics.log(.video, "Native player: the server answered \(status) for a \(answer.kind)")
        }
        let failure: PlaybackRecovery.Failure =
            loader?.isProtected == true
            ? .drm
            // A fresh address from the page can be a manifest the browser cannot convert.
            : loader?.refusedDash != nil
                ? .format
                : PlaybackRecovery.classify(Self.chain(of: nsError), status: answer.status)
        recover(from: failure, item: item, error: nsError, answer: answer)
    }

    /// The error and each underlying one, for `PlaybackRecovery.classify`.
    private static func chain(of error: NSError) -> [PlaybackRecovery.ErrorCode] {
        var chain = [PlaybackRecovery.ErrorCode(error.domain, error.code)]
        var underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        while let next = underlying, chain.count < 8 {
            chain.append(PlaybackRecovery.ErrorCode(next.domain, next.code))
            underlying = next.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return chain
    }

    /// Takes the ladder's next step for `failure` of `item`.
    private func recover(
        from failure: PlaybackRecovery.Failure, item: AVPlayerItem, error nsError: NSError,
        answer: (status: Int?, url: URL?, kind: String)
    ) {
        guard !hasFinished, item === player.currentItem, item !== recoveringItem else { return }
        // A segment that failed on one of the hosts a stream spreads its segments over plays on
        // from the stream's other hosts (`PlaybackLoader.segmentFailed`), once per host.
        let otherHost = answer.url.map { loader?.segmentFailed($0, status: answer.status) ?? false } ?? false
        let context = PlaybackRecovery.Context(
            usesLoader: loader != nil, otherHostMayWork: otherHost, canAskPage: freshLink != nil,
            networkUp: NetworkPath.shared.isSatisfied,
            // AVFoundation cannot read a DASH manifest by itself.
            canPlayDirectly: loader.map { !$0.hasRefused && !$0.isDASH } ?? false)
        if failure == .format { formatFailed = true }
        let step = ladder.next(failure, context, now: CACurrentMediaTime())
        Diagnostics.log(.video, "Native player: failure (\(failure.rawValue)); next step \(step)")
        switch step {
        case .otherHosts:
            recreateItem(because: "with the stream's other hosts")
        case .recreate(let delay):
            recoveringItem = item
            Task { @MainActor [weak self] in
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                guard let self, !self.hasFinished, self.player.currentItem === item else { return }
                // A live stream that fell out of its window starts again at its live edge.
                self.recreateItem(
                    because: "after the failure (\(failure.rawValue))", from: failure == .liveBehind ? 0 : nil)
            }
        case .waitForServer:
            // A host said "later" (429, 503): wait what it asks, within bounds, then play on.
            recoveringItem = item
            Task { @MainActor [weak self] in
                let passed: Bool
                if let url = answer.url, let loader = self?.loader {
                    passed = await loader.waitOutRefusal(of: url)
                } else {
                    try? await Task.sleep(for: .seconds(SegmentRetry.defaultWait))
                    passed = true
                }
                guard let self, !self.hasFinished, self.player.currentItem === item else { return }
                if passed {
                    self.recreateItem(because: "after the server's wait")
                } else {
                    self.reportFailure(nsError, answer: answer, as: failure)
                }
            }
        case .waitForNetwork:
            recoveringItem = item
            let probe = answer.url.map { MediaLoaderAddress.original(of: $0)?.url ?? $0 } ?? sourceURL
            Task { @MainActor [weak self] in
                await self?.waitForNetwork(item: item, probe: probe, error: nsError, answer: answer)
            }
        case .reloadFromRoot:
            recoveringItem = item
            Task { @MainActor [weak self] in
                guard let self, let old = self.loader else {
                    self?.recreateItem(because: "with every playlist fetched again")
                    return
                }
                let fresh = await old.renewed(for: self.sourceURL)
                guard !self.hasFinished, self.player.currentItem === item, self.loader === old else {
                    fresh.close()
                    return
                }
                old.close()
                self.loader = fresh
                self.watchFile()
                self.recreateItem(because: "with every playlist fetched again")
            }
        case .freshLink:
            recoveringItem = item
            Task { @MainActor [weak self] in
                await self?.playFreshLink(item: item, error: nsError, answer: answer)
            }
        case .newPlayer:
            replacePlayer()
        case .playDirectly:
            playWithoutLoader(after: failure)
        case .giveUp(.drm) where onPlayInPage != nil:
            keepInPage(because: "the stream is protected (FairPlay)")
        case .giveUp:
            reportFailure(nsError, answer: answer, as: failure)
        }
    }

    /// Waits for the network and the host at `probe` to answer, up to `maxNetworkWait`, asking
    /// every few seconds (`networkProbeDelay`), then plays on from the position. The wait does not
    /// count against the ladder's time budget: a network that comes back after a minute is no
    /// broken stream.
    private func waitForNetwork(
        item: AVPlayerItem, probe: URL, error nsError: NSError, answer: (status: Int?, url: URL?, kind: String)
    ) async {
        let started = CACurrentMediaTime()
        var attempt = 0
        var isBack = false
        while CACurrentMediaTime() - started < PlaybackRecovery.maxNetworkWait {
            try? await Task.sleep(for: .seconds(PlaybackRecovery.networkProbeDelay(attempt: attempt)))
            attempt += 1
            guard !hasFinished, player.currentItem === item else { return }
            guard NetworkPath.shared.isSatisfied else { continue }
            if await hostAnswers(probe) {
                isBack = true
                break
            }
        }
        guard !hasFinished, player.currentItem === item else { return }
        let waited = CACurrentMediaTime() - started
        ladder.waitedForNetwork(waited)
        if isBack {
            recreateItem(because: "after the network came back in \(Int(saturating: waited.rounded())) s")
        } else {
            Diagnostics.log(
                .video, "Native player: the network did not come back in \(Int(saturating: waited.rounded())) s")
            reportFailure(nsError, answer: answer, as: .network)
        }
    }

    /// Whether the host of `url` answers at all: through the loader with its request rules, else
    /// with the asset's headers.
    private func hostAnswers(_ url: URL) async -> Bool {
        if let loader { return await loader.hostAnswers(url) }
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        for (name, value) in assetOptions["AVURLAssetHTTPHeaderFieldsKey"] as? [String: String] ?? [:] {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return (try? await Self.probeSession.data(for: request))?.1 is HTTPURLResponse
    }

    private static let probeSession = URLSession(configuration: .browserEphemeral(resourceTimeout: 6))

    /// Asks the page for the video's address again (`Source.freshLink`) and plays on from the
    /// position with what it gives; the alert when it gives nothing. The log says how long the
    /// page took: a frame reload costs the page's own load and its player's start.
    private func playFreshLink(
        item: AVPlayerItem, error nsError: NSError, answer: (status: Int?, url: URL?, kind: String)
    ) async {
        let asked = ContinuousClock.now
        let fresh = await freshLink?()
        let took = (ContinuousClock.now - asked).components
        let milliseconds = took.seconds * 1000 + took.attoseconds / 1_000_000_000_000_000
        guard !hasFinished, player.currentItem === item else {
            fresh?.loader?.close()
            return
        }
        guard let fresh else {
            Diagnostics.log(.video, "Native player: the page gave no fresh address in \(milliseconds) ms")
            reportFailure(nsError, answer: answer, as: .expired)
            return
        }
        Diagnostics.log(.video, "Native player: a fresh address from the page after \(milliseconds) ms")
        loader?.close()
        loader = fresh.loader
        watchFile()
        sourceURL = fresh.url
        assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = fresh.headers.isEmpty ? nil : fresh.headers
        assetOptions[AVURLAssetHTTPCookiesKey] = fresh.cookies.isEmpty ? nil : fresh.cookies
        recreateItem(because: "with the page's fresh address")
    }

    /// The loader's report of a file that changed partway through, for the loader in use now.
    private func watchFile() {
        loader?.whenFileChanges { [weak self] in
            Task { @MainActor in self?.fileChanged() }
        }
    }

    /// Tells the user the video cannot play, once: the reason, what the server answered and the
    /// host that answered.
    private func reportFailure(
        _ nsError: NSError, answer: (status: Int?, url: URL?, kind: String), as kind: PlaybackRecovery.Failure
    ) {
        if TestMode.mediaAddressLog {
            // What AVFoundation itself fetched and failed on: segments and redirects never reach the loader.
            var underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
            while let error = underlying {
                Diagnostics.log(
                    .video, "Media address log: underlying \(error.domain) \(error.code) \(error.userInfo)")
                underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
            }
            for event in player.currentItem?.errorLog()?.events ?? [] {
                Diagnostics.log(
                    .video,
                    "Media address log: error log \(event.errorDomain) \(event.errorStatusCode) "
                        + "\(event.errorComment ?? "") \(event.uri ?? "")")
            }
            for event in player.currentItem?.accessLog()?.events ?? [] {
                Diagnostics.log(
                    .video, "Media address log: access log \(event.uri ?? "") server \(event.serverAddress ?? "")")
            }
        }
        let failingHost = answer.url.flatMap { MediaLoaderAddress.original(of: $0)?.url ?? $0 }?.host()
        // AVFoundation's own texts for these say nothing a viewer can use ("Cannot Open", "The
        // operation could not be completed"): what happened, in plain words, as the line for a
        // video that stays with the site says it (`VideoReason`).
        let kind = formatFailed && kind != .network ? .format : kind
        let reason =
            switch kind {
            case .format: (loader?.refusedDash ?? .format).text
            case .network: VideoReason.network.text
            default: nsError.localizedDescription
            }
        offersPage = kind == .format && onPlayInPage != nil
        guard !hasFinished,
            let failure = failures.failed(
                PlaybackFailure(reason: reason, url: sourceURL, status: answer.status, failingHost: failingHost))
        else { return }
        showFailure(failure)
    }

    /// The loader found the video's file answering with another length partway through: the bytes
    /// AVFoundation has are from another file, and it would ask for the failed range forever.
    private func fileChanged() {
        guard !hasFinished, let item = player.currentItem else { return }
        Diagnostics.log(.video, "Native player: the video's file changed while it played; stopped")
        player.pause()
        recover(
            from: .fileChanged, item: item, error: URLError(.badServerResponse) as NSError,
            answer: (status: nil, url: nil, kind: "file"))
    }

    /// What a server answered, as far as AVFoundation tells: the HTTP status in the error's texts
    /// or its error log (`PlaybackFailure.httpStatus`), and the address of the request it answered
    /// with the kind of request, from the newest error log event that names a status.
    private static func serverAnswer(
        to error: NSError, in item: AVPlayerItem, loaderStatus: Int?
    ) -> (status: Int?, url: URL?, kind: String) {
        var texts = [error.localizedDescription]
        var underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        while let next = underlying {
            texts.append(next.localizedDescription)
            underlying = next.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        let events = item.errorLog()?.events ?? []
        let failed = events.last { PlaybackFailure.httpStatus(in: [$0.errorComment ?? ""]) != nil }
        // The loader's own refusals reach the player without the status (`PlaybackLoader.lastStatus`).
        let status =
            PlaybackFailure.httpStatus(in: texts)
            ?? failed.flatMap { PlaybackFailure.httpStatus(in: [$0.errorComment ?? ""]) }
            ?? loaderStatus
        let url = failed?.uri.flatMap(URL.init(string:))
        let kind =
            url.flatMap { MediaLoaderAddress.original(of: $0)?.kind.rawValue }
            ?? (url.map { ["m3u8", "m3u"].contains($0.pathExtension.lowercased()) ? "playlist" : "segment" }
                ?? "request")
        return (status, url, kind)
    }

    /// Where a new item starts: where the player stopped, or where the video started when it
    /// never got that far. A new item that failed before its clock reached its start still says
    /// 0 s, so its start holds until then (`itemStart`).
    private var resumePosition: Double {
        if let itemStart { return itemStart }
        let position = player.currentTime().seconds
        return position.isFinite && position > startTime ? position : startTime
    }

    /// The start of an item made by `replaceItem`, until its clock gets there.
    private var itemStart: Double?
    /// When the player last stopped wanting to play, for a live stream's resume
    /// (`MediaSeek.liveResume`).
    private var pausedSince: Double?

    /// Plays the same video again in this player, through the same loader, from where it stopped:
    /// the loader now sends the failed host's segments to the stream's other hosts, the host that
    /// said "later" has had its wait, or the old item stalled. `reason` ends the log line.
    private func recreateItem(because reason: String, from position: Double? = nil) {
        let start = position ?? resumePosition
        Diagnostics.log(.video, "Native player: playing on from \(Int(saturating: start)) s \(reason)")
        let (asset, _) = PlaybackLoader.makeAsset(url: sourceURL, options: assetOptions, loader: loader)
        replaceItem(with: asset, from: start)
    }

    /// Puts a new item for `asset` in the player, starting at `start`, with the old item's
    /// metadata: every way this player plays its video again goes through here.
    private func replaceItem(with asset: AVURLAsset, from start: Double) {
        let item = AVPlayerItem(asset: asset)
        item.externalMetadata = player.currentItem?.externalMetadata ?? []
        recoveringItem = nil
        watchdog.reset()
        itemStart = start > 0 ? start : nil
        observe(item, start: start, isResuming: false)
        player.replaceCurrentItem(with: item)
    }

    /// A new player with a new item at the position: after the system's media helper restarted,
    /// the old one plays nothing (Apple's forum threads 695621 and 700853).
    private func replacePlayer() {
        let start = resumePosition
        Diagnostics.log(.video, "Native player: a new player from \(Int(saturating: start)) s")
        let old = player
        if let timeObserver { old.removeTimeObserver(timeObserver) }
        timeObserver = nil
        old.pause()
        let (asset, _) = PlaybackLoader.makeAsset(url: sourceURL, options: assetOptions, loader: loader)
        let fresh = AVPlayer()
        fresh.defaultRate = old.defaultRate
        fresh.isMuted = old.isMuted
        player = fresh
        controller.player = fresh
        observeTime()
        replaceItem(with: asset, from: start)
        old.replaceCurrentItem(with: nil)
    }

    /// The player's time, ten times a second: subtitles, checkpoints and the subtitle lift.
    private func observeTime() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.playbackTimeChanged(to: time.seconds) }
        }
    }

    /// Samples the player every second for `PlaybackWatchdog`, and renews the ladder's budget once
    /// playback has gone on long enough.
    private func startWatchdog() {
        watchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !self.hasFinished else { return }
                self.watchdogTick()
            }
        }
    }

    private func watchdogTick() {
        // The bound on a held end, if nothing else let it go (`PlayerNotices.longestHold`).
        releaseEnd()
        guard let item = player.currentItem, item !== recoveringItem else { return }
        let now = CACurrentMediaTime()
        let time = player.currentTime().seconds
        // Waiting to play counts as wanting to: a seek that never lands sits there with rate 0.
        // An item still opening counts too, so one that never gets ready is found.
        // Held before its end for Undo Skip it does not: the clock nearly stands still on purpose.
        let wantsToPlay =
            !notices.isHoldingEnd
            && (player.rate != 0 || player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                || (item.status == .unknown && autoplays))
        if player.timeControlStatus == .playing { ladder.playing(at: now) }
        if !wantsToPlay {
            pausedSince = pausedSince ?? now
        } else if let since = pausedSince {
            pausedSince = nil
            resumeLive(item, pausedFor: now - since)
        }
        // The end of the buffered range the clock is in, or of the last one before it; none
        // reported says nothing.
        let ranges = item.loadedTimeRanges.map(\.timeRangeValue).filter { $0.start.seconds - 0.5 <= time }
        let bufferedEnd = ranges.map(\.end.seconds).max()
        let sample = PlaybackWatchdog.Sample(
            now: now, time: time, wantsToPlay: wantsToPlay,
            bufferedEnd: player.timeControlStatus == .playing ? bufferedEnd : nil)
        guard watchdog.observe(sample) else { return }
        Diagnostics.log(
            .video,
            "Native player: stalled at \(Int(saturating: time)) s (\(player.timeControlStatus == .playing ? "the clock ran past the buffer" : "the clock stopped"))"
        )
        // A stall with the video's host silent is the network's: waiting for it beats new items
        // that stall the same way.
        recoveringItem = item
        Task { @MainActor [weak self] in
            guard let self else { return }
            let answers = NetworkPath.shared.isSatisfied ? await self.hostAnswers(self.sourceURL) : false
            guard !self.hasFinished, self.player.currentItem === item else { return }
            self.recoveringItem = nil
            if !answers { Diagnostics.log(.video, "Native player: the video's host does not answer") }
            self.recover(
                from: answers ? .stall : .network, item: item,
                error: URLError(answers ? .timedOut : .networkConnectionLost) as NSError,
                answer: (status: nil, url: answers ? nil : self.sourceURL, kind: "player"))
        }
    }

    /// Closes the player and gives the video back to the page, playing, where WebKit's own player
    /// plays it: a protected stream, with the page's key server (no alert: nothing failed that the
    /// viewer can change), or a format the viewer asked the page to try (Play in the Page).
    private func keepInPage(because reason: String) {
        Diagnostics.log(.video, "Native player: \(reason); handed back to the page's own player")
        handsBackPlaying = true
        let playInPage = onPlayInPage
        let close = { [weak self] in
            self?.finish()
            playInPage?()
        }
        if let presenting = controller.presentingViewController {
            presenting.dismiss(animated: true, completion: close)
        } else {
            close()
        }
    }

    /// Closes the player for another of the page's streams the viewer chose (Video Streams); `next`
    /// runs once it is off screen, to open the next player.
    func closeForAnotherStream(then next: @escaping () -> Void) {
        Diagnostics.log(.video, "Native player: closed for another stream the viewer chose")
        switchesStream = true
        let close = { [weak self] in
            self?.finish()
            next()
        }
        if let presenting = controller.presentingViewController {
            presenting.dismiss(animated: true, completion: close)
        } else {
            close()
        }
    }

    /// After a pause of a few seconds, a live stream whose window moved on past the position goes
    /// near its live edge (`MediaSeek.liveResume`): AVFoundation would play on from what it still
    /// holds, behind live for good.
    private func resumeLive(_ item: AVPlayerItem, pausedFor seconds: Double) {
        let state = seekState(of: item)
        guard seconds >= 5, state.duration == nil, let start = state.seekable.map(\.start).min(),
            let edge = state.seekable.map(\.end).max()
        else { return }
        Diagnostics.log(
            .video,
            "Native player: a live stream played again after \(Int(saturating: seconds)) s at \(Int(saturating: state.time)) s, "
                + "its window \(Int(saturating: start)) to \(Int(saturating: edge)) s")
        guard let target = MediaSeek.liveResume(state) else { return }
        Diagnostics.log(
            .video,
            "Native player: the live window moved on in a \(Int(saturating: seconds)) s pause; to the live edge")
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }

    /// An alert over the player; OK closes the player too, since there is nothing to watch. With
    /// Infuse installed it offers the video there (C21), at the player's position; only the
    /// address goes, which the message says. A video the browser's loader loaded (Check Video
    /// Streams) has already been played once without it (`PlaybackRecovery.Step.playDirectly`).
    private func showFailure(_ failure: PlaybackFailure) {
        let position = player.currentTime().seconds
        let infuse =
            onOpenInInfuse != nil && AppOpener.canOpen(InfuseLink.probe)
            ? InfuseLink.play(video: sourceURL, position: position.isFinite ? position : nil) : nil
        if loader?.hasRefused == true {
            Diagnostics.log(.video, "Native player: not played without the loader, which refused part of the stream")
        }
        var message = failure.message(
            statusLine: failure.status.map {
                String(
                    localized: "The server answered \($0): \(HTTPURLResponse.localizedString(forStatusCode: $0)).",
                    comment:
                        "Can't Play This Video: the HTTP status a video server answered, such as 429, then the system's name for it, such as too many requests"
                )
            })
        if infuse != nil {
            message += "\n\n" + String(localized: "Infuse gets the address only, without the site's sign-in.")
        }
        let alert = UIAlertController(
            title: String(localized: "Can't Play This Video"), message: message, preferredStyle: .alert)
        if offersPage {
            alert.addAction(
                UIAlertAction(
                    title: String(
                        localized: "Play in the Page",
                        comment:
                            "Can't Play This Video: closes the player and plays the video in the web page's own player"),
                    style: .default
                ) { [weak self] _ in
                    self?.keepInPage(because: "the viewer chose the page's player for a format Apple TV cannot play")
                })
        }
        if let infuse {
            alert.addAction(
                UIAlertAction(title: String(localized: "Open in Infuse"), style: .default) { [weak self] _ in
                    guard let self else { return }
                    let open = self.onOpenInInfuse
                    self.controller.presentingViewController?.dismiss(animated: true) {
                        self.finish()
                        open?(infuse)
                    }
                })
        }
        alert.addAction(
            UIAlertAction(title: String(localized: "OK"), style: .default) { [weak self] _ in
                guard let self else { return }
                self.controller.presentingViewController?.dismiss(animated: true) { self.finish() }
            })
        controller.present(alert, animated: true)
    }

    /// Plays the same video again in this player with AVFoundation's own loading, as with Check
    /// Video Streams off, once, after the loader's way failed (`PlaybackRecovery.Step.playDirectly`):
    /// the setting stays on and nothing is remembered. The asset keeps its Referer, cookies and
    /// agent; a playlist the loader found is named one, as the browser's first look does with the
    /// setting off.
    private func playWithoutLoader(after failure: PlaybackRecovery.Failure) {
        guard !hasFinished, let checked = loader else { return }
        Diagnostics.log(
            .video, "Native player: playing without the browser's loader, once, after the failure (\(failure.rawValue))"
        )
        var options = assetOptions
        if checked.rootIsPlaylist { options[AVURLAssetOverrideMIMETypeKey] = PlaylistSniff.hlsMIMEType }
        checked.close()
        loader = nil
        let failed = player.currentItem
        // A stream that broke off midway goes on from there.
        let start = resumePosition
        failures.retried()
        Task { @MainActor [weak self] in
            var url = self?.sourceURL
            if let found = await self?.uncheckedSource?() {
                url = found.url
                options["AVURLAssetHTTPHeaderFieldsKey"] = found.headers.isEmpty ? nil : found.headers
                options[AVURLAssetHTTPCookiesKey] = found.cookies.isEmpty ? nil : found.cookies
            }
            guard let self, let url, !self.hasFinished, self.player.currentItem === failed else { return }
            self.playUnchecked(url: url, options: options, from: start, after: failed)
        }
    }

    /// The item without the loader: AVFoundation's own loading of `url`, from `start`.
    private func playUnchecked(url: URL, options: [String: Any], from start: Double, after failed: AVPlayerItem?) {
        let (asset, _) = PlaybackLoader.makeAsset(url: url, options: options, loader: nil)
        replaceItem(with: asset, from: start)
    }

    private func startPlayback(at start: Double, autoplays: Bool) {
        guard start > 0 else {
            if autoplays { player.play() }
            return
        }
        player.seek(
            to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero
        ) { [weak self] _ in
            Task { @MainActor in
                if autoplays { self?.player.play() }
            }
        }
    }

    /// AVKit's own speed menu with `PlaybackSpeed.rates`. A rate the system's default list has
    /// keeps the system's name for it; any other gets ours ("1.25×").
    private static var speeds: [AVPlaybackSpeed] {
        let system = AVPlaybackSpeed.systemDefaultSpeeds
        return PlaybackSpeed.rates.map { rate in
            system.first { $0.rate == rate }
                ?? AVPlaybackSpeed(rate: rate, localizedName: PlaybackSpeed.name(of: rate))
        }
    }

    /// How long Start Over stays on screen after the player resumed a remembered position.
    private static let startOverDuration: Duration = .seconds(12)

    /// The player started at a position remembered from an earlier session. AVKit has no
    /// Resume / Start Over prompt of its own for this (its info panel keeps "Play From
    /// Beginning"), so a contextual action, the system's "Skip Intro" control, offers to start
    /// over for a few seconds.
    private func offerStartOver() {
        let startOver = UIAction(
            title: String(localized: "Start Over"), image: UIImage(systemName: "backward.end.fill")
        ) { [weak self] _ in
            guard let self else { return }
            self.controller.contextualActions = []
            self.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        controller.contextualActions = [startOver]
        Task { [weak self] in
            try? await Task.sleep(for: Self.startOverDuration)
            // An Undo Skip that took its place stays.
            guard self?.controller.contextualActions.first === startOver else { return }
            self?.controller.contextualActions = []
        }
    }

    // MARK: Skip Sponsored Segments

    /// SponsorBlock's segments for this video arrived: those of `categories` are skipped from
    /// now on (`SponsorSkipper`).
    func skipSponsorSegments(_ segments: [SponsorSegment], categories: Set<SponsorCategory>) {
        arrivedSegments = (segments, categories)
    }

    private func skipSponsorSegment(at time: Double) {
        // The segments of this cut of the video, once its length is known.
        if let arrived = arrivedSegments, let duration = knownDuration {
            arrivedSegments = nil
            sponsorSkipper.set(
                segments: SponsorBlock.segments(arrived.segments, markedIn: duration) ?? [],
                categories: arrived.categories)
            Diagnostics.log(
                .video, isPrivate: isPrivate,
                "SponsorBlock: \(sponsorSkipper.segments.count) of \(arrived.segments.count) segment(s) to skip")
        }
        guard !sponsorSkipper.isMoving else { return }
        // The viewer moved the held video back.
        if let duration = knownDuration, time < duration - SponsorSkipper.lastSecond - 0.5 {
            releaseEnd(movedBack: true)
        }
        guard let skip = sponsorSkipper.observe(time: time, wall: CACurrentMediaTime(), rate: Double(player.rate))
        else {
            holdEnd(at: time)
            return
        }
        Diagnostics.log(
            .video, isPrivate: isPrivate,
            "SponsorBlock: skipped \(skip.segment.category.rawValue) from \(Int(saturating: time)) s to \(Int(saturating: skip.to.rounded())) s"
        )
        // The old time comes once more before the seek lands: taken for the viewer moving back, it
        // let the held end run on, and Undo Skip was lost (docs/bugs/2026-12-23-undo-skip-lost-at-the-end.md).
        sponsorSkipper.moving()
        player.seek(
            to: CMTime(seconds: skip.to, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero
        ) { [weak self] _ in
            Task { @MainActor in self?.sponsorSkipper.moved() }
        }
        offerUndo(of: skip.segment)
        holdEnd(at: skip.to)
    }

    /// A video that is about to end (`time`) while Undo Skip shows waits for it, nearly still
    /// (`PlayerNotices.holdEnd`). The small window shows no Undo Skip, so nothing waits there.
    private func holdEnd(at time: Double) {
        guard !session.isInPictureInPicture, let duration = knownDuration,
            notices.holdEnd(time: time, duration: duration, rate: player.rate, at: CACurrentMediaTime())
        else { return }
        player.rate = PlayerNotices.holdRate
        Diagnostics.log(.video, isPrivate: isPrivate, "SponsorBlock: the end waits for Undo Skip")
    }

    /// The held video plays on at its speed, to its end, once nothing holds it; one the viewer paused
    /// stays paused. The watchdog asks every second too, so the hold's speed never outlives the hold,
    /// also when the player went back to it after a pause.
    private func releaseEnd(movedBack: Bool = false) {
        let rate = notices.releaseEnd(movedBack: movedBack, at: CACurrentMediaTime())
        guard !notices.isHoldingEnd, player.rate == PlayerNotices.holdRate else { return }
        player.rate = rate ?? player.defaultRate
    }

    /// The notice of a skip, as the system's contextual action (the "Skip Intro" control): it
    /// names what was skipped, and choosing it goes back to the segment's start and plays it.
    private func offerUndo(of segment: SponsorSegment) {
        let undo = UIAction(
            title: String(
                localized: "Undo Skip",
                comment: "Native player: the button after a SponsorBlock skip; choosing it plays the part skipped"),
            image: UIImage(systemName: "arrow.uturn.backward")
        ) { [weak self] _ in
            guard let self else { return }
            self.notices.undone()
            let start = self.sponsorSkipper.undo(segment)
            Diagnostics.log(.video, isPrivate: isPrivate, "SponsorBlock: undone, back to \(Int(saturating: start)) s")
            self.player.seek(
                to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            self.refreshNotices()
        }
        controller.contextualActions = [undo]
        undoAction = undo
        notices.offerUndo(
            String(
                localized: "Skipped: \(segment.category.localizedName)",
                comment: "Native player: what a SponsorBlock skip left out, shown beside Undo Skip"),
            at: CACurrentMediaTime())
        refreshNotices()
    }

    /// A line in the skip badge's place for a few seconds.
    private func showLine(_ text: String) {
        notices.show(line: text, at: CACurrentMediaTime())
        refreshNotices()
    }

    /// Shows what `notices` has for now, takes down what is over, and does so again when the next one
    /// ends. The one place that ends a notice, whichever it is.
    private func refreshNotices() {
        let now = CACurrentMediaTime()
        let badge = notices.badge(at: now)
        if let badge { skipBadge.text = badge }
        // A speed hold has the place.
        skipBadge.isHidden = badge == nil || !speedBadge.isHidden
        if !notices.offersUndo(at: now) {
            if let undoAction, controller.contextualActions.first === undoAction { controller.contextualActions = [] }
            undoAction = nil
        }
        releaseEnd()
        noticeTask?.cancel()
        noticeTask = notices.nextChange(after: now).map { change in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(change - now))
                guard !Task.isCancelled else { return }
                self?.refreshNotices()
            }
        }
    }

    /// The badge that names what a skip left out, in the speed badge's place and style (top right,
    /// on `badge-disc`). A speed hold takes the place: it hides this badge as it starts.
    private func installSkipBadge() {
        guard let overlay = controller.contentOverlayView else { return }
        skipBadge.font = .preferredFont(forTextStyle: .headline)
        skipBadge.adjustsFontForContentSizeCategory = true
        skipBadge.textColor = UIColor(Theme.color(.primary, in: .dark))
        skipBadge.backgroundColor = Theme.uiColor(.badgeDisc)
        skipBadge.layer.cornerCurve = .continuous
        skipBadge.clipsToBounds = true
        skipBadge.isHidden = true
        // Agent access and the UI tests find the badge by this; XCUI does not list AVKit's
        // contextual actions.
        skipBadge.accessibilityIdentifier = "player.skipBadge"
        skipBadge.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(skipBadge)
        NSLayoutConstraint.activate([
            skipBadge.topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: 20),
            skipBadge.trailingAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])
    }

    /// The item's duration, nil while unknown and for a live stream.
    private var knownDuration: Double? {
        player.currentItem?.duration.seconds.nonZeroFinite
    }

    /// Ends the session once the player is off screen and not in Picture in Picture. AVKit calls
    /// `playerViewControllerDidEndDismissalTransition` only when the remote's Menu closes the
    /// player; a `dismiss` from code (the phone remote's Back, agent access, opening an address)
    /// does not, and left the session open: no position saved and every later Play Video skipped
    /// (docs/bugs/2026-11-08-play-video-after-dismiss.md). The presenter calls this after any
    /// dismissal.
    func finishIfClosed() {
        guard controller.presentingViewController == nil, session.playerDismissed() else { return }
        finish()
    }

    /// The video plays in the small window.
    var isInPictureInPicture: Bool { session.isInPictureInPicture }

    /// The video plays in the small window and is not paused.
    var isPlayingInPictureInPicture: Bool { session.isInPictureInPicture && player.rate != 0 }

    /// The owner tab's media stays suspended for this video (`NativePlayerSession.holdsOwnerMedia`).
    var holdsOwnerMedia: Bool { session.holdsOwnerMedia }

    /// Something around the player happened (`NativePlayerSession.Event`). When it ends the
    /// session, the player stops and reports where, as a close does, wherever it is: full screen
    /// it is dismissed, in Picture in Picture the small window is taken down. Returns whether it
    /// ended.
    @discardableResult
    func handle(_ event: NativePlayerSession.Event) -> Bool {
        let wasInPictureInPicture = session.isInPictureInPicture
        guard session.handle(event) else { return false }
        Diagnostics.log(
            .video,
            "Native player ended by the browser: \(event)\(wasInPictureInPicture ? ", in Picture in Picture" : "")")
        finish()
        if controller.presentingViewController != nil {
            controller.presentingViewController?.dismiss(animated: false)
        } else if wasInPictureInPicture {
            // AVKit gives an app no call to stop Picture in Picture from a player view controller;
            // without its player the small window has nothing to show and closes (device
            // checklist 14a).
            controller.player = nil
        }
        return true
    }

    /// A profile switch: the session ends wherever the player is, Picture in Picture included,
    /// and reports where it stopped, as a close does.
    func end() {
        handle(.profileSwitched)
    }

    /// Closes the session: stops playback and reports where it stopped. Safe to call twice.
    private func finish() {
        guard !hasFinished else { return }
        hasFinished = true
        statusObservation = nil
        readyObservation = nil
        watchdogTask?.cancel()
        noticeTask?.cancel()
        if let mediaServicesObserver { NotificationCenter.default.removeObserver(mediaServicesObserver) }
        mediaServicesObserver = nil
        loader?.close()
        subtitleTask?.cancel()
        liftEndTask?.cancel()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let captionStyleObserver { NotificationCenter.default.removeObserver(captionStyleObserver) }
        captionStyleObserver = nil
        if let failureObserver { NotificationCenter.default.removeObserver(failureObserver) }
        failureObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        if let mediaSelectionObserver { NotificationCenter.default.removeObserver(mediaSelectionObserver) }
        mediaSelectionObserver = nil
        _ = session.end()
        let time = player.currentTime().seconds
        let duration = player.currentItem?.duration.seconds
        let isLive = player.currentItem.map { $0.status == .readyToPlay && $0.duration.isIndefinite } ?? false
        let wasPlaying = player.rate != 0 || handsBackPlaying
        let chosen = chosenTracks()
        player.pause()
        onCheckpoint = nil
        onSubtitleDelayChange = nil
        onSubtitleFileChange = nil
        onFinish?(
            Ending(
                time: time, duration: knownDuration,
                handbackTime: NativePlayback.handbackTime(nativeTime: time, duration: duration),
                rate: controller.selectedSpeed?.rate ?? player.defaultRate, isLive: isLive, wasPlaying: wasPlaying,
                handsBack: session.handsBack && !switchesStream, subtitles: chosen.subtitles,
                audioLanguage: chosen.audio))
        onFinish = nil
        onPlayInPage = nil
        onOpenInInfuse = nil
        restoreUserInterface = nil
        onPictureInPictureChange = nil
        onChooseStream = nil
    }
}

// MARK: - Subtitles

extension NativeVideoPlayer {
    /// Space between the subtitle box and the bottom of the picture: normally, and while the
    /// transport bar (title, progress bar and times, about 300 points tall on a 1080p screen)
    /// is up, so the line stays readable above it.
    private static let subtitleInset: CGFloat = 90
    private static let subtitleInsetAboveTransportBar: CGFloat = 340

    /// The current cue at the bottom of the picture, in the user's system caption style
    /// (`CaptionStyle`): text colour, background behind the text, the box (the style's "window"),
    /// font, size and edge. It sits in the content overlay and moves up while the transport bar
    /// shows.
    private func installSubtitleView() {
        guard let overlay = controller.contentOverlayView else { return }
        subtitleBackground.translatesAutoresizingMaskIntoConstraints = false
        subtitleBackground.isHidden = true
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.numberOfLines = 0
        subtitleLabel.textAlignment = .center
        // Agent access reads the line on screen by this (scripts/remote/e2e-subtitles.mts).
        subtitleLabel.accessibilityIdentifier = "player.subtitle"
        subtitleBackground.addSubview(subtitleLabel)
        overlay.addSubview(subtitleBackground)
        NSLayoutConstraint.activate([
            subtitleLabel.topAnchor.constraint(equalTo: subtitleBackground.topAnchor, constant: 12),
            subtitleLabel.bottomAnchor.constraint(equalTo: subtitleBackground.bottomAnchor, constant: -12),
            subtitleLabel.leadingAnchor.constraint(equalTo: subtitleBackground.leadingAnchor, constant: 28),
            subtitleLabel.trailingAnchor.constraint(equalTo: subtitleBackground.trailingAnchor, constant: -28),
            subtitleBackground.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            subtitleBackground.widthAnchor.constraint(lessThanOrEqualTo: overlay.widthAnchor, multiplier: 0.8),
            // At the largest text size a long cue, lifted above the transport bar, still ends
            // below the top of the picture.
            subtitleBackground.topAnchor.constraint(greaterThanOrEqualTo: overlay.topAnchor, constant: 60),
        ])
        let bottom = subtitleBackground.bottomAnchor.constraint(
            equalTo: overlay.bottomAnchor, constant: -Self.subtitleInset)
        bottom.isActive = true
        subtitleBottom = bottom
        applyCaptionStyle()
        captionStyleObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name(kMACaptionAppearanceSettingsChangedNotification as String), object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.captionStyle = CaptionStyle(system: .current)
                self.applyCaptionStyle()
                self.showSubtitles(at: self.player.currentTime().seconds)
            }
        }
    }

    /// Gives the box the style's window colour and corners. The text's own colours, background
    /// and edge go on each line as it is shown (`styledCaption`).
    private func applyCaptionStyle() {
        subtitleBackground.backgroundColor = UIColor(captionStyle.window)
        subtitleBackground.layer.cornerRadius = captionStyle.windowCornerRadius
        subtitleBackground.layer.cornerCurve = .continuous
    }

    /// `text` in the caption style: the user's font at the style's size, text colour, a
    /// background behind each line, and the edge (outline or shadow).
    private func styledCaption(_ text: String) -> NSAttributedString {
        let style = captionStyle
        let size = CGFloat(style.fontSize)
        let descriptor = MACaptionAppearanceCopyFontDescriptorForStyle(.user, nil, .default).takeRetainedValue()
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil) as UIFont
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor(style.text),
        ]
        if style.textBackground.alpha > 0 { attributes[.backgroundColor] = UIColor(style.textBackground) }
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.9)
        switch style.edge {
        case .none:
            break
        case .uniform:
            // A negative width strokes the outline and still fills the text.
            attributes[.strokeColor] = UIColor.black
            attributes[.strokeWidth] = -4.0
        case .dropShadow:
            shadow.shadowOffset = CGSize(width: 3, height: 3)
            shadow.shadowBlurRadius = 4
            attributes[.shadow] = shadow
        case .raised:
            shadow.shadowOffset = CGSize(width: 0, height: 2)
            attributes[.shadow] = shadow
        case .depressed:
            shadow.shadowOffset = CGSize(width: 0, height: -2)
            attributes[.shadow] = shadow
        }
        return NSAttributedString(string: text, attributes: attributes)
    }

    /// Select held plays at double speed (`HeldDoubleSpeed`): a press recognizer on the player's
    /// view that AVKit's own Select waits for, so a short press is still AVKit's and a hold is
    /// only ours. A small "2×" badge shows in the picture's top corner while Select is down.
    private func installSpeedHold() {
        controller.view.addGestureRecognizer(speedHold)
        guard let overlay = controller.contentOverlayView else { return }
        speedBadge.text = PlaybackSpeed.name(of: HeldDoubleSpeed.rate)
        speedBadge.font = .preferredFont(forTextStyle: .headline)
        speedBadge.adjustsFontForContentSizeCategory = true
        // On `badge-disc`, which sits on the picture in either appearance, the label keeps its Dark
        // value (DESIGN.md, Colors).
        speedBadge.textColor = UIColor(Theme.color(.primary, in: .dark))
        speedBadge.backgroundColor = Theme.uiColor(.badgeDisc)
        speedBadge.layer.cornerCurve = .continuous
        speedBadge.clipsToBounds = true
        speedBadge.isHidden = true
        // Agent access and the UI tests find the badge by this.
        speedBadge.accessibilityIdentifier = "player.speedBadge"
        speedBadge.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(speedBadge)
        NSLayoutConstraint.activate([
            speedBadge.topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: 20),
            speedBadge.trailingAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])
    }

    @objc private func handleSpeedHold(_ hold: UILongPressGestureRecognizer) {
        switch hold.state {
        case .began:
            let canPlayFast = player.currentItem?.canPlayFastForward ?? false
            guard !notices.isHoldingEnd, let rate = heldSpeed.began(rate: player.rate, canPlayFast: canPlayFast) else {
                return
            }
            player.rate = rate
            skipBadge.isHidden = true
            speedBadge.isHidden = false
            Diagnostics.log(.video, "Native player: \(PlaybackSpeed.name(of: rate)) while Select is held")
        case .ended, .cancelled, .failed:
            guard let previous = heldSpeed.ended() else { return }
            speedBadge.isHidden = true
            // Paused during the hold (Play/Pause): it stays paused.
            if player.rate != 0 { player.rate = previous }
            Diagnostics.log(.video, "Native player: Select let go, back to \(PlaybackSpeed.name(of: previous))")
        default:
            break
        }
    }

    /// Moves the subtitle line above the transport bar while it shows, in step with its animation.
    fileprivate func transportBarWillChange(visible: Bool, coordinator: any AVPlayerViewControllerAnimationCoordinator)
    {
        isTransportBarVisible = visible
        subtitleBottom?.constant = -subtitleInsetNow
        coordinator.addCoordinatedAnimations(
            { [weak self] in
                self?.controller.contentOverlayView?.layoutIfNeeded()
            }, completion: nil)
    }

    /// The subtitle box's distance from the bottom of the picture right now: lifted while the
    /// transport bar shows, and for a while after a jump in time (`SubtitleLift`).
    private var subtitleInsetNow: CGFloat {
        subtitleLift.isLifted(at: CACurrentMediaTime(), transportBarVisible: isTransportBarVisible)
            ? Self.subtitleInsetAboveTransportBar : Self.subtitleInset
    }

    /// Each time sample: the cue for the time, and a lift when the time jumped (playing a
    /// finished video again, say), which shows AVKit's short progress bar without a report.
    private func playbackTimeChanged(to time: Double) {
        if let itemStart, time.isFinite, time >= itemStart - 1 { self.itemStart = nil }
        skipSponsorSegment(at: time)
        showSubtitles(at: time)
        if let position = checkpoints.position(
            at: CACurrentMediaTime(), time: time, duration: knownDuration, isPlaying: player.rate != 0)
        {
            onCheckpoint?(position, knownDuration)
        }
        let jumped = subtitleLift.observe(media: time, wall: CACurrentMediaTime(), rate: Double(player.rate))
        guard jumped else { return }
        applySubtitleInset()
        liftEndTask?.cancel()
        guard let end = subtitleLift.liftEnds(after: CACurrentMediaTime()) else { return }
        liftEndTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end - CACurrentMediaTime()) + 0.05))
            guard !Task.isCancelled else { return }
            self?.applySubtitleInset()
        }
    }

    /// Moves the box to `subtitleInsetNow` outside the transport bar's own animation.
    private func applySubtitleInset() {
        let inset = -subtitleInsetNow
        guard subtitleBottom?.constant != inset else { return }
        subtitleBottom?.constant = inset
        UIView.animate(withDuration: 0.25) { self.controller.contentOverlayView?.layoutIfNeeded() }
    }

    /// Shows track `index` (nil for off), fetching its file the first time, and rebuilds the
    /// transport bar's Subtitles menu to mark it.
    private func selectSubtitles(_ index: Int?) {
        let index = index.flatMap { subtitles.indices.contains($0) ? $0 : nil }
        selectedSubtitles = index
        subtitleTask?.cancel()
        if let index, subtitles[index].cues == nil, let request = subtitles[index].request {
            let anyFormat = subtitles[index].readsAnyFormat
            subtitleTask = Task { [weak self] in
                let cues = await Self.fetchCues(request, anyFormat: anyFormat)
                guard let self, !Task.isCancelled else { return }
                // An unreadable file leaves an empty timeline, so it is not fetched again.
                self.subtitles[index].cues = SubtitleTimeline(cues: cues ?? [])
                if cues == nil {
                    Diagnostics.log(.video, "A subtitle file could not be loaded")
                    self.flash(String(localized: "Subtitles could not be loaded"))
                }
                self.showSubtitles(at: self.player.currentTime().seconds)
            }
        }
        updateTransportBarMenus()
        showSubtitles(at: player.currentTime().seconds)
        keepGeneratedSubtitlesOff()
    }

    /// tvOS 27 draws generated English subtitles when it thinks a video has none, and ours are not
    /// a player track, so they would land on top of ours (`GeneratedSubtitles`). While one of our
    /// tracks shows, a machine-generated legible option is turned off; a stream's own track and
    /// everything with ours off is left to the system. Runs when ours change, when the item is
    /// ready and whenever the item's selection changes. Not gated on tvOS 27: a stream tagged as
    /// machine generated would draw over ours on tvOS 26 too.
    private func keepGeneratedSubtitlesOff() {
        guard let item = player.currentItem else { return }
        Task { [weak self] in
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible), let self,
                !self.hasFinished,
                let selected = item.currentMediaSelection.selectedMediaOption(in: group),
                selected.hasMediaCharacteristic(.machineGenerated)
            else { return }
            guard
                GeneratedSubtitles.deselects(
                    pageTrackShown: self.selectedSubtitles != nil, selectedIsMachineGenerated: true)
            else {
                Diagnostics.log(.video, "Native player: the system shows generated subtitles")
                return
            }
            item.select(nil, in: group)
            Diagnostics.log(.video, "Native player: generated subtitles turned off under the page's own")
        }
    }

    /// The Subtitles and Subtitle Delay menus, for a video with page subtitles; none without; and
    /// Video Streams when the page loaded another stream (`onChooseStream`). No skip buttons: a
    /// click on the clickpad's left or right edge already skips 10 s, as in Apple's TV app, which
    /// has none (owner, 2026-11-16).
    private func updateTransportBarMenus() {
        var items: [UIMenuElement] = subtitles.isEmpty ? [] : [subtitleMenu(), subtitleDelayMenu()]
        if onChooseStream != nil {
            items.append(
                UIAction(title: String(localized: "Video Streams"), image: UIImage(systemName: "film.stack")) {
                    [weak self] _ in self?.onChooseStream?()
                })
        }
        controller.transportBarCustomMenuItems = items
    }

    /// Where the item stands for `MediaSeek`: its time, its duration (none while indefinite, a
    /// live stream) and the ranges it can seek in.
    private func seekState(of item: AVPlayerItem) -> MediaSeek.State {
        let duration = item.duration.seconds
        return MediaSeek.State(
            time: player.currentTime().seconds, duration: duration.isFinite && duration > 0 ? duration : nil,
            seekable: item.seekableTimeRanges.map {
                MediaSeek.Range(start: $0.timeRangeValue.start.seconds, end: $0.timeRangeValue.end.seconds)
            })
    }

    /// Skips `seconds` within what the item can reach (`MediaSeek.target`), exactly: the default
    /// tolerance lets AVFoundation stop at the key frame before, seconds short
    /// (docs/bugs/2026-11-10-phone-seek-keyframe.md).
    func skip(by seconds: Double) {
        guard let item = player.currentItem, let target = MediaSeek.target(seekState(of: item), by: seconds) else {
            return
        }
        Diagnostics.log(.video, "Native player: skip \(Int(saturating: seconds)) s")
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Earlier, Later (half a second each) and Reset, which shows the current delay: AVKit shows
    /// neither the menu's subtitle nor keeps the menu open after a choice (tvOS has no
    /// `keepsMenuPresented`), so each step is Select twice. The delay moves only the page's
    /// subtitles the browser draws; a stream's own text tracks are AVKit's and keep their timing.
    private func subtitleDelayMenu() -> UIMenu {
        let step = SubtitleDelay.name(of: SubtitleDelay.step).replacingOccurrences(of: "+", with: "")
        let earlier = UIAction(
            title: String(
                localized: "Earlier", comment: "Subtitle delay: show the subtitles sooner, by the step under it"),
            subtitle: step, image: UIImage(systemName: "minus.circle"),
            attributes: subtitleDelay <= -SubtitleDelay.limit ? .disabled : []
        ) { [weak self] _ in self?.changeSubtitleDelay(bySteps: -1) }
        let later = UIAction(
            title: String(
                localized: "Later", comment: "Subtitle delay: show the subtitles later, by the step under it"),
            subtitle: step, image: UIImage(systemName: "plus.circle"),
            attributes: subtitleDelay >= SubtitleDelay.limit ? .disabled : []
        ) { [weak self] _ in self?.changeSubtitleDelay(bySteps: 1) }
        let reset = UIAction(
            title: String(localized: "Reset"),
            subtitle: String(localized: "Now \(SubtitleDelay.name(of: subtitleDelay))"),
            image: UIImage(systemName: "arrow.counterclockwise")
        ) { [weak self] _ in self?.changeSubtitleDelay(to: 0) }
        return UIMenu(
            title: String(localized: "Subtitle Delay"), image: UIImage(systemName: "timer"),
            children: [earlier, later, reset])
    }

    func changeSubtitleDelay(bySteps steps: Int) {
        changeSubtitleDelay(to: SubtitleDelay.adjusted(subtitleDelay, bySteps: steps))
    }

    /// Applies `delay` at once, rebuilds the menu to show it and reports it to be remembered.
    func changeSubtitleDelay(to delay: Double) {
        let delay = SubtitleDelay.clamped(delay)
        guard delay != subtitleDelay else { return }
        subtitleDelay = delay
        Diagnostics.log(.video, "Subtitle delay \(SubtitleDelay.name(of: delay, locale: Locale(identifier: "en_US")))")
        updateTransportBarMenus()
        showSubtitles(at: player.currentTime().seconds)
        onSubtitleDelayChange?(delay)
    }

    private func subtitleMenu() -> UIMenu {
        let off = UIAction(title: String(localized: "Off"), state: selectedSubtitles == nil ? .on : .off) {
            [weak self] _ in
            self?.viewerPickedSubtitles = true
            self?.selectSubtitles(nil)
        }
        let tracks = subtitles.indices.map { index in
            UIAction(title: subtitles[index].name, state: selectedSubtitles == index ? .on : .off) { [weak self] _ in
                self?.viewerPickedSubtitles = true
                self?.selectSubtitles(index)
            }
        }
        return UIMenu(
            title: String(localized: "Subtitles"), image: UIImage(systemName: "captions.bubble"),
            options: .singleSelection, children: [off] + tracks)
    }

    private func showSubtitles(at time: Double) {
        guard let index = selectedSubtitles,
            let text = subtitles[index].cues?.text(at: SubtitleDelay.cueTime(playbackTime: time, delay: subtitleDelay))
        else {
            subtitleBackground.isHidden = true
            return
        }
        subtitleLabel.attributedText = styledCaption(text)
        subtitleBackground.isHidden = false
    }

    // MARK: A file from the phone

    /// The phone's file in the player: its name, its cue count, and whether it shows.
    var phoneSubtitles: (name: String, cues: Int, isShown: Bool)? {
        guard let index = subtitles.firstIndex(where: \.isFromPhone) else { return nil }
        return (subtitles[index].name, subtitles[index].cues?.cues.count ?? 0, selectedSubtitles == index)
    }

    /// The Subtitle Delay now, in seconds.
    var currentSubtitleDelay: Double { subtitleDelay }

    /// Whether the video has subtitles for the delay to move.
    var hasSubtitles: Bool { !subtitles.isEmpty }

    /// Adds `file` as the phone's track, in place of one the phone sent before, and shows it at
    /// once. The Subtitle Delay applies to it like any track.
    func addPhoneSubtitles(_ file: SubtitleFile.Entry) {
        viewerPickedSubtitles = true
        subtitles.removeAll(where: \.isFromPhone)
        subtitles.append(Subtitles(name: file.name, cues: SubtitleTimeline(cues: file.cues), isFromPhone: true))
        selectSubtitles(subtitles.count - 1)
        onSubtitleFileChange?(file)
    }

    /// The phone's track on, or subtitles off; false without one.
    func showPhoneSubtitles(_ on: Bool) -> Bool {
        guard let index = subtitles.firstIndex(where: \.isFromPhone) else { return false }
        viewerPickedSubtitles = true
        selectSubtitles(on ? index : nil)
        return true
    }

    /// Takes the phone's track out of the player and forgets it for this video; false without one.
    func removePhoneSubtitles() -> Bool {
        guard let index = subtitles.firstIndex(where: \.isFromPhone) else { return false }
        viewerPickedSubtitles = true
        let wasShown = selectedSubtitles == index
        subtitles.remove(at: index)
        selectSubtitles(wasShown ? nil : selectedSubtitles.map { $0 > index ? $0 - 1 : $0 })
        onSubtitleFileChange?(nil)
        return true
    }

    // MARK: Subtitles that arrive after the player opened

    /// The tracks the player has, for `LateSubtitles.plan`, and the one that shows.
    var lateSubtitleState: (offered: [LateSubtitles.Offered], shown: Int?, viewerChose: Bool, names: [String]) {
        (
            subtitles.map { LateSubtitles.Offered(key: $0.isFromPhone ? "" : $0.key, isFetched: $0.readsAnyFormat) },
            selectedSubtitles, viewerPickedSubtitles, subtitles.map(\.name)
        )
    }

    /// Adds `added`, the page's subtitles that came after the player opened, and turns
    /// `added[turnsOn]` on. With `dropsFetched` the files the page fetched go first: its own track
    /// came after them (`LateSubtitles.Plan`). A choice the player made by itself stays its own,
    /// so it is not remembered as the viewer's (`chosenTracks`).
    func addLateSubtitles(_ added: [Subtitles], dropsFetched: Bool, turnsOn: Int?) {
        func key(_ index: Int?) -> String? {
            index.map { subtitles[$0].isFromPhone ? "\u{1}phone" : subtitles[$0].key }
        }
        func index(of key: String?) -> Int? {
            key.flatMap { key in subtitles.firstIndex { ($0.isFromPhone ? "\u{1}phone" : $0.key) == key } }
        }
        let shownKey = key(selectedSubtitles)
        let startedKey = key(startedSubtitles)
        if dropsFetched { subtitles.removeAll(where: \.readsAnyFormat) }
        let first = subtitles.count
        subtitles.append(contentsOf: added)
        let selection = turnsOn.map { first + $0 } ?? index(of: shownKey)
        if selection != selectedSubtitles || dropsFetched {
            selectSubtitles(selection)
        } else {
            updateTransportBarMenus()
        }
        startedSubtitles = viewerPickedSubtitles ? index(of: startedKey) : selectedSubtitles
    }

    /// Shows `message` in the subtitle box for a few seconds.
    private func flash(_ message: String) {
        subtitleLabel.attributedText = styledCaption(message)
        subtitleBackground.isHidden = false
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.subtitleLabel.attributedText?.string == message else { return }
            self.subtitleBackground.isHidden = true
        }
    }

    /// The cues of a WebVTT file, or nil when it cannot be fetched or is not WebVTT. With
    /// `anyFormat` (a file the page fetched), SubRip and other text encodings read too
    /// (`SubtitleFile.read`).
    private static func fetchCues(_ request: URLRequest, anyFormat: Bool = false) async -> [SubtitleCue]? {
        guard
            let (data, response) = try? await CappedFetch.data(
                for: request, session: subtitleSession, maxBytes: maxSubtitleBytes, redirects: MediaRedirects.headerRule
            ),
            (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
        else { return nil }
        if anyFormat, case .success(let parsed) = SubtitleFile.read(data) { return parsed.cues }
        return anyFormat ? nil : WebVTT.parse(String(decoding: data, as: UTF8.self))
    }
}

extension PageTextTrack {
    /// `displayName`, with the fallback for a track that has neither label nor language from the
    /// catalog: BrowserCore has no resources of its own.
    var localizedDisplayName: String {
        guard label.isEmpty, language.isEmpty else { return displayName }
        switch kind.lowercased() {
        case "subtitles": return String(localized: "Subtitles")
        case "captions": return String(localized: "Captions")
        default: return displayName
        }
    }
}

// MARK: - Remembered choices

extension NativeVideoPlayer {
    /// A stream's own audio and subtitle options, once the item is ready: the remembered audio
    /// language picks its audio option, and the remembered subtitles pick (or turn off) its
    /// subtitle option when the video has no page subtitles (`PlayerChoices`). What it starts with
    /// is kept, so the end can tell what the viewer changed.
    fileprivate func applyRememberedTracks(of item: AVPlayerItem) async {
        let audible = try? await item.asset.loadMediaSelectionGroup(for: .audible)
        let legible = try? await item.asset.loadMediaSelectionGroup(for: .legible)
        guard !hasFinished else { return }
        audibleGroup = audible
        legibleGroup = legible
        if let audible, let wanted = rememberedAudio {
            let options = audible.options
            if let index = PlayerChoices.match(wanted, in: options.map(Self.language(of:))),
                item.currentMediaSelection.selectedMediaOption(in: audible) != options[index]
            {
                item.select(options[index], in: audible)
                Diagnostics.log(.video, "Native player: the remembered audio language")
            }
        }
        if let legible, subtitles.isEmpty, let wanted = rememberedStreamSubtitles {
            // Forced subtitles are the stream's own for foreign lines, not a choice.
            let options = legible.options.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
            switch PlayerChoices.subtitleStart(remembered: wanted, languages: options.map(Self.language(of:))) {
            case .off?:
                item.select(nil, in: legible)
            case .track(let index)?:
                item.select(options[index], in: legible)
                Diagnostics.log(.video, "Native player: the remembered subtitle language")
            case nil:
                break
            }
        }
        startedAudio = audible.flatMap { item.currentMediaSelection.selectedMediaOption(in: $0) }
        startedLegible = legible.flatMap { item.currentMediaSelection.selectedMediaOption(in: $0) }
    }

    /// What the viewer changed in the player, read as it closes: the page's subtitles (or a
    /// stream's own, for a video without page subtitles) and the stream's audio.
    fileprivate func chosenTracks() -> (subtitles: PlayerChoices.Subtitles?, audio: String?) {
        var chosenSubtitles: PlayerChoices.Subtitles?
        if !subtitles.isEmpty {
            if selectedSubtitles != startedSubtitles {
                if let index = selectedSubtitles {
                    let track = subtitles[index]
                    chosenSubtitles = track.isFromPhone || track.language.isEmpty ? nil : .language(track.language)
                } else {
                    chosenSubtitles = .off
                }
            }
        } else if let item = player.currentItem, let legible = legibleGroup {
            let now = item.currentMediaSelection.selectedMediaOption(in: legible)
            if now != startedLegible {
                chosenSubtitles = now.map { .language(Self.language(of: $0)) } ?? .off
            }
        }
        var chosenAudio: String?
        if let item = player.currentItem, let audible = audibleGroup,
            let now = item.currentMediaSelection.selectedMediaOption(in: audible), now != startedAudio
        {
            let language = Self.language(of: now)
            chosenAudio = language.isEmpty ? nil : language
        }
        return (chosenSubtitles, chosenAudio)
    }

    /// An option's language tag: its extended tag, else its locale's.
    fileprivate static func language(of option: AVMediaSelectionOption) -> String {
        option.extendedLanguageTag ?? option.locale?.identifier ?? ""
    }
}

// MARK: - AVPlayerViewControllerDelegate

extension NativeVideoPlayer: AVPlayerViewControllerDelegate {
    /// Menu dismisses the player. While Picture in Picture runs, the dismissal is only the
    /// full-screen view going away; the session ends when the small window closes.
    func playerViewControllerDidEndDismissalTransition(_ playerViewController: AVPlayerViewController) {
        if session.playerDismissed() { finish() }
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController, willTransitionToVisibilityOfTransportBar visible: Bool,
        with coordinator: any AVPlayerViewControllerAnimationCoordinator
    ) {
        transportBarWillChange(visible: visible, coordinator: coordinator)
    }

    func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(
        _ playerViewController: AVPlayerViewController
    ) -> Bool {
        true
    }

    /// Set before AVKit dismisses the full-screen player, so that dismissal keeps the session.
    func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        session.pictureInPictureWillStart()
    }

    func playerViewControllerDidStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        guard session.isInPictureInPicture else { return }
        Diagnostics.log(.video, "Picture in Picture started")
        onPictureInPictureChange?(true)
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController, failedToStartPictureInPictureWithError error: any Error
    ) {
        let nsError = error as NSError
        Diagnostics.log(.video, "Picture in Picture failed to start: \(nsError.domain) \(nsError.code)")
        if session.pictureInPictureFailed(playerIsPresented: playerViewController.presentingViewController != nil) {
            finish()
        }
    }

    func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
        let isPresented = playerViewController.presentingViewController != nil
        // Closed from the small window ends the session; Full Screen brought the player back.
        if session.pictureInPictureDidStop(playerIsPresented: isPresented) {
            Diagnostics.log(.video, "Picture in Picture closed")
            finish()
        } else if isPresented, !hasFinished {
            Diagnostics.log(.video, "Picture in Picture back full screen")
            onPictureInPictureChange?(false)
        }
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        guard let restoreUserInterface else {
            completionHandler(false)
            return
        }
        restoreUserInterface(playerViewController, completionHandler)
    }
}

// MARK: - System caption choices

extension NativeVideoPlayer {
    /// Settings > Accessibility > Subtitles and Captioning > Closed Captions and SDH (the user
    /// asked for captions everywhere). AVKit's `appliesMediaSelectionCriteriaAutomatically`
    /// applies this to a stream's own text tracks; the page's WebVTT tracks are drawn by the
    /// browser, so it reads the setting itself.
    static var systemCaptionsAlwaysOn: Bool {
        MACaptionAppearanceGetDisplayType(.user) == .alwaysOn
    }

    /// The user's caption languages, most preferred first.
    static var systemCaptionLanguages: [String] {
        (MACaptionAppearanceCopySelectedLanguages(.user).takeRetainedValue() as? [String]) ?? []
    }
}

// MARK: - System caption style

extension CaptionStyle.System {
    /// The user's caption style from MediaAccessibility (the user domain).
    static var current: CaptionStyle.System {
        CaptionStyle.System(
            foreground: .init(MACaptionAppearanceCopyForegroundColor(.user, nil).takeRetainedValue()),
            foregroundOpacity: Double(MACaptionAppearanceGetForegroundOpacity(.user, nil)),
            background: .init(MACaptionAppearanceCopyBackgroundColor(.user, nil).takeRetainedValue()),
            backgroundOpacity: Double(MACaptionAppearanceGetBackgroundOpacity(.user, nil)),
            window: .init(MACaptionAppearanceCopyWindowColor(.user, nil).takeRetainedValue()),
            windowOpacity: Double(MACaptionAppearanceGetWindowOpacity(.user, nil)),
            windowCornerRadius: Double(MACaptionAppearanceGetWindowRoundedCornerRadius(.user, nil)),
            relativeCharacterSize: Double(MACaptionAppearanceGetRelativeCharacterSize(.user, nil)),
            edge: MACaptionAppearanceGetTextEdgeStyle(.user, nil).rawValue)
    }
}

extension CaptionStyle.RGBA {
    /// The colour's sRGB components; the colour's own alpha is kept, the style's opacity is
    /// applied separately.
    init(_ color: CGColor) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        UIColor(cgColor: color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        self.init(red: Double(red), green: Double(green), blue: Double(blue), alpha: Double(alpha))
    }
}

extension Double {
    /// The value when it is finite and above zero, else nil.
    fileprivate var nonZeroFinite: Double? { isFinite && self > 0 ? self : nil }
}

extension UIColor {
    convenience init(_ color: CaptionStyle.RGBA) {
        self.init(
            red: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: CGFloat(color.alpha)
        )
    }
}

// MARK: - Held Select

extension NativeVideoPlayer: UIGestureRecognizerDelegate {
    /// The hold starts only over a playing video with the transport bar hidden: with the bar up,
    /// Select belongs to its focused control, and a paused video plays on AVKit's own Select.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === speedHold else { return true }
        return !isTransportBarVisible && player.rate > 0 && player.currentItem?.canPlayFastForward == true
    }

    /// AVKit's own Select waits until the hold fails, which a short press does at once when it is
    /// let go: so a click is still AVKit's, and a hold never also clicks.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === speedHold && other !== speedHold
            && (other.allowedPressTypes.contains(NSNumber(value: UIPress.PressType.select.rawValue)))
    }
}

/// A label with room around its text, half as high as round: the speed badge.
private final class PaddedLabel: UILabel {
    private let insets = UIEdgeInsets(top: 6, left: 16, bottom: 6, right: 16)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}
