//
//  WebKitFullscreenPlayer.swift
//  Not part of the build. Kept beside the research note so the attempt can be run again on a
//  later tvOS: copy it to Browser/Video/ and call `WebKitFullscreenPlayer.present(over: window)`
//  from `WebKitFullscreenProbe`'s makeKeyAndVisible block when the window's name is
//  "WebCore::VideoPresentationInterfaceIOS". On tvOS 27.2 the player showed only a spinner:
//  AVKit stored the content source and never read it (no key observed, no call made).
//
//  The probe's stand-in for the step tvOS WebKit leaves out, behind `-WBWebKitFullscreen YES` only
//  (docs/research/2026-12-13-webkit-video-fullscreen.md). tvOS WebKit builds no player for a
//  video's full screen: `VideoPresentationInterfaceTVOS::presentFullscreen` answers "not
//  supported" and leaves an empty window of its own on screen, key. When that window appears this
//  presents AVKit's own AVPlayerViewController in it, driven not by an AVPlayer but by a content
//  source (`AVPlayerViewControllerContentSource`, AVKit's custom playback engine API: public on
//  iOS 27, present but unannounced on tvOS 27.2) whose answers come from the page's `<video>`:
//  play, pause, seek, speed and the text tracks go to the element through JavaScript, and the
//  picture is the page's own video layer, mirrored with a portal layer. Nothing is fetched again.
//  Private API throughout; a probe, not a feature.
//

import AVFoundation
import AVKit
import BrowserCore
import ObjectiveC
import UIKit

enum WebKitFullscreenPlayer {
    private nonisolated(unsafe) static var current: PageVideoSource?

    /// Presents the player over WebKit's empty full-screen window `window`, for the video the
    /// page shows full screen in the visible web view.
    static func present(over window: UIWindow) {
        guard current == nil, let root = window.rootViewController,
            let webView = window.windowScene?.windows.lazy.filter({ $0 !== window })
                .compactMap({ visibleWebView(in: $0) }).first
        else { return }
        let videoView = largest(in: webView, classNamed: "WKVideoView")
        let source = PageVideoSource(webView: webView, videoView: videoView)
        guard let contentSource = source.makeContentSource() else {
            Diagnostics.log(.video, "WebKit full screen probe: no AVPlayerViewControllerContentSource")
            return
        }
        current = source
        let player = PageVideoPlayerController()
        player.onClose = {
            source.close()
            current = nil
        }
        player.perform(NSSelectorFromString("setContentSource:"), with: contentSource)
        Diagnostics.log(.video, "WebKit full screen probe: contentSource=\(String(describing: player.value(forKey: "contentSource"))) "
            + "type=\(String(describing: player.value(forKey: "avkit_contentSourceType"))) player=\(String(describing: player.player))")
        source.start()
        root.present(player, animated: true)
        Diagnostics.log(.video, "WebKit full screen probe: presented AVPlayerViewController with the page's video "
            + "(video view \(videoView.map { "\($0.bounds.size)" } ?? "none"))")
    }

    private static func visibleWebView(in view: UIView) -> BrowserWebView? {
        if let web = view as? BrowserWebView, web.window != nil, !web.isHidden, web.bounds.width > 0 { return web }
        for sub in view.subviews { if let found = visibleWebView(in: sub) { return found } }
        return nil
    }

    private static func largest(in view: UIView, classNamed name: String) -> UIView? {
        var found: [UIView] = []
        func walk(_ each: UIView) {
            if NSStringFromClass(type(of: each)).hasSuffix(name) { found.append(each) }
            each.subviews.forEach(walk)
        }
        walk(view)
        return found.max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }
}

/// Tells the page's video when Menu closes the player.
final class PageVideoPlayerController: AVPlayerViewController {
    var onClose: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil {
            onClose?()
            onClose = nil
        }
    }
}

/// The page's video as AVKit's `AVPlaybackUserInterfaceVideoControllable` (the selectors the
/// tvOS 27.2 runtime lists for that protocol). Each property AVKit observes is `dynamic`; the
/// page's state comes in every 0.25 s and AVKit's requests go out as JavaScript.
final class PageVideoSource: NSObject {
    private weak var webView: BrowserWebView?
    private weak var videoView: UIView?
    private var timer: Timer?
    private var trackIDs: [String] = []

