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
        // Before any view exists: SwiftUI builds its accessibility elements only in hosting views
        // made after accessibility starts.
        AgentInspector.startAccessibilityIfRequested()
        let settings = BrowserSettings.shared

        let engine =
            WebKitRuntime.isAvailable ? "WebKit from \(WebKitRuntime.loadedPath ?? "the process")" : "no WebKit"
        // First, so a crash of the last run is reported before this launch's line.
        Diagnostics.startRun(build: SettingsView.version)
        Diagnostics.log(.launch, "Launch \(SettingsView.version), tvOS \(UIDevice.current.systemVersion), \(engine)")

        ContentBlocker.isEnabled = settings.blockAds
        BlocklistLibrary.shared.start()
        CookieBanners.prepare()
        TrackingParameterRemoval.prepare()
        TopShelfPublisher.shared.start(library: LibraryStore.shared)
        // The window and URL opening live in SceneDelegate.
        return true
    }
}
