//
//  NativeVideoPlayer.swift
//  Browser
//
//  Plays a page's video in AVPlayerViewController. WebKit's own video full screen fails on
//  tvOS, so the browser reads the video's source and position from the page, pauses it, plays
//  the source here with the system transport bar (scrubbing, skip, info panel, Picture in
//  Picture), and gives the position back to the page when the player closes.
//
//  Rewritten in Swift after nebula-browser (alan-maldonado/appletv-nebula-browser, at
//  30809e0): _Project/Browser/BrowserNativeVideoPlayerViewController.m and
//  BrowserVideoPlaybackCoordinator.m. Nebula draws its own transport bar; this one keeps AVKit's.
//

import AVKit
import BrowserCore
import UIKit

final class NativeVideoPlayer: NSObject {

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
    }

    let controller = AVPlayerViewController()
    private let player: AVPlayer
    private var statusObservation: NSKeyValueObservation?
    private var isInPictureInPicture = false
    private var hasFinished = false
    /// Presents the player again when Picture in Picture hands it back.
    var restoreUserInterface: ((AVPlayerViewController, @escaping (Bool) -> Void) -> Void)?
    /// Called once, when the player is closed for good, with the position to hand back.
    var onFinish: ((Double?) -> Void)?

    init(source: Source) {
        var options: [String: Any] = [:]
        if !source.headers.isEmpty {
            // Not a documented key, but AVFoundation has honoured it since iOS 7; without it
            // there is no way to send a Referer.
            options["AVURLAssetHTTPHeaderFieldsKey"] = source.headers
        }
        if !source.cookies.isEmpty { options[AVURLAssetHTTPCookiesKey] = source.cookies }
        if let userAgent = source.userAgent { options[AVURLAssetHTTPUserAgentKey] = userAgent }
        let item = AVPlayerItem(asset: AVURLAsset(url: source.url, options: options))
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = source.title as NSString
        title.extendedLanguageTag = "und"
        item.externalMetadata = [title]
        player = AVPlayer(playerItem: item)
        super.init()

        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.delegate = self

        // Seek before the first frame, so playback starts where the page was.
        let start = source.startTime
        let autoplays = source.autoplays
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, item.status == .readyToPlay, self.statusObservation != nil else { return }
                self.statusObservation = nil
                self.startPlayback(at: start, autoplays: autoplays)
            }
        }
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

    /// Closes the session: stops playback and reports where it stopped. Safe to call twice.
    private func finish() {
        guard !hasFinished else { return }
        hasFinished = true
        statusObservation = nil
        let time = player.currentTime().seconds
        let duration = player.currentItem?.duration.seconds
        player.pause()
        onFinish?(NativePlayback.handbackTime(nativeTime: time, duration: duration))
        onFinish = nil
        restoreUserInterface = nil
    }
}

// MARK: - AVPlayerViewControllerDelegate

extension NativeVideoPlayer: AVPlayerViewControllerDelegate {
    /// Menu dismisses the player. While Picture in Picture runs, the dismissal is only the
    /// full-screen view going away; the session ends when the small window closes.
    func playerViewControllerDidEndDismissalTransition(_ playerViewController: AVPlayerViewController) {
        if !isInPictureInPicture { finish() }
    }

    func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(
        _ playerViewController: AVPlayerViewController
    ) -> Bool {
        true
    }

    func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        isInPictureInPicture = true
    }

    func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
        isInPictureInPicture = false
        // Closed from the small window rather than brought back full screen.
        if playerViewController.presentingViewController == nil { finish() }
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
