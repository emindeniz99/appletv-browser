//
//  PrivateSiteChoices.swift
//  BrowserCore
//
//  What private tabs choose per site: This Site's record, the page zoom, the three per-site
//  switches and hidden elements. Private tabs start from the site's saved choices, the ones
//  normal tabs keep in UserDefaults; reading those leaks nothing. A change made in a private
//  tab lands here instead, in memory: it wins over the saved choice in private tabs only, normal
//  tabs never see it, and it goes when the last private tab closes or the app quits.
//
//  Every read takes the saved value and `isPrivate`; a normal tab gets the saved value as it is.
//  The type is deliberately not Codable, so nothing in it can be written anywhere.
//

import Foundation

public struct PrivateSiteChoices: Equatable, Sendable {
    /// The per-site switches with a list of their own (`SiteList`).
    public enum Switch: Hashable, Sendable {
        case blocking, cookieBanners, trackingParameters
    }

    /// This Site's record per site, copied from the saved one when a private tab first changes it.
    private var records: [String: SitePreferences] = [:]
    /// The zoom per host; a nil zoom is Default, which also overrides a saved zoom.
    private var zooms: [String: Double?] = [:]
    /// Per switch, the sites a private tab turned the feature off (true) or on (false) for.
    private var switches: [Switch: [String: Bool]] = [:]
    /// Elements hidden from a private tab.
    private var hiddenElements: [SiteStyleRule] = []
    /// Saved hidden elements a private tab showed again.
    private var shownRules: Set<UUID> = []

    public init() {}

    /// Nothing chosen in a private tab.
    public var isEmpty: Bool { self == PrivateSiteChoices() }

    /// The last private tab closed: every choice goes.
    public mutating func end() {
        self = PrivateSiteChoices()
    }

    // MARK: This Site's record

    /// The record for exactly `site`, as This Site shows it.
    public func preferences(forSite site: String, saved: SitePreferenceList, isPrivate: Bool) -> SitePreferences {
        guard isPrivate, let record = records[site.lowercased()] else { return saved.preferences(forSite: site) }
        return record
    }

    /// What applies to the page at `url`, field by field from the most specific record, as
    /// `SitePreferenceList.resolved` works; in a private tab a site's private record stands in
    /// for its saved one.
    public func resolved(
        for url: URL?, skipping: String? = nil, saved: SitePreferenceList, isPrivate: Bool
    ) -> SitePreferences {
        saved.resolved(for: url, skipping: skipping, replacing: isPrivate ? records : [:])
    }

    /// A private tab's change to one site's record. The record holds every field, Default
    /// included, so a field set back to Default here overrides the saved choice too.
    public mutating func set(_ preferences: SitePreferences) {
        let record = preferences.normalized
        records[record.site] = record
    }

    // MARK: Zoom

    /// The zoom for exactly `host`; nil is Default.
    public func zoom(forHost host: String, saved: Double?, isPrivate: Bool) -> Double? {
        guard isPrivate, let choice = zooms[host.lowercased()] else { return saved }
        return choice
    }

    /// A private tab's zoom for `host`; nil is Default.
    public mutating func setZoom(_ zoom: Double?, forHost host: String) {
        zooms[host.lowercased()] = .some(zoom)
    }

    // MARK: Switches

    /// Whether `kind` is off for the page at `url`. In a private tab the private choice of the
    /// site, or of its nearest parent site with one, comes before the saved list.
    public func isOff<Kind>(_ kind: Switch, for url: URL?, saved: SiteList<Kind>, isPrivate: Bool) -> Bool {
        if isPrivate, let site = SiteList<Kind>.site(of: url),
            let choice = switches[kind]?.filter({ site == $0.key || site.hasSuffix("." + $0.key) })
                .max(by: { $0.key.count < $1.key.count })
        {
            return choice.value
        }
        return saved.isOff(for: url)
    }

    /// A private tab switches `kind` off (`off`) or back on for the site of `url`.
    public mutating func set(_ kind: Switch, off: Bool, for url: URL?) {
        guard let site = BlockingOffSites.site(of: url) else { return }
        switches[kind, default: [:]][site] = off
    }

    // MARK: Hidden elements and site CSS

    /// The site rules for the page at `url`: in a private tab, the elements hidden there, then
    /// the saved rules it has not shown again.
    public func rules(for url: URL?, saved: SiteStyleRules, isPrivate: Bool) -> [SiteStyleRule] {
        guard isPrivate else { return saved.rules(for: url) }
        return hiddenElements.filter { $0.applies(to: url) }
            + saved.rules(for: url).filter { !shownRules.contains($0.id) }
    }

    /// Every site's rules, as `rules(for:saved:isPrivate:)` gives each page its own: in a private
    /// tab, the elements hidden there, then the saved rules it has not shown again.
    public func allRules(saved: SiteStyleRules, isPrivate: Bool) -> [SiteStyleRule] {
        guard isPrivate else { return saved.rules }
        return hiddenElements + saved.rules.filter { !shownRules.contains($0.id) }
    }

    /// Hide an Element in a private tab, checked as a saved rule is.
    public mutating func hide(_ rule: SiteStyleRule) -> SiteStyleRules.AddResult {
        var list = SiteStyleRules(rules: hiddenElements)
        let result = list.add(rule)
        hiddenElements = list.rules
        return result
    }

    /// Show Hidden Elements Again in a private tab: the page's hidden elements show in private
    /// tabs, and the saved ones stay hidden in normal tabs.
    public mutating func showHiddenElements(for url: URL?, saved: SiteStyleRules) {
        hiddenElements.removeAll { $0.kind == .hide && $0.applies(to: url) }
        for rule in saved.rules(for: url) where rule.kind == .hide { shownRules.insert(rule.id) }
    }

    // MARK: Reset

    /// Reset This Site in a private tab: the private choices that apply to `site` go, its parent
    /// sites' included (as a normal Reset does), so private tabs follow the saved choices again.
    /// The zoom goes for exactly the site's host, as per-site zoom is kept.
    public mutating func reset(site: String, saved: SiteStyleRules) {
        let site = site.lowercased()
        let covers = { (key: String) in site == key || site.hasSuffix("." + key) }
        records = records.filter { !covers($0.key) }
        zooms[site] = nil
        for kind in switches.keys { switches[kind] = switches[kind]?.filter { !covers($0.key) } }
        hiddenElements.removeAll { covers($0.site) }
        for rule in saved.rules where covers(rule.site) { shownRules.remove(rule.id) }
    }
}
