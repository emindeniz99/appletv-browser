//
//  AppDelegate.swift
//  Browser
//

import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let settings = BrowserSettings.shared

        ContentBlocker.prepare(enabled: settings.blockAds)
        LibraryStore.shared.startCloudSync()
        TopShelfPublisher.shared.start(library: LibraryStore.shared)
        // The window and URL opening live in SceneDelegate.
        return true
    }
}
