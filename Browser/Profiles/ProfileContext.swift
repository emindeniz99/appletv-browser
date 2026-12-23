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
    var store: BrowserStore { storage.store }
    lazy var library = LibraryStore(defaults: storage.defaults, store: store, isGuest: storage.isGuest)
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
    /// pages with what extensions kept in memory, and per-site lists.
    static func activate(_ id: String) {
        // Visit This Website Anyway's exceptions belong to the profile that granted them; first,
        // while its store still answers.
        CertificateSession.end()
        WebsiteData.releaseStores()
        ExtensionHost.endProfile()
        ExtensionRules.reset()
        UserscriptHost.endProfile()
        PrivateSession.end()
        PDFReaderSession.places = PDFPlaces()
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
        isActivated = true
        current.updateTopShelf()
        current.followHistoryLimit()
    }

    /// Remove History Items: the store takes the profile's choice now, which removes what is
    /// already past it, and again at once whenever it changes; the views showing history fetch
    /// again when it removes pages.
    private func followHistoryLimit() {
        let library = library
        store.onHistoryPruned = { [weak library] in library?.historyPruned() }
        settings.onHistoryLimitChange = { [weak self] in
            guard let self else { return }
            store.historyLimit = settings.historyLimit
        }
        store.historyLimit = settings.historyLimit
    }

    /// Whether `activate` has run; before it, the launch is still choosing the profile.
    private(set) static var isActivated = false

    /// The Top Shelf follows the active profile: its Continue Watching and favourites, or nothing
    /// for Guest and a profile with a PIN (`ShelfFavorites.mayShow`). Runs at every switch and when
    /// the active profile's PIN is set or removed.
    private func updateTopShelf() {
        if ShelfFavorites.mayShow(isGuest: isGuest, hasPIN: Profiles.shared.active?.hasPIN == true) {
            TopShelfPublisher.shared.start(library: library, store: store, settings: settings)
        } else {
            TopShelfPublisher.shared.clear()
        }
    }

    /// Profile `id` gained or lost its PIN (`Profiles.setHasPIN`). Before the launch has activated a
    /// profile, `activate` does this itself.
    static func pinChanged(for id: String) {
        guard isActivated, id == current.id else { return }
        current.updateTopShelf()
    }
}
