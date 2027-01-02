// A tvOS app with nothing but AVPlayerViewController, to learn whether any app of ours gets a Now Playing
// card in the Apple TV's Control Center (docs/bugs/2026-11-08-control-center-no-audio.md). It plays the clip
// in its bundle over and over and writes what the player and the audio session say to Caches/bare.log.
//
//   -session YES    sets .playback/.moviePlayback and activates the session before it plays; otherwise AVKit's own.

import AVKit
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var looper: AVPlayerLooper?
    private var timer: Timer?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene, let clip = Bundle.main.url(forResource: "clip", withExtension: "mp4") else { return }
        let audio = AVAudioSession.sharedInstance()
        if UserDefaults.standard.bool(forKey: "session") {
            try? audio.setCategory(.playback, mode: .moviePlayback)
            try? audio.setActive(true)
        }
        let item = AVPlayerItem(url: clip)
        item.externalMetadata = [(AVMetadataIdentifier.commonIdentifierTitle, "Bare player film"),
            (.iTunesMetadataTrackSubTitle, "Bare player subtitle")].map { key, text in
            let entry = AVMutableMetadataItem()
            entry.identifier = key
            entry.value = text as NSString
            entry.extendedLanguageTag = "und"
            return entry
        }
        let player = AVQueuePlayer()
        looper = AVPlayerLooper(player: player, templateItem: item)
        let controller = AVPlayerViewController()
        controller.player = player
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        player.play()

        let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "bare.log")
        try? Data().write(to: file)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                let line = "\(ISO8601DateFormatter().string(from: Date())) at \(Int(player.currentTime().seconds)) s, "
                    + "\(player.timeControlStatus == .playing ? "playing" : "not playing"), \(audio.category.rawValue) "
                    + "\(audio.mode.rawValue) options \(audio.categoryOptions.rawValue), output volume \(audio.outputVolume), "
                    + "route \(audio.currentRoute.outputs.map(\.portType.rawValue)), app state \(UIApplication.shared.applicationState.rawValue)\n"
                if let handle = try? FileHandle(forWritingTo: file) {
                    handle.seekToEndOfFile()
                    handle.write(Data(line.utf8))
                }
            }
        }
    }
}
