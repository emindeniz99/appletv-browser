//
//  SiteSettingsModel.swift
//  Browser
//
//  One site's choices as This Site shows them, read from every store, and the writes that change
//  them. The This Site panel (`SiteSettingsForm`) and the phone remote's Page tab (`PhoneRemote`)
//  both go through it, so they read, dim and write the same way (docs/engine.md, This Site).
//
//  Over a private tab every choice works too: it starts from the site's saved choice, and a
//  change is kept in memory for private tabs only (`PrivateSession`), never written.
//

import BrowserCore
import Foundation

@MainActor
struct SiteSettingsModel {
    /// The site, as the per-site switches store it ("example.com").
    let site: String
    let url: URL
    /// The choices of a private tab: read through, and written to, `PrivateSession`.
    let isPrivate: Bool

    /// The site's own record (not its parent sites').
    var preferences: SitePreferences
    /// The zoom kept for exactly this host, or nil (Default).
    var zoom: Double?
    var blocks: Bool
    var answersBanners: Bool
    var removesParameters: Bool
    var hiddenCount: Int

    private var settings: BrowserSettings { .shared }

    init(site: String, url: URL, isPrivate: Bool) {
        self.site = site
        self.url = url
        self.isPrivate = isPrivate
        let settings = BrowserSettings.shared
        preferences = settings.sitePreferences(forSite: site, isPrivate: isPrivate)
        zoom = settings.siteZoom(for: url, isPrivate: isPrivate)
        blocks = !ContentBlocker.isBlockingOff(for: url, isPrivate: isPrivate)
        answersBanners = !CookieBanners.isOff(for: url, isPrivate: isPrivate)
        removesParameters = !TrackingParameterRemoval.isKept(for: url, isPrivate: isPrivate)
        hiddenCount = PageAddOns.rules(for: url, isPrivate: isPrivate).filter { $0.kind == .hide }.count
    }

    /// The page's site, when it has one This Site can hold choices for.
    init?(page url: URL?, isPrivate: Bool) {
        guard let url, let site = BlockingOffSites.site(of: url) else { return nil }
        self.init(site: site, url: url, isPrivate: isPrivate)
    }

    /// What Default means for this site: Settings, or a parent site's own choice.
    var inherited: SitePreferences { settings.sitePreferences(for: url, skipping: site, isPrivate: isPrivate) }

    /// The Pointer Mode Default gives: a parent site's choice, else the profile's.
    var pointerFallback: PointerMode { inherited.pointer ?? settings.pointerMode }

    /// The Pointer Mode the site's pages get.
    var pointer: PointerMode { preferences.pointer ?? pointerFallback }

    // MARK: What is dimmed

    /// The choices of the site's own record (Request As, Dark Pages, the reading choices, Pointer
    /// Mode, Autoplay, Pop-ups) and the page zoom: always, in a private tab too.
    var canChoose: Bool { true }
    var canBlock: Bool { ContentBlocker.isSupported && settings.blockAds }
    var canAnswerBanners: Bool { settings.cookieBanners.answers }
    var canTurnOffJavaScript: Bool { WebKitRuntime.canTurnOffJavaScript }
    /// Strict Security needs `securityRestrictionMode` (tvOS 26.4); the referrer needs
    /// `overrideReferrer` (tvOS 27). Without them the rows are dimmed.
    var canRestrictSecurity: Bool { WebKitRuntime.canRestrictSecurity }
    var canChooseReferrer: Bool { WebKitRuntime.canOverrideReferrer }
    var canClearData: Bool { WebKitRuntime.canClearSiteData }
    var canReset: Bool { true }

    // MARK: Writes

    /// Writes a field of the site's own record at once. Returns whether anything changed.
    @discardableResult
    mutating func set<Value: Equatable>(_ key: WritableKeyPath<SitePreferences, Value>, to value: Value) -> Bool {
        guard value != preferences[keyPath: key] else { return false }
        preferences[keyPath: key] = value
        settings.setSitePreferences(preferences, isPrivate: isPrivate)
        return true
    }

    /// The fields whose change only shows after a reload (the others apply to the open page).
    static func reloads(_ key: PartialKeyPath<SitePreferences>) -> Bool {
        key == \SitePreferences.javaScript || key == \SitePreferences.strict || key == \SitePreferences.referrer
            || key == \SitePreferences.likeIPhone
    }

    /// Blocking on this site. The page reloads to show it.
    @discardableResult
    mutating func setBlocks(_ on: Bool) -> Bool {
        guard on != blocks else { return false }
        blocks = on
        ContentBlocker.setBlocking(on, for: url, isPrivate: isPrivate)
        return true
    }

    @discardableResult
    mutating func setAnswersBanners(_ on: Bool) -> Bool {
        guard on != answersBanners else { return false }
        answersBanners = on
        CookieBanners.setAnswering(on, for: url, isPrivate: isPrivate)
        return true
    }

    @discardableResult
    mutating func setRemovesParameters(_ on: Bool) -> Bool {
        guard on != removesParameters else { return false }
        removesParameters = on
        TrackingParameterRemoval.setRemoving(on, for: url, isPrivate: isPrivate)
        return true
    }

    /// Show Hidden Elements Again.
    mutating func showHiddenElements() {
        PageAddOns.showHiddenElements(for: url, isPrivate: isPrivate)
        hiddenCount = 0
    }

    /// Clear Site Data: WebKit's records for the site, from the private store in a private tab.
    /// The Keychain copy of the cookies follows, so it cannot bring this site's back. Nil when
    /// this tvOS cannot clear one site's data.
    func clearData() async -> Int? {
        let removed = await WebsiteData.clear(site: site, isPrivate: isPrivate)
        if !isPrivate {
            CookieVault.scheduleBackup()
            // The site's remembered player speed goes with its data (`PlayerChoices`).
            settings.forgetPlayerSpeed(site: site)
        }
        return removed
    }

    /// Reset This Site: every choice that applies to the site goes (`WebsiteSettings.reset`); in
    /// a private tab only the private tabs' changes, so the site follows its saved choices again.
    mutating func reset() {
        if isPrivate {
            PrivateSession.choices.reset(site: site, saved: PageAddOns.siteRules)
            AdvancedBlocker.resetSite(url, isPrivate: true)
            NotificationCenter.default.post(name: .contentBlockerDidChange, object: nil)
            NotificationCenter.default.post(name: .addOnsDidChange, object: nil)
        } else {
            WebsiteSettings.reset(site: site)
        }
        self = SiteSettingsModel(site: site, url: url, isPrivate: isPrivate)
    }
}
