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
        settings.setZoom(nil, for: url, isPrivate: false)
        if ContentBlocker.isBlockingOff(for: url, isPrivate: false) {
            ContentBlocker.setBlocking(true, for: url, isPrivate: false)
        }
        if CookieBanners.offSites.isOff(for: url) { CookieBanners.setAnswering(true, for: url, isPrivate: false) }
        if TrackingParameterRemoval.keptSites.isOff(for: url) {
            TrackingParameterRemoval.setRemoving(true, for: url, isPrivate: false)
        }
        for rule in PageAddOns.siteRules.rules(for: url) { PageAddOns.siteRules.remove(id: rule.id) }
        AdvancedBlocker.resetSite(url, isPrivate: false)
    }

    // MARK: On the phone (PhoneLibrary)

    /// What one site has set, for the phone's Library: each kind of `items()` with the value of
    /// the site's own record (`WebsiteSettingsIndex.Kind.value(in:)`), or for per-site zoom the
    /// percentage (zoom is kept by host without "www.", as the index names the site); the per-site
    /// switches and the site rules have no value: being listed says it all.
    static func values(of item: WebsiteSettingsIndex.Item) -> [(kind: WebsiteSettingsIndex.Kind, value: String?)] {
        let settings = BrowserSettings.shared
        let record = settings.sitePreferences.preferences(forSite: item.site)
        return item.kinds.map { kind in
            kind == .zoom
                ? (kind, settings.siteZooms.zoom(for: item.site).map { String(Int(($0 * 100).rounded())) })
                : (kind, kind.value(in: record))
        }
    }

    /// One setting of `site` back to Default, as Reset This Site resets it: the site's own record
    /// loses that field, per-site zoom forgets the host, a per-site switch goes back on for the
    /// site (and its parent sites, as This Site's switch does), the site rules go.
    static func reset(site: String, kind: WebsiteSettingsIndex.Kind) {
        guard let url = WebsiteSettingsIndex.url(forSite: site) else { return }
        let settings = BrowserSettings.shared
        switch kind {
        case .zoom:
            settings.setZoom(nil, for: url, isPrivate: false)
        case .blockingOff:
            if ContentBlocker.isBlockingOff(for: url, isPrivate: false) {
                ContentBlocker.setBlocking(true, for: url, isPrivate: false)
            }
        case .bannersOff:
            if CookieBanners.offSites.isOff(for: url) { CookieBanners.setAnswering(true, for: url, isPrivate: false) }
        case .parametersKept:
            if TrackingParameterRemoval.keptSites.isOff(for: url) {
                TrackingParameterRemoval.setRemoving(true, for: url, isPrivate: false)
            }
        case .siteRules:
            for rule in PageAddOns.siteRules.rules(for: url) { PageAddOns.siteRules.remove(id: rule.id) }
        default:
            let record = settings.sitePreferences.preferences(forSite: site)
            if let cleared = kind.cleared(in: record) { settings.setSitePreferences(cleared, isPrivate: false) }
        }
    }

    /// Changes whenever any per-site list does, at the cost of one pass over them: the phone's
    /// Websites page asks again when it changes (`LibraryRevisions.websites`).
    static func fingerprint() -> Int {
        let settings = BrowserSettings.shared
        var hasher = Hasher()
        hasher.combine(settings.sitePreferences.entries)
        for entry in settings.siteZooms.entries {
            hasher.combine(entry.host)
            hasher.combine(entry.zoom)
        }
        hasher.combine(ContentBlocker.offSites.hosts)
        hasher.combine(CookieBanners.offSites.hosts)
        hasher.combine(TrackingParameterRemoval.keptSites.hosts)
        hasher.combine(PageAddOns.siteRules.rules.map(\.site))
        return hasher.finalize() & 0x7FFF_FFFF
    }
}
