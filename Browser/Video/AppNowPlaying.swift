//
//  AppNowPlaying.swift
//  Browser
//
//  A trial, off unless `-WBAppNowPlaying YES` is passed (or the key is set in the app's defaults):
//  the app publishes Now Playing itself while a page plays sound, in front and in the background,
//  so the TV's Control Center has a player of the app's own to show. WebKit publishes the page's
//  media too, from its GPU process, and on tvOS 27.2 Control Center showed neither that player nor,
//  in the background, anything at all (docs/bugs/2026-11-08-control-center-no-audio.md, Control
//  Center shows nothing for a page's audio). The switch lets the owner compare both on the TV.
//
//  The info comes from the page's reports (`PageMediaSession.nowPlaying`): the page's title and
//  site (in a private tab only "Private Tab"), the position, and rate 1 or 0; a stream without a
//  duration is a live stream. `playbackState` is set too, which tvOS read from the app's player
//  before (engine.md, Page media: it showed "Paused" while the page played when it was never
//  set). Play, pause and toggle go to the element through the page's media command script. Every
//  closure MediaPlayer is given is made in a `nonisolated` function: MediaPlayer calls them on
//  its own queue, and one made in main-actor code stopped the app on 2026-11-07
//  (docs/crash-audit.md).
//

import AVFoundation
import BrowserCore
import MediaPlayer
import UIKit

final class AppNowPlaying {
    /// The trial switch: `-WBAppNowPlaying YES`.
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "WBAppNowPlaying") }
    /// Third variant (`-WBNowPlayingSession YES`, with the first): publish through an
    /// `MPNowPlayingSession`, tvOS's own Now Playing API, around a silent `AVPlayer` with no item,
    /// made the active session, and call `beginReceivingRemoteControlEvents`. Music on the TV shows
    /// a tile in Control Center; this tries what a tvOS media app has that the first two lack.
    static var usesSession: Bool { UserDefaults.standard.bool(forKey: "WBNowPlayingSession") }

    /// The session of the third variant, made once.
    private lazy var session: MPNowPlayingSession = {
        let session = MPNowPlayingSession(players: [AVPlayer()])
        session.automaticallyPublishesNowPlayingInfo = false
        return session
    }()

    private var infoCenter: MPNowPlayingInfoCenter {
        Self.usesSession ? session.nowPlayingInfoCenter : .default()
    }

    private var commandCenter: MPRemoteCommandCenter {
        Self.usesSession ? session.remoteCommandCenter : .shared()
    }

    private weak var tab: BrowserTab?
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    /// The element published, to log when it changes.
    private var publishedKey: String?

    /// Publishes `tab`'s media while it plays sound or holds a paused element that played, and
    /// clears it once the page has none (ended, a new page, another tab without media).
    func update(tab: BrowserTab?, playsAudio: Bool) {
        guard Self.isEnabled else { return }
        self.tab = tab
        // Hide What's Playing from Other Devices: the trial publishes nothing either.
        guard let tab, let item = tab.media.nowPlaying, !BrowserSettings.shared.hidesNowPlaying else {
            clear()
            return
        }
        addCommandsIfNeeded()
        if Self.usesSession, publishedKey == nil {
            UIApplication.shared.beginReceivingRemoteControlEvents()
            session.becomeActiveIfPossible(completion: Self.activationLog())
        }
        let center = infoCenter
        center.nowPlayingInfo = Self.info(for: item, in: tab, playing: playsAudio)
        center.playbackState = playsAudio ? .playing : .paused
        let key = "\(item.report.frame):\(item.report.id):\(playsAudio)"
        if key != publishedKey {
            publishedKey = key
            Diagnostics.log(.video, "App Now Playing: published, \(playsAudio ? "playing" : "paused")")
        }
    }

    private func clear() {
        guard publishedKey != nil || !commandTargets.isEmpty else { return }
        let center = infoCenter
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
        if Self.usesSession { UIApplication.shared.endReceivingRemoteControlEvents() }
        for (command, target) in commandTargets { command.removeTarget(target) }
        commandTargets = []
        publishedKey = nil
        Diagnostics.log(.video, "App Now Playing: cleared")
    }

    private static func info(for item: PageMediaSession.Item, in tab: BrowserTab, playing: Bool) -> [String: Any] {
        var info: [String: Any] = [
            MPNowPlayingInfoPropertyElapsedPlaybackTime: item.position(at: Date()),
            MPNowPlayingInfoPropertyPlaybackRate: playing ? item.report.rate : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: item.report.isVideo
                ? MPNowPlayingInfoMediaType.video.rawValue : MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let duration = item.report.duration {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        } else {
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
        }
        if tab.isPrivate {
            info[MPMediaItemPropertyTitle] = String(localized: "Private Tab")
        } else {
            info[MPMediaItemPropertyTitle] = tab.displayTitle
            info[MPMediaItemPropertyArtist] = URLResolver.displayHost(tab.url)
        }
        return info
    }

    /// MediaPlayer calls it on a queue of its own: made outside the main actor
    /// (docs/crash-audit.md). `Diagnostics` is nonisolated.
    nonisolated private static func activationLog() -> @Sendable (Bool) -> Void {
        { active in Diagnostics.log(.video, "App Now Playing: session \(active ? "active" : "not active")") }
    }

    // MARK: Remote commands

    private func addCommandsIfNeeded() {
        guard commandTargets.isEmpty else { return }
        commandTargets = Self.addTargets(to: commandCenter) { [weak self] command in
            guard let tab = self?.tab, let item = tab.media.nowPlaying else { return }
            tab.send(command, to: item)
        }
    }

    /// Made outside the main actor: MediaPlayer documents no queue for command handlers, and a
    /// handler made in main-actor code traps anywhere but the main thread. Each handler answers
    /// at once and sends the command to the page on the main actor.
    nonisolated private static func addTargets(
        to center: MPRemoteCommandCenter, send: @escaping @MainActor @Sendable (PageMediaCommand) -> Void
    ) -> [(MPRemoteCommand, Any)] {
        let commands: [(MPRemoteCommand, PageMediaCommand)] = [
            (center.playCommand, .play), (center.pauseCommand, .pause),
            (center.togglePlayPauseCommand, .togglePlayPause),
        ]
        return commands.map { command, pageCommand in
            command.isEnabled = true
            let target = command.addTarget { _ in
                Task { @MainActor in send(pageCommand) }
                return .success
            }
            return (command, target)
        }
    }
}
