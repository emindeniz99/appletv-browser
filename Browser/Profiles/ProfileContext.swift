//
//  ProfileContext.swift
//  Browser
//
//  The active profile's objects: its settings, bookmarks, store, userscripts and extensions, all
//  made from its `ProfileStorage`. The `.shared` of each of these classes is the active
//  context's, so feature code reads the active profile without knowing profiles exist. Leaving a
//  profile replaces the whole context (and the browser's root view controller), the same path a
//  launch takes, rather than every screen being told (docs/design/profiles.md, Switching).
//

import BrowserCore
import BrowserStore
import Foundation

@MainActor
final class ProfileContext {
    /// The default profile's until `activate` runs, which happens before the first window.
    private(set) static var current = ProfileContext(storage: ProfileStorage.current)

    let storage: ProfileStorage

    private init(storage: ProfileStorage) {
        self.storage = storage
    }

    // Made when first used, as the `static let shared` objects were before profiles.
    lazy var settings = BrowserSettings(defaults: storage.defaults)
    lazy var store = BrowserStore.opened(for: storage)
    lazy var library = LibraryStore(defaults: storage.defaults, store: store)
    lazy var userscripts: UserscriptLibrary = {
        storage.restoreAddOns()
        return UserscriptLibrary(defaults: storage.defaults, folder: storage.userscriptsFolder)
    }()
    lazy var extensions: ExtensionLibrary = {
        storage.restoreAddOns()
        return ExtensionLibrary(defaults: storage.defaults, folder: storage.extensionsFolder)
    }()

    /// Another profile's places, for a copy from the phone to read or write while that profile is
    /// not open (`PhoneProfiles`); never activated, and gone with the copy.
    static func detached(_ id: String) -> ProfileContext { ProfileContext(storage: ProfileStorage(id: id)) }

    var id: String { storage.id }
    var isGuest: Bool { storage.isGuest }

    /// Makes profile `id` the active one. The caller has already closed the old profile's web
    /// views and saved what it keeps (`BrowserViewController.leaveProfile`); everything held in
    /// memory for the old profile goes here: its stores, private session, extension background
    /// pages and per-site lists.
    static func activate(_ id: String) {
        WebsiteData.releaseStores()
        ExtensionHost.stopAllBackgrounds()
        ExtensionRules.reset()
        UserscriptHost.endProfile()
        PrivateSession.end()
        let storage = ProfileStorage(id: id)
        ProfileStorage.activate(storage)
        current = ProfileContext(storage: storage)
        ContentBlocker.reloadForProfile()
        CookieBanners.reloadForProfile()
        TrackingParameterRemoval.reloadForProfile()
        AdvancedBlocker.reloadForProfile()
        PageAddOns.reloadForProfile()
        ContentBlocker.isEnabled = current.settings.blockAds
        BlocklistLibrary.shared.reloadForProfile()
        Profiles.shared.didActivate(id)
        ExtensionHost.startBackgroundsAfterLaunch()
        if storage.isGuest || Profiles.shared.active?.hasPIN == true {
            TopShelfPublisher.shared.stop()
        } else {
            TopShelfPublisher.shared.start(library: current.library)
        }
    }
}
