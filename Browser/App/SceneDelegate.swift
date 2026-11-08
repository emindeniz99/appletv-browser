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
        let window = UIWindow(windowScene: windowScene)
        self.window = window
        // A link that came with the launch waits for the profile (`ProfileSwitch.pendingTarget`).
        if let url = connectionOptions.urlContexts.first?.url {
            ProfileSwitch.pendingTarget = ShelfLink.target(of: url)
        }
        switch Profiles.shared.launchChoice() {
        case .open(let id):
            ProfileContext.activate(id)
            let browser = BrowserViewController()
            window.rootViewController = browser
            SiriRouter.browserDidLoad(browser)
            if let target = ProfileSwitch.pendingTarget {
                ProfileSwitch.pendingTarget = nil
                browser.open(target)
            }
        case .picker(let focus):
            window.rootViewController = ProfilePickerHost.atLaunch(focus: focus)
        }
        window.makeKeyAndVisible()
        // Siri's list of favourite names, after an install or update that changed none of them.
        BrowserShortcuts.updateAppShortcutParameters()
        // `-WBOpenURL <address>` opens a page at launch, for UI tests: XCUITest on tvOS has no
        // way to open a URL in the app.
        if let address = UserDefaults.standard.string(forKey: "WBOpenURL"), let url = URL(string: address) {
            if let browser { browser.open(url) } else { ProfileSwitch.pendingTarget = url }
        }
        // Userscripts' update check, once a day, a little after launch so it does not compete
        // with the first page.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            // Only once a profile is open: the picker may still be up.
            guard self?.browser != nil, !ProfileContext.current.isGuest,
                let count = await UserscriptLibrary.shared.checkForUpdatesIfDue(), count > 0
            else { return }
            self?.browser?.toast.show(String(localized: "Userscript updates: \(count). See Settings > Userscripts."))
        }
    }

    /// Top Shelf favourites open as `appletvbrowser://open?url=…`.
    func scene(_ scene: UIScene, openURLContexts urlContexts: Set<UIOpenURLContext>) {
        open(urlContexts)
    }

    /// The app switcher takes its snapshot after this; private content must not be in it.
    func sceneWillResignActive(_ scene: UIScene) {
        guard let windowScene = scene as? UIWindowScene else { return }
        browser?.coverIfPrivate(in: windowScene)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        browser?.removePrivacyCover()
    }

    var browser: BrowserViewController? { window?.rootViewController as? BrowserViewController }

    func sceneWillEnterForeground(_ scene: UIScene) {
        Diagnostics.runInFront(build: SettingsView.version)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        LibraryStore.shared.saveNow()
        (window?.rootViewController as? BrowserViewController)?.tabManager.saveSession()
        Diagnostics.runLeftFront()
    }

    /// Opens in the active profile; with the picker up (at launch, or locked), it waits for the
    /// profile chosen next, and never opens a profile with a PIN without it.
    private func open(_ contexts: Set<UIOpenURLContext>) {
        guard let url = contexts.first?.url, let target = ShelfLink.target(of: url) else { return }
        guard let browser = window?.rootViewController as? BrowserViewController, !ProfileLockState.isLocked
        else {
            ProfileSwitch.pendingTarget = target
            return
        }
        browser.open(target)
    }
}
