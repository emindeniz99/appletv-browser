//
//  QuitToApply.swift
//  Browser
//
//  Settings' Quit Now, for Website Language and App Language, which apply at launch
//  (`LanguageSettings`). tvOS has no API for an app to quit or relaunch itself
//  (docs/research/2026-11-16-language-settings.md, Quitting to apply). So the app goes to the Home
//  screen the way the TV button sends it, through UIKit's own `-[UIApplication suspend]`, which
//  runs the whole background path: the tabs, bookmarks, the store's lists and the add-on copy are
//  written, the cookie backup starts, and the crash marker is removed (`SceneDelegate`). Once the
//  app is in the background and the cookie backup is done, the process ends. The next launch is an
//  ordinary one: On Launch's choice, no "ended unexpectedly" line, and a profile with a PIN counts
//  Lock After from the moment it left.
//
//  Without `suspend` (a tvOS that drops it) nothing quits: Settings says how to quit from the app
//  switcher instead.
//

import BrowserCore
import BrowserStore
import UIKit

@MainActor
enum QuitToApply {
    private static let suspend = NSSelectorFromString("suspend")

    /// Whether this tvOS lets the app send itself to the Home screen.
    static var isAvailable: Bool { UIApplication.shared.responds(to: suspend) }

    /// Set from Quit Now until the process ends.
    private(set) static var isQuitting = false

    /// Quit Now: to the Home screen, then the end of the process (`didEnterBackground`).
    static func quit() {
        guard isAvailable, !isQuitting else { return }
        isQuitting = true
        Diagnostics.log(.launch, "Quit Now: quitting so the language settings apply at the next launch")
        UIApplication.shared.perform(suspend)
    }

    /// The scene went to the background after its own saves. Under Quit Now the process ends once
    /// the cookie backup the background path started has a copy of its own finished, at most
    /// `cookieWait` later.
    static func didEnterBackground() {
        guard isQuitting else { return }
        Task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await CookieVault.backUpNow() }
                group.addTask { try? await Task.sleep(for: cookieWait) }
                await group.next()
                group.cancelAll()
            }
            BrowserStore.shared.flush()
            Diagnostics.log(.launch, "Quit Now: everything saved, the process ends")
            Diagnostics.runLeftFront()
            exit(0)
        }
    }

    /// How long the end waits for the cookie backup.
    static let cookieWait: Duration = .seconds(3)
}
