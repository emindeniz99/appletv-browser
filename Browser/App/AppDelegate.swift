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
        AgentInspector.startAccessibilityAtLaunch()

        let engine =
            WebKitRuntime.isAvailable ? "WebKit from \(WebKitRuntime.loadedPath ?? "the process")" : "no WebKit"
        // A stand-in for tvOS emptying Caches, before anything opens a file there (UI tests).
        let purged = TestMode.purgeCachesIfAsked()
        // First, so a crash of the last run is reported before this launch's line.
        Diagnostics.startRun(build: SettingsView.version)
        Diagnostics.log(.launch, "Launch \(SettingsView.version), tvOS \(UIDevice.current.systemVersion), \(engine)")
        if let purged { Diagnostics.log(.storage, "Test purge: removed \(purged) items of Library/Caches and tmp") }
        WebKitFullscreenProbe.startIfAsked()
        // Right after: a kill probe's leftovers say the 1 MB kill ended the last run.
        StorageProbe.cleanUpKillProbe()
        // The PDF reader's files of the last run (a private tab's included) go before any tab opens.
        PDFDownload.removeLeftovers()
        // So does WebKit's shader cache, which every profile shares: a page could time what the
        // last run's pages compiled (docs/bugs/2026-12-01-profile-switch-old-audio.md).
        WebKitProcesses.removeShaderCacheAtLaunch()

        // Before any store or suite is opened, the device's included: the stored data reaches this
        // build's format (docs/storage.md, Migrations).
        ProfileStorage.migrateStoredData()
        // Before anything asks WebKit for a store or a web view, which launches its processes:
        // each takes the website language when it starts, never later (`WebsiteLanguages.swift`).
        LanguageSettings.applyAtLaunch()
        // Before any store is made: nothing of a deleted profile or of the probe is open yet.
        Profiles.shared.deletePending()
        ProfileStorage.removeOldLayout()
        StorageProbe.runIfAsked()
        StorageProbe.runKillProbeIfAsked()
        StorageProbe.runBenchmarkIfAsked()
        AddOnCopy.start()
        // Before the block lists start: their refresh at launch reads it.
        SystemResources.start()
        BlocklistLibrary.shared.start()
        CookieBanners.prepare()
        TrackingParameterRemoval.prepare()
        // The profile (or the picker), the window and URL opening live in SceneDelegate.
        return true
    }
}
