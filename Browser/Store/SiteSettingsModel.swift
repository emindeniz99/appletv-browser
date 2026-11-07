//
//  SiteSettingsModel.swift
//  Browser
//
//  One site's choices as This Site shows them, read from every store, and the writes that change
//  them. The This Site panel (`SiteSettingsForm`) and the phone remote's Page tab (`PhoneRemote`)
//  both go through it, so they read, dim and write the same way (docs/engine.md, This Site).
//

import BrowserCore
import Foundation

@MainActor
struct SiteSettingsModel {
    /// The site, as the per-site switches store it ("example.com").
    let site: String
    let url: URL
    /// A private tab writes nothing per site: its choices are dimmed.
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
        preferences = settings.sitePreferences.preferences(forSite: site)
        zoom = settings.siteZoom(for: url)
        blocks = !ContentBlocker.isBlockingOff(for: url)
        answersBanners = !CookieBanners.offSites.isOff(for: url)
        removesParameters = !TrackingParameterRemoval.keptSites.isOff(for: url)
        hiddenCount = PageAddOns.siteRules.rules(for: url).filter { $0.kind == .hide }.count
    }

    /// The page's site, when it has one This Site can hold choices for.
    init?(page url: URL?, isPrivate: Bool) {
        guard let url, let site = BlockingOffSites.site(of: url) else { return nil }
        self.init(site: site, url: url, isPrivate: isPrivate)
    }

    /// What Default means for this site: Settings, or a parent site's own choice.
    var inherited: SitePreferences { settings.sitePreferences.resolved(for: url, skipping: site) }

    // MARK: What is dimmed

    /// The choices of the site's own record (Request As, Dark Pages, the reading choices, Pointer
    /// Mode, Autoplay, Pop-ups) and the page zoom.
    var canChoose: Bool { !isPrivate }
    var canBlock: Bool { !isPrivate && ContentBlocker.isSupported && settings.blockAds }
    var canAnswerBanners: Bool { settings.answerCookieBanners }
    var canTurnOffJavaScript: Bool { !isPrivate && WebKitRuntime.canTurnOffJavaScript }
    /// Strict Security needs `securityRestrictionMode` (tvOS 26.4); the referrer needs
    /// `overrideReferrer` (tvOS 27). Without them the rows are dimmed.
    var canRestrictSecurity: Bool { !isPrivate && WebKitRuntime.canRestrictSecurity }
    var canChooseReferrer: Bool { !isPrivate && WebKitRuntime.canOverrideReferrer }
    var canClearData: Bool { WebKitRuntime.canClearSiteData }
    var canReset: Bool { !isPrivate }

    // MARK: Writes

    /// Writes a field of the site's own record at once. Returns whether anything changed.
    @discardableResult
    mutating func set<Value: Equatable>(_ key: WritableKeyPath<SitePreferences, Value>, to value: Value) -> Bool {
        guard value != preferences[keyPath: key] else { return false }
        preferences[keyPath: key] = value
        settings.setSitePreferences(preferences)
        return true
    }

    /// The fields whose change only shows after a reload (the others apply to the open page).
    static func reloads(_ key: PartialKeyPath<SitePreferences>) -> Bool {
        key == \SitePreferences.javaScript || key == \SitePreferences.strict || key == \SitePreferences.referrer
    }

    /// Blocking on this site. The page reloads to show it.
    @discardableResult
    mutating func setBlocks(_ on: Bool) -> Bool {
        guard on != blocks else { return false }
        blocks = on
        ContentBlocker.setBlocking(on, for: url)
        return true
    }

    @discardableResult
    mutating func setAnswersBanners(_ on: Bool) -> Bool {
        guard on != answersBanners else { return false }
        answersBanners = on
        CookieBanners.setAnswering(on, for: url)
        return true
    }

    @discardableResult
    mutating func setRemovesParameters(_ on: Bool) -> Bool {
        guard on != removesParameters else { return false }
        removesParameters = on
        TrackingParameterRemoval.setRemoving(on, for: url)
        return true
    }

    /// Show Hidden Elements Again.
    mutating func showHiddenElements() {
        for rule in PageAddOns.siteRules.rules(for: url) where rule.kind == .hide {
            PageAddOns.siteRules.remove(id: rule.id)
        }
        hiddenCount = 0
    }

    /// Clear Site Data: WebKit's records for the site, from the private store in a private tab.
    /// The Keychain copy of the cookies follows, so it cannot bring this site's back. Nil when
    /// this tvOS cannot clear one site's data.
    func clearData() async -> Int? {
        let removed = await WebsiteData.clear(site: site, isPrivate: isPrivate)
        if !isPrivate { CookieVault.scheduleBackup() }
        return removed
    }

    /// Reset This Site: every choice that applies to the site goes (`WebsiteSettings.reset`).
    mutating func reset() {
        WebsiteSettings.reset(site: site)
        self = SiteSettingsModel(site: site, url: url, isPrivate: isPrivate)
    }
}