    init(webView: BrowserWebView, videoView: UIView?) {
        self.webView = webView
        self.videoView = videoView
        super.init()
        if let proto = objc_getProtocol("AVPlaybackUserInterfaceVideoControllable") {
            class_addProtocol(PageVideoSource.self, proto)
        }
        let layer = MirrorLayer()
        layer.source = videoView?.layer
        videoLayer = layer
        captionLayer = captions
        captions.alignmentMode = .center
        captions.fontSize = 48
        captions.isWrapped = true
        captions.foregroundColor = CGColor(gray: 1, alpha: 1)
        captions.shadowOpacity = 1
        captions.shadowRadius = 3
        captions.contentsScale = 2
        playbackPosition = Self.position(.zero, rate: 0)
        currentSegment = Self.segment(timeRange)
        segments = currentSegment.map { [$0] } ?? []
        metadata = Self.metadata(title: nil)
    }

    // MARK: What AVKit asks (probe log)

    private nonisolated(unsafe) var asked = Set<String>()

    nonisolated override func addObserver(_ observer: NSObject, forKeyPath keyPath: String, options: NSKeyValueObservingOptions = [], context: UnsafeMutableRawPointer?) {
        if asked.insert("observe " + keyPath).inserted {
            Diagnostics.log(.video, "WebKit full screen probe: AVKit observes \(keyPath)")
        }
        super.addObserver(observer, forKeyPath: keyPath, options: options, context: context)
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        let answer = super.responds(to: selector)
        if !answer, let selector, asked.insert("missing " + NSStringFromSelector(selector)).inserted {
            Diagnostics.log(.video, "WebKit full screen probe: AVKit asked for missing \(NSStringFromSelector(selector))")
        }
        return answer
    }

