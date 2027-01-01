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
    /// was open yet, or while one was being left: it opens in the profile chosen next, after its PIN.
    static var pendingTarget: URL?
    /// The waiting link asks for the page's video to play (a Top Shelf video's Play).
    static var pendingResume = false
    /// The waiting link is a Top Shelf tile of a favourite marked Open as App (C32).
    static var pendingAsApp = false

    /// True from the moment a switch is asked for until the next browser is up, so a second choice
    /// cannot start another, and what a phone sends meanwhile is refused (`PhoneRemote.perform`).
    private(set) static var isSwitching = false
    /// The browser a switch is leaving, while it runs: a page asked for from outside must not open
    /// in it, or its address goes into the old profile's saved tabs and history
    /// (docs/bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md).
    private static weak var leaving: BrowserViewController?

    /// Whether `browser` is being left or was: what waited for a screen to close, or for a page, must
    /// not run in it any more (docs/bugs/2026-12-23-waiting-phone-command-runs-in-the-left-browser.md).
    static func isLeaving(_ browser: BrowserViewController) -> Bool {
        browser === leaving || browser.isLeavingProfile
    }

    /// Over the scene while a profile is left, until the next one's browser is the window's root. The
    /// leave closes the picker first and the tabs last, and between them WebKit can take seconds to
    /// answer: a locked profile's page stood on the screen of whoever chose another card
    /// (docs/bugs/2026-12-23-locked-page-shows-during-a-switch.md). It has the colour of the picker and
    /// of the next start page, and takes neither focus nor the remote's presses.
    private static var cover: UIWindow?

    private static func claim(_ window: UIWindow) -> Bool {
        guard !isSwitching else { return false }
        isSwitching = true
        leaving = window.rootViewController as? BrowserViewController
        if leaving != nil, let scene = window.windowScene {
            cover = SceneCover.show(in: scene, identifier: "profiles.cover")
        }
        return true
    }

    private static func finish() {
        isSwitching = false
        leaving = nil
        cover?.isHidden = true
        cover = nil
        let ready = waiting
        waiting = []
        for continuation in ready { continuation.resume() }
    }

    private static var waiting: [CheckedContinuation<Void, Never>] = []

    /// Returns once no switch runs.
    static func settled() async {
        while isSwitching { await withCheckedContinuation { waiting.append($0) } }
    }

    /// Opens profile `id` in `window`, leaving the one open before (if any). `locked`: behind the
    /// locked picker, for a profile with a PIN nobody typed (`ProfileOpening`). Not `async` on
    /// purpose: the switch counts as running before this returns, not when a task first runs, since a
    /// phone's next command can already be queued behind the one that asked for it. The task ends
    /// with the switch; nil when another one runs, or when the profile is not there any more.
    @discardableResult
    static func start(_ id: String, in window: UIWindow, locked: Bool) -> Task<Void, Never>? {
        guard ProfileOpening.mayOpen(id, in: Profiles.shared.list) else {
            Diagnostics.log(.storage, "A profile did not open: it was deleted meanwhile")
            return nil
        }
        guard claim(window) else { return nil }
        return Task { await run(id, in: window, locked: locked) }
    }

    /// Whether `browser` is being left, or was, or its picker is up; the page from outside then waits
    /// for the next profile, as one that comes while the picker at launch is up does (`openWaiting`).
    static func keepsForNext(_ url: URL, resume: Bool, asApp: Bool, from browser: BrowserViewController) -> Bool {
        guard isLeaving(browser) || browser.isChoosingProfile else { return false }
        pendingTarget = url
        pendingResume = resume
        pendingAsApp = asApp
        Diagnostics.log(.storage, "A page from outside waits for the next profile")
        return true
    }

    /// What waited opens in `browser` once nobody is choosing a profile any more: the next one was
    /// open already, or the picker closed without another card. Asked on every frame, so every way
    /// that screen closes is covered.
    static func openWaiting(in browser: BrowserViewController) {
        guard !isSwitching, !ProfileLockState.isLocked, !browser.isChoosingProfile else { return }
        SiriRouter.profileDidOpen(browser)
        openPending(in: browser)
    }

    /// The page that waited for a profile opens in `browser`, once.
    static func openPending(in browser: BrowserViewController) {
        guard let target = pendingTarget else { return }
        let (resume, asApp) = (pendingResume, pendingAsApp)
        // Forgotten first: `open` may keep it again (`keepsForNext`).
        pendingTarget = nil
        pendingResume = false
        pendingAsApp = false
        browser.open(target, resume: resume, asApp: asApp)
    }

    private static func run(_ id: String, in window: UIWindow, locked: Bool) async {
        defer { finish() }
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
        guard let old = window.rootViewController as? BrowserViewController, claim(window) else { return nil }
        defer { finish() }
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
            openPending(in: browser)
        }
        // The probe's identifier store goes once WebKit's stores are up (a profile's store is
        // made as its first tab loads).
        Task {
            try? await Task.sleep(for: .seconds(10))
            await ProfileStorage.removeProbeIdentifierStore()
        }
    }
}
