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
    /// The waiting link asks for the page's video to play (a Top Shelf video's Play).
    static var pendingResume = false
    /// The waiting link is a Top Shelf tile of a favourite marked Open as App (C32).
    static var pendingAsApp = false

    /// True while a switch runs, so a second choice cannot start another.
    private(set) static var isSwitching = false

    /// Opens profile `id` in `window`, leaving the one open before (if any). `locked`: behind the
    /// locked picker, for a profile with a PIN nobody typed (`ProfileOpening`).
    static func open(_ id: String, in window: UIWindow, locked: Bool) async {
        guard !isSwitching else { return }
        isSwitching = true
        defer { isSwitching = false }
        let old = window.rootViewController as? BrowserViewController
        let left = ProfileContext.current.id
        if let old { await old.leaveProfile() }
        // A profile left for another one keeps no unlock: a launch into it asks for its PIN.
        if old != nil, left != id { ProfilePIN.clearUnlocked(left) }
        show(id, in: window, locked: locked)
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
        // Unlocked before stays unlocked; a profile that locked meanwhile (Lock After while the
        // write ran) opens behind its picker again, which went with the old browser.
        let again = ProfileOpening.unchosen(
            ProfileContext.current.id, in: Profiles.shared.list, pinTyped: !ProfileLockState.isLocked)
        show(again.id, in: window, locked: again.locked)
        return result
    }

    /// Makes `id` the active profile and its browser the window's root; nothing was open before
    /// (a launch, or the picker at launch). With `locked` the locked picker is over its pages from
    /// the first frame, its own card focused, as after Lock After: they never show before the PIN.
    static func show(_ id: String, in window: UIWindow, locked: Bool) {
        // iCloud's changes for the profile land before anything of it is read (docs/storage.md,
        // iCloud): its libraries are made from what is written here.
        ICloudService.shared.opening(id)
        // Before the browser is made, so the phone remote it attaches to sends nothing of it.
        ProfileLockState.isLocked = locked
        ProfileContext.activate(id)
        // Open and unlocked: a launch within Lock After opens it again without the PIN.
        if !locked, Profiles.shared.list.profile(id)?.hasPIN == true { ProfilePIN.markUnlocked(id) }
        let browser = BrowserViewController()
        window.rootViewController = browser
        // Show Remote Presses is the profile's (C52).
        RemoteVisualizerWindow.refresh()
        if locked {
            browser.presentProfilePicker(.locked(active: id), animated: false)
            Diagnostics.log(.storage, "Profile \(Profiles.shared.number(of: id)) opened locked behind the picker")
        } else {
            // Behind the locked picker these wait for the PIN (`ProfileActions.unlock`): opening a
            // page closes what is in front.
            SiriRouter.profileDidOpen(browser)
            if let target = pendingTarget {
                pendingTarget = nil
                browser.open(target, resume: pendingResume, asApp: pendingAsApp)
                pendingResume = false
                pendingAsApp = false
            }
        }
        // The probe's identifier store goes once WebKit's stores are up (a profile's store is
        // made as its first tab loads).
        Task {
            try? await Task.sleep(for: .seconds(10))
            await ProfileStorage.removeProbeIdentifierStore()
        }
    }
}