    func makeContentSource() -> AnyObject? {
        guard let cls = NSClassFromString("AVPlaybackUserInterfaceContentMetadata") != nil
            ? NSClassFromString("AVPlayerViewControllerContentSource") : nil
        else { return nil }
        let made = (cls as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
        return made?.perform(NSSelectorFromString("initWithVideoPlaybackControllable:"), with: self)?.takeUnretainedValue()
    }

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func close() {
        timer?.invalidate()
        run("v.webkitExitFullscreen()")
        Diagnostics.log(.video, "WebKit full screen probe: player closed, asked the page's video to leave full screen")
    }

    // MARK: Time

    @objc dynamic private(set) var timeRange = CMTimeRange(start: .zero, duration: .zero)
    @objc dynamic private(set) var playbackPosition: NSObject?
    @objc dynamic private(set) var segments: [NSObject] = []
    @objc dynamic private(set) var currentSegment: NSObject?
    @objc dynamic private(set) var seekableTimeRanges: [NSValue]?

    @objc(seekToPosition:tolerance:) func seek(toPosition position: CMTime, tolerance: CMTime) {
        Diagnostics.log(.video, "WebKit full screen probe: AVKit seeks to \(position.seconds)")
        run("v.currentTime = \(position.seconds)")
        update("playbackPosition") { playbackPosition = Self.position(position, rate: 0) }
    }

    // MARK: Playback

    // A getter named is… keeps the property's name, so AVKit's key-value observing of `ready`
    // sees each change (`update`); `@objc(isReady)` on the property would rename it.
    private var isReadyNow = false
    @objc dynamic var ready: Bool { @objc(isReady) get { isReadyNow } }
    private var isBufferingNow = false
    @objc dynamic var buffering: Bool { @objc(isBuffering) get { isBufferingNow } }
    @objc dynamic private(set) var containsLiveStreamingContent = false
    @objc dynamic private(set) var supportedSeekCapabilities: UInt = 7
    @objc dynamic private(set) var error: NSError?
    private var isPlayingNow = false
    @objc dynamic var playing: Bool {
        @objc(isPlaying) get { isPlayingNow }
        set {
            Diagnostics.log(.video, "WebKit full screen probe: AVKit sets playing \(newValue)")
            isPlayingNow = newValue
            run(newValue ? "v.play()" : "v.pause()")
        }
    }
    private var speed: Float = 1
    @objc dynamic var playbackSpeed: Float {
        get { speed }
        set {
            Diagnostics.log(.video, "WebKit full screen probe: AVKit sets speed \(newValue)")
            speed = newValue
            run("v.playbackRate = \(newValue)")
        }
    }
    @objc dynamic var defaultPlaybackSpeed: Float = 1
    @objc dynamic var scanSpeed: Float = 0
    @objc dynamic var state: Int = 0

    // MARK: Media selection

    @objc dynamic private(set) var audioOptions: [NSObject] = []
    @objc dynamic private(set) var audioDescriptionOptions: [NSObject] = []
    @objc dynamic private(set) var legibleOptions: [NSObject] = []
    @objc dynamic var currentAudioOption: NSObject?
    @objc dynamic var currentAudioDescriptionOption: NSObject?
    private var legible: NSObject?
    @objc dynamic var currentLegibleOption: NSObject? {
        get { legible }
        set {
            legible = newValue
            let id = (newValue?.value(forKey: "identifier") as? String) ?? ""
            Diagnostics.log(.video, "WebKit full screen probe: AVKit chose subtitles '\(id)'")
            run("var w = \(JavaScript.stringLiteral(id)); tracks(v).forEach(function(k, i) { k.mode = ('t' + i) === w ? 'hidden' : 'disabled'; })")
        }
    }

    // MARK: Volume, metadata, video

    @objc dynamic private(set) var hasAudio = true
    private var isMutedNow = false
    @objc dynamic var muted: Bool {
        @objc(isMuted) get { isMutedNow }
        set {
            isMutedNow = newValue
            run("v.muted = \(newValue)")
        }
    }
    @objc dynamic var volume: Float = 1
    @objc dynamic private(set) var metadata: NSObject?
    @objc dynamic private(set) var videoLayer: CALayer?
    @objc dynamic private(set) var videoSize = CGSize(width: 16, height: 9)
    @objc dynamic private(set) var captionLayer: CALayer?
    @objc dynamic var captionInsets = UIEdgeInsets.zero
    private let captions = CATextLayer()

    // MARK: The page

    /// Finds the video WebKit shows full screen (else the page's first), and its subtitle tracks.
    private static let find = """
        var all = [].slice.call(document.querySelectorAll('video'));
        var v = all.filter(function(x) { return x.webkitDisplayingFullscreen; })[0] || all[0];
        function tracks(v) { return [].slice.call(v.textTracks).filter(function(k) { return k.kind === 'subtitles' || k.kind === 'captions'; }); }
        """

    private func run(_ action: String) {
        guard let webView else { return }
        Task { _ = await webView.evaluate("(function(){ \(Self.find) if (!v) return null; \(action); return 'ok'; })()") }
    }

    private func refresh() {
        guard let webView else { return }
        let script = """
            (function(){ \(Self.find) if (!v) return null;
              var t = tracks(v).map(function(k, i) { var cue = [];
                if (k.mode !== 'disabled' && k.activeCues) { for (var j = 0; j < k.activeCues.length; j++) cue.push(k.activeCues[j].text); }
                return {id: 't' + i, label: k.label || k.language || ('Track ' + (i + 1)), lang: k.language, mode: k.mode, cue: cue.join('\\n')}; });
              return JSON.stringify({t: v.currentTime, d: v.duration, p: v.paused, r: v.playbackRate, rs: v.readyState,
                w: v.videoWidth, h: v.videoHeight, m: v.muted, vol: v.volume, tracks: t, title: document.title,
                waiting: v.readyState < 3 && !v.paused}); })()
            """
        Task {
            guard let text = await webView.evaluate(script), let data = text.data(using: .utf8),
                let state = try? JSONDecoder().decode(PageVideoState.self, from: data)
            else { return }
            apply(state)
        }
    }

    private func apply(_ page: PageVideoState) {
        let live = !(page.d?.isFinite ?? false)
        let duration = live ? 0 : (page.d ?? 0)
        let range = CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))
        if range != timeRange {
            timeRange = range
            currentSegment = Self.segment(range)
            segments = currentSegment.map { [$0] } ?? []
        }
        if containsLiveStreamingContent != live { containsLiveStreamingContent = live }
        let isReady = page.rs >= 1
        if isReadyNow != isReady { update("ready") { isReadyNow = isReady } }
        if isBufferingNow != page.waiting { update("buffering") { isBufferingNow = page.waiting } }
        if isPlayingNow == page.p { update("playing") { isPlayingNow = !page.p } }
        if speed != Float(page.r) { update("playbackSpeed") { speed = Float(page.r) } }
        update("playbackPosition") {
            playbackPosition = Self.position(CMTime(seconds: page.t, preferredTimescale: 600), rate: page.p ? 0 : Float(page.r))
        }
        if page.w > 0, page.h > 0, videoSize != CGSize(width: page.w, height: page.h) {
            videoSize = CGSize(width: page.w, height: page.h)
        }
        let ids = page.tracks.map { "\($0.id):\($0.label)" }
        if ids != trackIDs {
            trackIDs = ids
            legibleOptions = page.tracks.compactMap { Self.option($0.label, id: $0.id, language: $0.lang) }
            Diagnostics.log(.video, "WebKit full screen probe: page tracks \(ids)")
        }
        if metadata == nil || page.title != lastTitle {
            lastTitle = page.title
            metadata = Self.metadata(title: page.title)
        }
        let cue = page.tracks.first { $0.mode != "disabled" }?.cue ?? ""
        if (captions.string as? String) != cue {
            captions.string = cue
            if let bounds = captionLayer?.superlayer?.bounds {
                captions.frame = CGRect(x: 80, y: bounds.height * 0.72, width: bounds.width - 160, height: bounds.height * 0.25)
            }
        }
    }

    private var lastTitle: String?

    private func update(_ key: String, _ change: () -> Void) {
        willChangeValue(forKey: key)
        change()
        didChangeValue(forKey: key)
    }

    // MARK: AVKit's value objects (their headers mark them unavailable on tvOS)

    private static func make(_ name: String) -> AnyObject? {
        guard let cls = NSClassFromString(name) else { return nil }
        return (cls as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
    }

    private static func position(_ time: CMTime, rate: Float) -> NSObject? {
        let selector = NSSelectorFromString("initWithPosition:hostTime:rate:")
        guard let object = make("AVPlaybackUserInterfacePlaybackPosition"),
            let imp = (object as? NSObject)?.method(for: selector)
        else { return nil }
        typealias Init = @convention(c) (AnyObject, Selector, CMTime, CMTime, Float) -> NSObject?
        return unsafeBitCast(imp, to: Init.self)(object, selector, time, CMClockGetTime(CMClockGetHostTimeClock()), rate)
    }

    private static func segment(_ range: CMTimeRange) -> NSObject? {
        let selector = NSSelectorFromString("initWithTimeRange:segmentType:marked:requiresLinearPlayback:identifier:")
        guard let object = make("AVPlaybackUserInterfaceTimelineSegment"),
            let imp = (object as? NSObject)?.method(for: selector)
        else { return nil }
        typealias Init = @convention(c) (AnyObject, Selector, CMTimeRange, Int, Bool, Bool, NSString?) -> NSObject?
        return unsafeBitCast(imp, to: Init.self)(object, selector, range, 0, false, false, nil)
    }

    private static func option(_ name: String, id: String, language: String?) -> NSObject? {
        let selector = NSSelectorFromString("initWithDisplayName:identifier:extendedLanguageTag:mediaCharacteristics:")
        guard let object = make("AVPlaybackUserInterfaceMediaSelectionOption"),
            let imp = (object as? NSObject)?.method(for: selector)
        else { return nil }
        typealias Init = @convention(c) (AnyObject, Selector, NSString, NSString, NSString?, NSArray) -> NSObject?
        let tag = (language?.isEmpty ?? true) ? nil : language! as NSString
        return unsafeBitCast(imp, to: Init.self)(object, selector, name as NSString, id as NSString, tag, [] as NSArray)
    }

    private static func metadata(title: String?) -> NSObject? {
        guard let template = make("AVPlaybackUserInterfaceContentMetadataTemplate")?
            .perform(NSSelectorFromString("init"))?.takeUnretainedValue() as? NSObject
        else { return nil }
        template.setValue(title, forKey: "title")
        return make("AVPlaybackUserInterfaceContentMetadata")?
            .perform(NSSelectorFromString("initWithTemplate:"), with: template)?.takeUnretainedValue() as? NSObject
    }
}

