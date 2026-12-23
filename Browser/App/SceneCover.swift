//
//  SceneCover.swift
//  Browser
//
//  A plain screen over the whole scene, in the colour of the app's own screens: the app switcher's
//  card of private content (`BrowserViewController.coverIfPrivate`), and the old profile's page while
//  a switch leaves it (`ProfileSwitch`).
//

import UIKit

@MainActor
enum SceneCover {
    /// A window of its own, above the highest one, and not a view in the browser's window: the native
    /// player, presented full screen, takes the browser's view out of its window, and WebKit's page
    /// full screen draws in a window of its own
    /// (docs/bugs/2026-11-08-app-switcher-private-video.md). It shows until `isHidden` is set or nothing
    /// holds it.
    static func show(in scene: UIWindowScene, identifier: String) -> UIWindow {
        let levels = scene.windows.map(\.windowLevel.rawValue)
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = UIWindow.Level((levels.max() ?? UIWindow.Level.normal.rawValue) + 1)
        let content = UIViewController()
        content.view.backgroundColor = Theme.uiColor(.neutral)
        content.view.isAccessibilityElement = true
        content.view.accessibilityIdentifier = identifier
        cover.rootViewController = content
        // Shown, not made key: the key window keeps focus and the remote's presses.
        cover.isHidden = false
        return cover
    }
}
