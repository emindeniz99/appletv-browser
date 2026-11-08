//
//  WebsiteSettings.swift
//  Browser
//
//  Every per-site choice, wherever it is kept: This Site's own record (`SitePreferenceList`),
//  per-site zoom, the sites with blocking, cookie banners or tracking-parameter removal off, and
//  the site CSS and hidden elements. Settings > Website Settings lists them; Reset This Site
//  forgets them all for one site.
//

import BrowserCore
import Foundation

@MainActor
enum WebsiteSettings {
    /// One item per site that has any choice of its own, sorted by name.
    static func items() -> [WebsiteSettingsIndex.Item] {
        let settings = BrowserSettings.shared
        return WebsiteSettingsIndex.items(
            preferences: settings.sitePreferences, zooms: settings.siteZooms.entries.map(\.host),
            blockingOff: ContentBlocker.offSites.hosts, bannersOff: CookieBanners.offSites.hosts,
            parametersKept: TrackingParameterRemoval.keptSites.hosts,
            siteRules: PageAddOns.siteRules.rules.map(\.site))
    }

    /// Reset This Site: every choice that applies to `site` goes, its parent sites' included,
    /// as turning one of the per-site switches back on does, so the site then follows Settings
    /// everywhere. Per-site zoom is kept for exactly one host, so only that one goes. Normal
    /// tabs' choices only: a private tab's Reset clears `PrivateSession` instead.
    static func reset(site: String) {
        guard let url = WebsiteSettingsIndex.url(forSite: site) else { return }
        let settings = BrowserSettings.shared
        settings.removeSitePreferences(covering: site)
        settings.setZoom(settings.defaultZoom, for: url, isPrivate: false)
        if ContentBlocker.isBlockingOff(for: url, isPrivate: false) {
            ContentBlocker.setBlocking(true, for: url, isPrivate: false)
        }
        if CookieBanners.offSites.isOff(for: url) { CookieBanners.setAnswering(true, for: url, isPrivate: false) }
        if TrackingParameterRemoval.keptSites.isOff(for: url) {
            TrackingParameterRemoval.setRemoving(true, for: url, isPrivate: false)
        }
        for rule in PageAddOns.siteRules.rules(for: url) { PageAddOns.siteRules.remove(id: rule.id) }
    }
}