/// What the page says about its video, every 0.25 s.
private struct PageVideoState: Decodable {
    struct Track: Decodable {
        let id: String
        let label: String
        let lang: String?
        let mode: String
        let cue: String
    }
    let t: Double
    let d: Double?
    let p: Bool
    let r: Double
    let rs: Int
    let w: Double
    let h: Double
    let tracks: [Track]
    let title: String?
    let waiting: Bool
}

/// The page's video layer shown again here through a portal (`CAPortalLayer`, private), scaled to
/// fit: the GPU process keeps drawing into the page's own layer, nothing is moved or fetched.
nonisolated private final class MirrorLayer: CALayer {
    weak var source: CALayer? {
        didSet { attach() }
    }
    private var portal: CALayer?

    private func attach() {
        portal?.removeFromSuperlayer()
        guard let source, let cls = NSClassFromString("CAPortalLayer") as? CALayer.Type else { return }
        let layer = cls.init()
        layer.setValue(source, forKey: "sourceLayer")
        layer.setValue(false, forKey: "matchesPosition")
        layer.setValue(false, forKey: "matchesTransform")
        layer.setValue(false, forKey: "hidesSourceLayer")
        addSublayer(layer)
        portal = layer
        setNeedsLayout()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        guard let portal, let source, source.bounds.width > 0, source.bounds.height > 0 else { return }
        let scale = min(bounds.width / source.bounds.width, bounds.height / source.bounds.height)
        portal.bounds = source.bounds
        portal.position = CGPoint(x: bounds.midX, y: bounds.midY)
        portal.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
    }
}
