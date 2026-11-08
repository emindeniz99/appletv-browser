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
        ProfileContext.activate(id)
        let browser = BrowserViewController()
        window.rootViewController = browser
        if old != nil {
            Diagnostics.log(.storage, "Switched to profile \(Profiles.shared.number(of: id))")
        }
        SiriRouter.browserDidLoad(browser)
        if let target = pendingTarget {
            pendingTarget = nil
            browser.open(target)
        }
    }
}
