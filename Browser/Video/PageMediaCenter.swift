//
//  PageMediaCenter.swift
//  Browser
//
//  What the system hears about the shown tab's audio and video (`PageMediaSession`, checked
//  against WebKit's own playback state):
//
//  - The screen stays awake (`isIdleTimerDisabled`) while a page video or audio plays that
//    someone is watching, and only while the app is in front.
//  - The audio session is `.playback` and active while the page plays sound, so an audio page can
//    keep playing in the background (`UIBackgroundModes` audio).
//
//  Now Playing belongs to WebKit. Its GPU process publishes the page's media to MediaRemote
//  itself, as a player of its own under the app ("com.apple.WebKit.GPU/<bundle id>"),
//  with the page's Media Session metadata and actions, the real playback state, and the remote's
//  commands going straight to the element (that is why a held Play/Pause pauses a playing page
//  video). The app published a second player beside it until 2026-11-07, which MediaRemote
//  showed as "Paused" while the page played, and whose commands went through a page script: two
//  players for one sound (docs/engine.md, Page media).
//
//  While the native player is on screen AVKit does all of this itself (`updatesNowPlayingInfoCenter`
//  and its own remote commands).
//

import AVFoundation
import BrowserCore
import UIKit

final class PageMediaCenter {
    private var isSessionActive = false
    /// Whether the shown page's media played, and kept the screen awake, at the last update, to
    /// log when either changes.
    private var wasPlaying = false
    private var wasHoldingScreen = false
    /// The trial of the app's own Now Playing (`-WBAppNowPlaying YES`).
    private let appNowPlaying = AppNowPlaying()
    /// The audio session's interruptions, logged while this center lives.
    private let interruptions: NotificationObservation

    /// Images for the native player's Now Playing come from an ephemeral session: no cookies,
    /// cache or credentials, and at most 20 s for the whole fetch.
    private static let imageSession = URLSession(configuration: .browserEphemeral(resourceTimeout: 20))

    /// Brings the system up to date with `tab` (the one on screen). `webKitState` is what WebKit
    /// says the page's media is doing (nil when it cannot tell), weighed against the page's
    /// reports (`PageMediaSession.verdict`). `isAppActive` is false while the app is in the
    /// background; `isNativePlayerShown` while AVKit's player has the media. Returns the seconds
    /// after which to update again, nil when the next report will do.
    @discardableResult
    func update(tab: BrowserTab?, webKitState: MediaPlaybackState?, isAppActive: Bool, isNativePlayerShown: Bool)
        -> TimeInterval?
    {
        let media = tab?.media ?? PageMediaSession()
        let verdict = media.verdict(webKit: webKitState, at: Date())
        let holdsScreen = isAppActive && !isNativePlayerShown && verdict.keepsScreenAwake
        UIApplication.shared.isIdleTimerDisabled = holdsScreen
        let state = webKitState.map { "\($0)" } ?? "unknown"
        let last = media.latest.map { " after \($0.event)\($0.isMuted ? ", muted" : "")" } ?? ""
        if holdsScreen != wasHoldingScreen {
            wasHoldingScreen = holdsScreen
            Diagnostics.log(
                .video, "Screen saver \(holdsScreen ? "held off" : "allowed")\(last) (WebKit: \(state))")
        }
        guard !isNativePlayerShown else { return nil }
        updateAudioSession(playing: verdict.playsAudio)
        appNowPlaying.update(tab: tab, playsAudio: verdict.playsAudio)
        if verdict.playsAudio != wasPlaying {
            wasPlaying = verdict.playsAudio
            Diagnostics.log(.video, "Page media \(wasPlaying ? "playing" : "stopped")\(last) (WebKit: \(state))")
        }
        return verdict.recheckAfter
    }

    /// The page's share image (`og:image`), fetched without cookies; nil for a private tab or a
    /// page without one. The native player shows it in Now Playing.
    static func shareImage(of tab: BrowserTab) async -> UIImage? {
        guard !tab.isPrivate, let address = await tab.shareImageURL() else { return nil }
        return await image(at: address)
    }

    /// An image of at most 4 MB from `url`; a larger body is stopped at the cap.
    private static func image(at url: URL) async -> UIImage? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        guard
            let (data, response) = try? await CappedFetch.data(
                for: request, session: imageSession, maxBytes: 4 * 1024 * 1024),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return UIImage(data: data)
    }

    init() {
        // Interruptions of the app's own session, to see in the log what takes the audio from it.
        // Held, so the observer goes with this center: each switch makes a new one, and a dropped
        // token kept every old center's block, one log line each per interruption.
        interruptions = NotificationObservation(AVAudioSession.interruptionNotification) { note in
            let info = note.userInfo ?? [:]
            let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            // Why, for the Now Playing trial (docs/bugs/2026-11-08-control-center-no-audio.md): an
            // interruption began as the page started playing on the TV, and an interrupted app is
            // not the now playing app.
            let reason = (info[AVAudioSessionInterruptionReasonKey] as? UInt).map { "reason \($0)" } ?? "no reason"
            let suspended = (info[AVAudioSessionInterruptionWasSuspendedKey] as? Bool) == true ? ", was suspended" : ""
            let other = AVAudioSession.sharedInstance().isOtherAudioPlaying ? ", other audio playing" : ""
            Diagnostics.log(
                .video,
                "Audio session interrupted: \(type == .ended ? "ended" : "began") (\(reason)\(suspended)\(other))")
        }
    }

    // MARK: Audio session

    /// `.playback` while the page plays sound, so it is heard with the Silent switch and can go on
    /// in the background; let go once nothing plays.
    ///
    /// Mixable: the sound itself is WebKit's, played from its GPU process under an audio session of
    /// its own, which WebKit activates as the element starts. A non-mixable activation here, right
    /// after it, competes with that session; on the TV source A's video (loaded before its Play)
    /// logged `playing` and stopped in the same second at 00:00
    /// (docs/bugs/2026-11-08-source-a-stuck-at-zero.md). A mixable session interrupts no one.
    private func updateAudioSession(playing: Bool) {
        guard playing != isSessionActive else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            if playing {
                // `-WBExclusiveAudio YES` (a trial,
                // docs/bugs/2026-11-08-control-center-no-audio.md): not mixable, which Apple names
                // as a condition for an app to become the now playing app (WWDC22, session 110338).
                let exclusive = TestMode.exclusiveAudio
                try session.setCategory(.playback, mode: .default, options: exclusive ? [] : [.mixWithOthers])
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
