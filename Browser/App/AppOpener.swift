//
//  AppOpener.swift
//  Browser
//
//  Opens another app on the Apple TV: Infuse at a video (`InfuseLink`) and the YouTube app
//  (`YouTubeLink`). Their schemes are in LSApplicationQueriesSchemes, so `canOpenURL` answers
//  whether each is installed, and a row for an app that is not installed is never shown.
//
//  The simulator has neither app. `-WBTestAppOpener YES` puts a fake in their place for UI
//  tests: every app counts as installed, nothing opens, and the address goes to a toast and the
//  diagnostics log (scheme only) so a test can read what would have opened.
//

import BrowserCore
import UIKit

@MainActor
enum AppOpener {
    static let isFake = TestMode.fakeAppOpener
    /// The fake's last address, read by the fake's toast.
    private(set) static var lastFakeAddress: URL?

    /// Whether the app that `probe` names is installed.
    static func canOpen(_ probe: URL) -> Bool {
        isFake || UIApplication.shared.canOpenURL(probe)
    }

    /// Opens `url` in its app; `done` hears whether it opened. The log does not name the app a private
    /// tab opened: the YouTube app is a site's.
    static func open(_ url: URL, isPrivate: Bool, done: @escaping (Bool) -> Void = { _ in }) {
        let app = isPrivate ? "another app" : "the \(url.scheme ?? "") app"
        Diagnostics.log(.navigation, "Opening \(app)")
        if isFake {
            lastFakeAddress = url
            done(true)
            return
        }
        Task {
            let opened = await UIApplication.shared.open(url)
            if !opened { Diagnostics.log(.navigation, "Opening \(app) failed") }
            done(opened)
        }
    }
}
