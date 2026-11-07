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
//
//  While the native player is on screen AVKit does all of this itself (`updatesNowPlayingInfoCenter`
//  and its own remote commands), so the page's part steps aside.
//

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
        guard let tab, let item = media.nowPlaying else {
            removeCommands()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        addCommandsIfNeeded()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info(for: item, in: tab)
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

    private static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    // MARK: Remote commands

    private func addCommandsIfNeeded() {
        guard commandTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
        let handlers: [(MPRemoteCommand, (MPRemoteCommandEvent) -> PageMediaCommand?)] = [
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
        for (command, makeCommand) in handlers {
            command.isEnabled = true
            let target = command.addTarget { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, let tab = self.tab, let item = tab.media.nowPlaying,
                        let pageCommand = makeCommand(event)
                    else { return .noActionableNowPlayingItem }
                    tab.send(pageCommand, to: item)
                    return .success
                }
            }
            commandTargets.append((command, target))
        }
    }

    private func removeCommands() {
        for (command, target) in commandTargets { command.removeTarget(target) }
        commandTargets = []
    }
}
