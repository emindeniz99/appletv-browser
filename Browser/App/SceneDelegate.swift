//
//  SceneDelegate.swift
//  Browser
//

import BrowserCore
import UIKit

/// tvOS 26+ SDK builds must use the UIScene life cycle or they exit at launch.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(
        _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        // Before the first hosting view: Tap to Click activates SwiftUI's controls through their
        // accessibility elements (`TapToClickInput`).
        if TapToClickInput.isOnInAnyProfile { AgentInspector.startAccessibility() }
        let window = UIWindow(windowScene: windowScene)
        self.window = window
        Theme.applyAppearance(to: window)
        // A link that came with the launch waits for the profile (`ProfileSwitch.pendingTarget`).
        if let url = connectionOptions.urlContexts.first?.url {
            ProfileSwitch.pendingTarget = ShelfLink.target(of: url, engine: BrowserSettings.shared.searchEngine)
            ProfileSwitch.pendingResume = ShelfLink.resumes(url)
            ProfileSwitch.pendingAsApp = ShelfLink.opensAsApp(url)
        }
        // The iCloud copy's observers, before the first profile opens and takes iCloud's changes.
        ICloudService.shared.start()
        switch Profiles.shared.launchChoice() {
        case .open(let id):
            // Only a profile without a PIN, one unlocked a moment ago, or the one a test launch names
            // (`ProfileLaunch`).
            if id == TestMode.profile { ProfilePIN.openedByArgument = id }
            ProfileSwitch.show(id, in: window, locked: false)
        case .picker(let focus):
            window.rootViewController = ProfilePickerHost.atLaunch(focus: focus)
        }
        window.makeKeyAndVisible()
        PressLog.start(in: window)
        SlowSelect.start(in: window)
        TapToClickInput.start(in: window)
        RemoteVisualizerWindow.start(in: window)
        // The update check, once the window shows: its notice waits for the browser.
        UpdateChecker.shared.start()
        // Siri's list of favourite names, after an install or update that changed none of them.
        BrowserShortcuts.updateAppShortcutParameters()
        // `-WBOpenURL <address>` opens a page at launch, for UI tests: XCUITest on tvOS has no
        // way to open a URL in the app.
        if let url = TestMode.openURL {
            if let browser { browser.open(url) } else { ProfileSwitch.pendingTarget = url }
        }
        if TestMode.tabs > 0, let tabs = browser?.tabManager {
            let side: TabSide = TestMode.privateTabs ? .private : .normal
            while tabs.tabs(on: side).count < TestMode.tabs {
                let count = tabs.tabs(on: side).count
                guard let pages = TestMode.tabPages else {
                    tabs.newTab(isPrivate: side == .private)
                    continue
                }
                // The last one, current, stays a start page: a page there would load.
                let last = count + 1 == TestMode.tabs
                let tab = tabs.newTab(
                    url: last ? nil : URL(string: "https://site\(count).example/"), select: last,
                    isPrivate: side == .private)
                if pages == "pictures", !last { tab.snapshot = Self.testPicture(count) }
            }
        }
        // `-WBTestBookmarks <n>`: each is put first, so adding the last first leaves 1 to n in order.
        if TestMode.bookmarks > 0, browser != nil {
            for index in stride(from: TestMode.bookmarks, through: 1, by: -1) {
                guard let url = URL(string: "https://bookmark\(index).example/") else { continue }
                _ = LibraryStore.shared.addBookmark(title: "Bookmark \(index)", url: url)
            }
        }
        // `-WBTestWebApp <address>`: a favourite marked Open as App, first; with
        // `-WBTestLaunchWebApp YES` On Launch opens it from the next launch on.
        if let url = TestMode.webApp, browser != nil {
            let library = LibraryStore.shared
            if !library.favorites.contains(where: { $0.url.normalizedForComparison == url.normalizedForComparison }) {
                _ = library.addFavorite(title: "Test App", url: url)
            }
            if let favorite = library.favorites.first(where: {
                $0.url.normalizedForComparison == url.normalizedForComparison
            }) {
                library.setOpensAsApp(true, for: favorite.id)
                if TestMode.launchWebApp { BrowserSettings.shared.onLaunch = .app(favorite.id) }
            }
        }
        // `-WBTestHistory YES`: a visit in each History group, the oldest first, since the visit
        // recorded last is the newest whatever its date.
        if TestMode.history, browser != nil {
            for (index, days) in [0, 1, 3, 6, 30, 200].enumerated().reversed() {
                guard let url = URL(string: "https://visit\(index + 1).example/") else { continue }
                LibraryStore.shared.recordVisit(
                    title: "Visit \(index + 1)", url: url, at: Date().addingTimeInterval(-Double(days) * 86_400))
            }
        }
        // Userscripts' update check, once a day, a little after launch so it does not compete
        // with the first page.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            // Only once a profile is open: the picker may still be up.
            guard self?.browser != nil, !ProfileContext.current.isGuest,
                let count = await UserscriptLibrary.shared.checkForUpdatesIfDue(), count > 0
            else { return }
            self?.browser?.toast.show(
                String(localized: "Userscript updates: \(count). See Settings > General > Userscripts."))
        }
    }

    /// A 640 × 360 page picture in its own colour, as `-WBTestTabPages pictures` gives a test tab.
    private static func testPicture(_ number: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 640, height: 360), format: format).image { context in
            UIColor(hue: CGFloat(number % 12) / 12, saturation: 0.6, brightness: 0.7, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
        }
    }

    /// Top Shelf favourites open as `appletvbrowser://open?url=…`; launchers and other apps also
    /// send `appletvbrowser://search?q=…` (`ShelfLink`).
    func scene(_ scene: UIScene, openURLContexts urlContexts: Set<UIOpenURLContext>) {
        open(urlContexts)
    }

    /// The app switcher takes its snapshot after this; private content must not be in it.
    func sceneWillResignActive(_ scene: UIScene) {
        guard let windowScene = scene as? UIWindowScene else { return }
        browser?.coverIfPrivate(in: windowScene)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // A profile that locked again has the picker over its pages by now (`lockIfAwayLong`).
        browser?.removePrivacyCover()
        guard wasAway else { return }
        wasAway = false
        if let id = TestMode.iCloudDelete { ICloudService.shared.testDelete(id == "YES" ? nil : id) }
        if TestMode.slowSwitch == nil, let link = TestMode.switchLink { browser?.open(link) }
        if let command = TestMode.siriOnReturn {
            Task {
                try? await Task.sleep(for: .seconds(1))
                SiriRouter.run(command)
            }
        }
    }

    var browser: BrowserViewController? { window?.rootViewController as? BrowserViewController }

    /// The app's one window, whatever its root (the browser, or the picker at launch).
    static var window: UIWindow? {
        UIApplication.shared.connectedScenes.lazy.compactMap { ($0.delegate as? SceneDelegate)?.window }.first
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        if let window { Theme.applyAppearance(to: window) }
        Diagnostics.runInFront(build: SettingsView.version)
        lockIfAwayLong()
        ICloudService.shared.cameToFront()
        // After the lock decision: a profile that locked has the picker up, and the notice waits.
        UpdateChecker.shared.cameToFront()
    }

    /// When the app went to the background, on the wall clock, the continuous clock and the
    /// uptime (`UnlockStamp`); the last two part while the TV sleeps (`ProfileLock`).
    private var leftFront: UnlockStamp?

    /// A profile with a PIN locks again after Lock After away, or after the TV slept whatever Lock
    /// After and Ask at Launch say: the picker comes up over its pages, its own card focused,
    /// before the privacy cover goes.
    private func lockIfAwayLong() {
        guard let leftFront, let browser, let profile = Profiles.shared.active, !ProfileLockState.isLocked else {
            return
        }
        self.leftFront = nil
        var now = UnlockStamp.now()
        // `-WBTestSleepSeconds`: as if the TV slept that long while the app was away.
        if let asleep = TestMode.sleepSeconds { now.running += asleep }
        let awayWall = now.wall.timeIntervalSince(leftFront.wall)
        let locks =
            ProfileLock.locksOnReturn(
                hasPIN: profile.hasPIN, lockAfter: Profiles.shared.lockAfter, left: leftFront, now: now,
                scale: TestMode.timeScale)
            || (profile.hasPIN && TestMode.profileLockSeconds.map { awayWall >= $0 } == true)
        guard locks else { return }
        // The phones' sessions lock with the TV.
        PhoneRemote.shared.updateSessionLocks(relock: true)
        ProfileLockState.isLocked = true
        // A kill while locked must not open it at the next launch.
        ProfilePIN.clearUnlocked(profile.id)
        let slept = ProfileLock.slept(from: leftFront, to: now) ? " (slept)" : ""
        Diagnostics.log(
            .storage, "Profile \(Profiles.shared.number(of: profile.id)) locked after \(Int(awayWall)) s away\(slept)")
        // Silent before anything is dismissed: a screen that closes lifts its suspension of the page.
        browser.profileDidLock()
        // A video in Picture in Picture ends with the lock: whoever unlocked the profile may have
        // left (`NativePlayerSession.Event.profileLocked`). A full-screen one ends as it is dismissed.
        if browser.presentedViewController != nil {
            browser.dismiss(animated: false) {
                browser.nativePlayer?.handle(.profileLocked)
                browser.presentProfilePicker(.locked(active: profile.id), animated: false)
            }
        } else {
            browser.nativePlayer?.handle(.profileLocked)
            browser.presentProfilePicker(.locked(active: profile.id), animated: false)
        }
    }

    /// The app went to the background since it last became active (`-WBTestSiriOnReturn`,
    /// `-WBTestICloudDelete`).
    private var wasAway = false

    func sceneDidEnterBackground(_ scene: UIScene) {
        wasAway = true
        if let window { Theme.holdAppearance(of: window) }
        leftFront = UnlockStamp.now()
        // tvOS may end the app from here: the moment it left, unlocked, is what Lock After counts
        // from at the next launch (`ProfileRelaunch`).
        if let profile = Profiles.shared.active, profile.hasPIN, !ProfileLockState.isLocked {
            ProfilePIN.markUnlocked(profile.id)
        }
        LibraryStore.shared.saveNow()
        (window?.rootViewController as? BrowserViewController)?.tabManager.saveSession()
        Diagnostics.runLeftFront()
        // Settings' Quit Now: the process ends once this is saved.
        QuitToApply.didEnterBackground()
    }

    /// Opens in the active profile; with the picker up (at launch, or locked), it waits for the
    /// profile chosen next, and never opens a profile with a PIN without it. A search uses the search
    /// engine of the profile in front when the link comes, as Siri's does.
    private func open(_ contexts: Set<UIOpenURLContext>) {
        guard let url = contexts.first?.url,
            let target = ShelfLink.target(of: url, engine: BrowserSettings.shared.searchEngine)
        else { return }
        guard let browser = window?.rootViewController as? BrowserViewController, !ProfileLockState.isLocked
        else {
            ProfileSwitch.pendingTarget = target
            ProfileSwitch.pendingResume = ShelfLink.resumes(url)
            ProfileSwitch.pendingAsApp = ShelfLink.opensAsApp(url)
            return
        }
        browser.open(target, resume: ShelfLink.resumes(url), asApp: ShelfLink.opensAsApp(url))
    }
}
