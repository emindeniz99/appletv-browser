//
//  ProfileSwitch.swift
//  Browser
//
//  Opening a profile: at launch, from the picker, or after deleting the active one. The old
//  profile's browser leaves first (its tabs saved and closed, media stopped), then the new
//  profile's context is made and a new browser becomes the window's root, the same path a launch
//  takes (docs/design/profiles.md, Switching).
//

import BrowserCore
import UIKit

@MainActor
enum ProfileSwitch {
    /// A page asked for (Top Shelf, a Siri shortcut, `appletvbrowser://open`) while no profile
    /// was open yet: it opens in the profile chosen next, after its PIN.
    static var pendingTarget: URL?

    /// True while a switch runs, so a second choice cannot start another.
    private(set) static var isSwitching = false

    /// Opens profile `id` in `window`, leaving the one open before (if any).
    static func open(_ id: String, in window: UIWindow) async {
        guard !isSwitching else { return }
        isSwitching = true
        defer { isSwitching = false }
        let old = window.rootViewController as? BrowserViewController
        if let old { await old.leaveProfile() }
        show(id, in: window)
        if old != nil {
            Diagnostics.log(.storage, "Switched to profile \(Profiles.shared.number(of: id))")
        }
    }

    /// Writes into the active profile while nothing of it is open, then opens it again: a restore
    /// from the phone (`PhoneBackup`). Its browser leaves as for a switch (tabs saved, private
    /// tabs closed), `write` runs, and a new context reads everything back, so no library or list
    /// holding the old values in memory writes them over the new ones. The saved tabs come back
    /// whatever On Launch says. Nil when a switch is already running.
    static func reopen<Result>(in window: UIWindow, _ write: () -> Result) async -> Result? {
        guard !isSwitching, let old = window.rootViewController as? BrowserViewController else { return nil }
        isSwitching = true
        defer { isSwitching = false }
        await old.leaveProfile()
        let result = write()
        TabManager.restoresNextSession = true
        show(ProfileContext.current.id, in: window)
        return result
    }

    /// Makes `id` the active profile and its browser the window's root; nothing was open before
    /// (a launch, or the picker at launch).
    static func show(_ id: String, in window: UIWindow) {
        ProfileContext.activate(id)
        let browser = BrowserViewController()
        window.rootViewController = browser
        SiriRouter.browserDidLoad(browser)
        if let target = pendingTarget {
            pendingTarget = nil
            browser.open(target)
        }
        // The probe's identifier store goes once WebKit's stores are up (a profile's store is
        // made as its first tab loads).
        Task {
            try? await Task.sleep(for: .seconds(10))
            await ProfileStorage.removeProbeIdentifierStore()
        }
    }
}
