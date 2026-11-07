//
//  PageMediaCenter.swift
//  Browser
//
//  What the system hears about the shown tab's audio and video (`PageMediaSession`):
//
//  - The screen stays awake (`isIdleTimerDisabled`) while a page video or audio plays that
//    someone is watching, and only while the app is in front.
//  - Now Playing (`MPNowPlayingInfoCenter`) shows the page's media, with the page title, the
//    site, its share image or icon, the duration, position and rate, so Control Center and the
//    iPhone remote show it; `MPRemoteCommandCenter` play, pause, toggle, skip ±10 s and seek
//    reach the page's element. A private tab shows only "Private Tab".
//  - The audio session is `.playback` and active while the page plays sound, so an audio page can
//    keep playing in the background (`UIBackgroundModes` audio).
//
//  While the native player is on screen AVKit does all of this itself (`updatesNowPlayingInfoCenter`
//  and its own remote commands), so the page's part steps aside.
//

import AVFoundation
import BrowserCore
import MediaPlayer
import UIKit

final class PageMediaCenter {
    private weak var tab: BrowserTab?
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    /// The artwork for the page now shown in Now Playing, and the page it belongs to.
    private var artwork: MPMediaItemArtwork?
    private var artworkPage: URL?
    private var artworkTask: Task<Void, Never>?
    private var isSessionActive = false
    /// The element Now Playing shows (frame token and id), to log when it changes.
    private var nowPlayingKey: String?

    /// Images for Now Playing come from an ephemeral session: no cookies, cache or credentials.
    private static let imageSession = URLSession(configuration: .browserEphemeral)

    /// Brings the system up to date with `tab` (the one on screen). `isAppActive` is false while
    /// the app is in the background; `isNativePlayerShown` while AVKit's player has the media.
    func update(tab: BrowserTab?, isAppActive: Bool, isNativePlayerShown: Bool) {
        self.tab = tab
        let media = tab?.media ?? PageMediaSession()
        UIApplication.shared.isIdleTimerDisabled = isAppActive && !isNativePlayerShown && media.keepsScreenAwake
        guard !isNativePlayerShown else {
            removeCommands()
            return
        }
        updateAudioSession(playing: media.isPlayingAudio)
        guard let tab, let item = media.nowPlaying else {
            removeCommands()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            nowPlayingKey = nil
            return
        }
        addCommandsIfNeeded()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info(for: item, in: tab)
        let key = item.report.frame + ":" + item.report.id
        if key != nowPlayingKey {
            nowPlayingKey = key
            Diagnostics.log(.video, "Now Playing: the page's \(item.report.isVideo ? "video" : "audio")")
        }
        if !tab.isPrivate, let page = tab.url, page != artworkPage { loadArtwork(for: page, in: tab) }
    }

    private func info(for item: PageMediaSession.Item, in tab: BrowserTab) -> [String: Any] {
        var info: [String: Any] = [
            MPNowPlayingInfoPropertyElapsedPlaybackTime: item.position(at: Date()),
            MPNowPlayingInfoPropertyPlaybackRate: item.report.isPlaying ? item.report.rate : 0,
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
            if let artwork, artworkPage == tab.url { info[MPMediaItemPropertyArtwork] = artwork }
        }
        return info
    }

    /// The page's share image, else its site icon: fetched once per page, never for a private tab.
    private func loadArtwork(for page: URL, in tab: BrowserTab) {
        artworkTask?.cancel()
        artworkPage = page
        artwork = FaviconStore.shared.cachedImage(for: page).map(Self.artwork)
        artworkTask = Task { [weak self, weak tab] in
            guard let tab, let image = await Self.shareImage(of: tab), !Task.isCancelled else { return }
            guard let self, self.artworkPage == page else { return }
            self.artwork = Self.artwork(image)
            if let current = self.tab, current === tab, let item = tab.media.nowPlaying {
                MPNowPlayingInfoCenter.default().nowPlayingInfo = self.info(for: item, in: tab)
            }
        }
    }

    /// The page's share image (`og:image`), fetched without cookies; nil for a private tab or a
    /// page without one.
    static func shareImage(of tab: BrowserTab) async -> UIImage? {
        guard !tab.isPrivate, let address = await tab.shareImageURL() else { return nil }
        return await image(at: address)
    }

    /// An image of at most 4 MB from `url`.
    private static func image(at url: URL) async -> UIImage? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await imageSession.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 4 * 1024 * 1024
        else { return nil }
        return UIImage(data: data)
    }

    /// MediaPlayer calls the handler on its own queue. Made inside the main actor (the module's
    /// default isolation), the handler was main-actor code, and Swift's isolation check stopped
    /// the app the first time Now Playing asked for the picture (tvOS 27.2, three crashes on the
    /// Apple TV, 2026-11-07, BUGS.md). Built here, outside the main actor, it may run anywhere.
    nonisolated private static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    // MARK: Remote commands

    private func addCommandsIfNeeded() {
        guard commandTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
        commandTargets = Self.addTargets(to: center) { [weak self] pageCommand in
            guard let self, let tab = self.tab, let item = tab.media.nowPlaying else {
                return .noActionableNowPlayingItem
            }
            tab.send(pageCommand, to: item)
            return .success
        }
    }

    /// MediaPlayer documents no queue for command handlers, and a handler made in main-actor code
    /// traps when it is called anywhere else, as the artwork handler did (BUGS.md). Made here,
    /// outside the main actor, a handler reads the command where it is called and sends it to the
    /// page on the main actor: at once on the main thread, else by a hop, answering success.
    nonisolated private static func addTargets(
        to center: MPRemoteCommandCenter,
        send: @escaping @MainActor @Sendable (PageMediaCommand) -> MPRemoteCommandHandlerStatus
    ) -> [(MPRemoteCommand, Any)] {
        let handlers: [(MPRemoteCommand, @Sendable (MPRemoteCommandEvent) -> PageMediaCommand?)] = [
            (center.playCommand, { _ in .play }),
            (center.pauseCommand, { _ in .pause }),
            (center.togglePlayPauseCommand, { _ in .togglePlayPause }),
            (center.skipForwardCommand, { _ in .skip(10) }),
            (center.skipBackwardCommand, { _ in .skip(-10) }),
            (
                center.changePlaybackPositionCommand,
                { ($0 as? MPChangePlaybackPositionCommandEvent).map { .seek($0.positionTime) } }
            ),
        ]
        return handlers.map { command, read in
            command.isEnabled = true
            let target = command.addTarget { event in
                guard let pageCommand = read(event) else { return .noActionableNowPlayingItem }
                if Thread.isMainThread { return MainActor.assumeIsolated { send(pageCommand) } }
                Diagnostics.log(.video, "A Now Playing command arrived off the main thread")
                DispatchQueue.main.async { _ = send(pageCommand) }
                return .success
            }
            return (command, target)
        }
    }

    private func removeCommands() {
        for (command, target) in commandTargets { command.removeTarget(target) }
        commandTargets = []
    }

    // MARK: Audio session

    /// `.playback` while the page plays sound, so it is heard with the Silent switch and can go on
    /// in the background; let go once nothing plays.
    private func updateAudioSession(playing: Bool) {
        guard playing != isSessionActive else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            if playing {
                try session.setCategory(.playback, mode: .default)
                try session.setActive(true)
            } else {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
            }
            isSessionActive = playing
        } catch {
            Diagnostics.log(.video, "Audio session \(playing ? "activation" : "release") failed: \(error)")
        }
    }
}
