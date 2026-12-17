//
//  SitePreferences.swift
//  BrowserCore
//
//  What the user chose for one site in This Site, beyond the switches that keep lists of their
//  own (blocking, cookie banners, tracking parameters, zoom, hidden elements): the agent to
//  request as, Dark Pages, the reading choices (`ReadingOptions`), the pointer mode a page opens
//  in, autoplay, pop-ups, JavaScript, Strict Security, the referrer, what media does on a tab
//  switch, which player a full-screen request opens, whether a started video opens the native
//  player, Let Clicks Through and Automatic Redirects.
//  Every field left nil follows Settings. A site is a host without "www." and covers its
//  subdomains, as the per-site switches do; a subdomain's own choice wins over its site's.
//  Kept in UserDefaults within their share of the defaults budget, most recently changed first.
//

import Foundation

/// Pointer Mode: how the remote works on a page. The profile has one (Settings > Siri Remote >
/// Pointer Mode, `settings.pointerMode`), and a site may have its own, chosen in the page menu
/// (owner, 2026-11-13); a site with none follows the profile's. Before 2026-11-16 the profile's
/// was Touch Surface (`settings.touchSurface`: `links`, `movePointer`, `clicksOnly`) and the
/// pointer was stored as "cursor"; `StoreStep.pointerModeRenamed` moved both.
public enum PointerMode: String, Codable, CaseIterable, Sendable {
    /// Smart focus: the arrows and swipes move a highlight between links, buttons and fields.
    case smartFocus
    /// The pointer moves with the thumb.
    case pointer
    /// The pointer shows, the surface only clicks and the arrows move it.
    case clicksOnly
    /// Keyboard mode (C7, `PageKey`): the arrows and swipes reach the page as arrow keys and Select
    /// as Enter, for a site with its own TV or keyboard layout. A site's choice only: the profile's
    /// Pointer Mode offers the other three (`profileChoices`).
    case keys

    /// The choices of the profile's Pointer Mode (Settings > Siri Remote). Keyboard mode suits only a
    /// site built for keys, so it is offered per site (This Site, the page menu) and nowhere else.
    public static let profileChoices: [PointerMode] = [.smartFocus, .pointer, .clicksOnly]
}

/// Pop-ups on one site, instead of the browser's rule (a window only right after a click).
public enum SitePopups: String, Codable, CaseIterable, Sendable {
    /// No window opens, not even after a click: for sites that open an ad on every click.
    case block
    /// Every window opens, click or not.
    case allow
}

/// The `Referer` of every load in the site's pages, the request for the page itself included
/// (`WKWebpagePreferences.overrideReferrer`, tvOS 27). Nil, the default, is WebKit's own policy:
/// the full address within the origin and the origin alone across origins. It changes the header
/// only: `document.referrer` still reads what WebKit's policy gives.
public enum SiteReferrer: String, Codable, CaseIterable, Sendable {
    /// The page's origin only (`https://example.com/`), to every host.
    case origin
    /// No referrer at all.
    case omitted = "none"

    /// The override for a page at `url`: its origin for `.origin`, an empty string for
    /// `.omitted` (WebKit then sends an empty `Referer`, measured in the simulator; there is no
    /// way to leave the header out). Nil for a page without a web origin, which keeps WebKit's
    /// own policy.
    public func header(for url: URL?) -> String? {
        switch self {
        case .omitted: return ""
        case .origin: return url?.webOrigin.map { $0.absoluteString + "/" }
        }
    }
}

/// One site's choices. The short coding keys keep a record at about 30 bytes, so 200 sites fit
/// their share; nil fields are not written.
public struct SitePreferences: Codable, Equatable, Hashable, Sendable {
    /// The site, lowercased: a host without "www.".
    public var site: String
    /// The agent to request as; nil follows Settings and the built-in exceptions.
    public var requestAs: UserAgentMode?
    /// Dark Pages: Off, On or Automatic; nil follows Settings.
    public var dark: DarkPages?
    /// Pointer Mode: how the remote works on the site's pages; nil follows the profile's.
    public var pointer: PointerMode?
    /// False blocks media that starts without a click; nil allows it, as the browser always has.
    public var autoplay: Bool?
    /// Nil follows the browser's rule.
    public var popups: SitePopups?
    /// False turns the page's own JavaScript off; nil leaves it on.
    public var javaScript: Bool?
    /// Reading: Minimum Font Size in CSS pixels (0 is Off); nil follows Settings.
    public var minimumFontSize: Int?
    /// Reading: Text Size in percent; nil follows Settings.
    public var textSize: Int?
    /// Reading: Bolder Text on or off; nil follows Settings.
    public var boldText: Bool?
    /// Reading: Hide Sticky Bars on or off; nil follows Settings.
    public var hideStickyBars: Bool?
    /// True loads the site's pages with WebKit's strictest security restrictions (Strict
    /// Security); nil leaves them as WebKit sets them.
    public var strict: Bool?
    /// What the site's pages send as their referrer; nil is WebKit's own policy.
    public var referrer: SiteReferrer?
    /// What the site's media does when another tab is shown; nil follows Settings.
    public var tabSwitch: TabSwitchMedia?
    /// What the site's own full-screen request opens; nil follows Settings.
    public var fullScreen: FullScreenPlayer?
    /// Whether a video the viewer starts opens in the native player; nil follows Settings.
    public var videoStart: VideoStart?
    /// Full Screen Like an iPhone (docs/engine.md, Video): pages are told only a video goes full
    /// screen, as iPhone Safari tells them; nil follows Settings.
    public var likeIPhone: Bool?
    /// Let Clicks Through (`ClickCatchers`) on or off; nil follows Settings.
    public var clickThrough: Bool?
    /// Automatic Redirects (`RedirectGuard`): Block or Allow; nil follows Settings.
    public var redirects: SiteRedirects?
    /// Use Reader Automatically: true opens the site's articles in Reader by themselves; nil is Off,
    /// as in Safari, and there is no Settings-wide value to follow.
    public var reader: Bool?
    /// Third-Party Requests (C26): Block, or Block with the video sites preset; nil allows them.
    public var thirdParty: ThirdPartyMode?
    /// The hosts the site's pages may still load from while Third-Party Requests blocks; nil is
    /// none. Kept when the mode goes back to Default, so turning it on again finds them.
    public var allowedHosts: [String]?

    public init(
        site: String, requestAs: UserAgentMode? = nil, dark: DarkPages? = nil, pointer: PointerMode? = nil,
        autoplay: Bool? = nil, popups: SitePopups? = nil, javaScript: Bool? = nil, minimumFontSize: Int? = nil,
        textSize: Int? = nil, boldText: Bool? = nil, hideStickyBars: Bool? = nil, strict: Bool? = nil,
        referrer: SiteReferrer? = nil, tabSwitch: TabSwitchMedia? = nil, fullScreen: FullScreenPlayer? = nil,
        videoStart: VideoStart? = nil, clickThrough: Bool? = nil, redirects: SiteRedirects? = nil,
        reader: Bool? = nil, likeIPhone: Bool? = nil, thirdParty: ThirdPartyMode? = nil, allowedHosts: [String]? = nil
    ) {
        self.site = site.lowercased()
        self.requestAs = requestAs
        self.dark = dark
        self.pointer = pointer
        self.autoplay = autoplay
        self.popups = popups
        self.javaScript = javaScript
        self.minimumFontSize = minimumFontSize
        self.textSize = textSize
        self.boldText = boldText
        self.hideStickyBars = hideStickyBars
        self.strict = strict
        self.referrer = referrer
        self.tabSwitch = tabSwitch
        self.fullScreen = fullScreen
        self.videoStart = videoStart
        self.clickThrough = clickThrough
        self.redirects = redirects
        self.reader = reader
        self.likeIPhone = likeIPhone
        self.thirdParty = thirdParty
        self.allowedHosts = allowedHosts
    }

    private enum CodingKeys: String, CodingKey {
        case site = "s"
        case requestAs = "u"
        case dark = "d"
        case pointer = "p"
        case autoplay = "a"
        case popups = "w"
        case javaScript = "j"
        case minimumFontSize = "f"
        case textSize = "t"
        case boldText = "b"
        case hideStickyBars = "h"
        case strict = "x"
        case referrer = "r"
        case tabSwitch = "m"
        case fullScreen = "v"
        case videoStart = "n"
        case clickThrough = "c"
        case redirects = "e"
        case reader = "rd"
        case likeIPhone = "i"
        case thirdParty = "tp"
        case allowedHosts = "ah"
    }

    /// Reads a stored record. A choice whose value this version does not know (a Pointer Mode
    /// stored as "scroll" or "cursor" by an older build, or a value a later version adds) reads as Default
    /// for that field alone: one unknown value would otherwise fail the whole list, and every
    /// site would lose its choices. The site and the other fields read as stored. Dark Pages
    /// stored as a switch (before Automatic, 2026-11-15) reads as On or Off.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(site: try c.decode(String.self, forKey: .site))
        requestAs = Self.choice(c, .requestAs)
        if let on = try? c.decodeIfPresent(Bool.self, forKey: .dark) {
            dark = DarkPages(on)
        } else {
            dark = Self.choice(c, .dark)
        }
        pointer = Self.choice(c, .pointer)
        autoplay = try c.decodeIfPresent(Bool.self, forKey: .autoplay)
        popups = Self.choice(c, .popups)
        javaScript = try c.decodeIfPresent(Bool.self, forKey: .javaScript)
        minimumFontSize = try c.decodeIfPresent(Int.self, forKey: .minimumFontSize)
        textSize = try c.decodeIfPresent(Int.self, forKey: .textSize)
        boldText = try c.decodeIfPresent(Bool.self, forKey: .boldText)
        hideStickyBars = try c.decodeIfPresent(Bool.self, forKey: .hideStickyBars)
        strict = try c.decodeIfPresent(Bool.self, forKey: .strict)
        referrer = Self.choice(c, .referrer)
        tabSwitch = Self.choice(c, .tabSwitch)
        fullScreen = Self.choice(c, .fullScreen)
        videoStart = Self.choice(c, .videoStart)
        clickThrough = try c.decodeIfPresent(Bool.self, forKey: .clickThrough)
        redirects = Self.choice(c, .redirects)
        reader = try c.decodeIfPresent(Bool.self, forKey: .reader)
        likeIPhone = try c.decodeIfPresent(Bool.self, forKey: .likeIPhone)
        thirdParty = Self.choice(c, .thirdParty)
        allowedHosts = (try? c.decodeIfPresent([String].self, forKey: .allowedHosts)) ?? nil
    }

    /// One of the record's named choices, or nil (Default) when it is missing or not one this
    /// version knows.
    private static func choice<Value: RawRepresentable>(
        _ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys
    ) -> Value? where Value.RawValue == String {
        (try? container.decodeIfPresent(String.self, forKey: key)).flatMap { $0.flatMap(Value.init(rawValue:)) }
    }

    /// The same record with the values that are the default anyway dropped: autoplay allowed and
    /// JavaScript on are what nil means, so storing them would only take room.
    public var normalized: SitePreferences {
        var copy = self
        if copy.autoplay == true { copy.autoplay = nil }
        if copy.javaScript == true { copy.javaScript = nil }
        if copy.strict == false { copy.strict = nil }
        if copy.allowedHosts?.isEmpty == true { copy.allowedHosts = nil }
        return copy
    }

    /// Nothing differs from Settings.
    public var isEmpty: Bool {
        let copy = normalized
        return copy.requestAs == nil && copy.dark == nil && copy.pointer == nil && copy.autoplay == nil
            && copy.popups == nil && copy.javaScript == nil && copy.minimumFontSize == nil && copy.textSize == nil
            && copy.boldText == nil && copy.hideStickyBars == nil && copy.strict == nil && copy.referrer == nil
            && copy.tabSwitch == nil && copy.fullScreen == nil && copy.videoStart == nil && copy.clickThrough == nil
            && copy.redirects == nil && copy.reader == nil && copy.likeIPhone == nil && copy.thirdParty == nil
            && copy.allowedHosts == nil
    }

    /// Whether this record covers `site` (a host as `SiteList.site(of:)` gives it): the same site
    /// or one of its subdomains.
    public func covers(_ site: String) -> Bool {
        site == self.site || site.hasSuffix("." + self.site)
    }

    // MARK: What applies

    /// The agent to send: the site's choice, else Settings' choice with the built-in exceptions
    /// (`UserAgentMode.effective(for:)`). A site's choice wins over the exceptions too, so a
    /// user can ask YouTube for its desktop page.
    public func userAgent(settings: UserAgentMode, for url: URL?) -> UserAgentMode {
        requestAs ?? settings.effective(for: url)
    }

    /// Dark Pages for the site's pages: its own choice, else Settings'.
    public func darkPages(settings: DarkPages) -> DarkPages {
        dark ?? settings
    }

    /// Whether the page is darkened while the app is drawn in `appearance`.
    public func isDark(settings: DarkPages, appearance: DesignAppearance) -> Bool {
        darkPages(settings: settings).isDark(in: appearance)
    }

    /// Whether the page's own JavaScript runs.
    public var allowsJavaScript: Bool { javaScript ?? true }

    /// Whether media may start without a click.
    public var allowsAutoplay: Bool { autoplay ?? true }

    /// Whether the site's pages load under Strict Security.
    public var isStrict: Bool { strict ?? false }

    /// What the site's media does when another tab is shown.
    public func tabSwitch(settings: TabSwitchMedia) -> TabSwitchMedia { tabSwitch ?? settings }

    /// What the site's own full-screen request opens.
    public func fullScreen(settings: FullScreenPlayer) -> FullScreenPlayer { fullScreen ?? settings }

    /// What a video the viewer starts on the site does.
    public func videoStart(settings: VideoStart) -> VideoStart { videoStart ?? settings }

    /// Whether the site's invisible click-catching layers let clicks through.
    public func clicksThrough(settings: Bool) -> Bool { clickThrough ?? settings }

    /// Whether the site's pages are told only a video goes full screen (Full Screen Like an iPhone).
    public func isLikeIPhone(settings: Bool) -> Bool { likeIPhone ?? settings }

    /// Whether the site's pages stop automatic redirects to other sites.
    public func blocksRedirects(settings: Bool) -> Bool { SiteRedirects.blocks(site: redirects, settings: settings) }

    /// Whether the site's articles open in Reader by themselves (Use Reader Automatically).
    public var usesReaderAutomatically: Bool { reader ?? false }

    /// What the site's third-party list is made from; nil while Third-Party Requests allows them.
    public var thirdPartyPolicy: ThirdPartyPolicy? {
        thirdParty.map { ThirdPartyPolicy(mode: $0, allowedHosts: allowedHosts ?? []) }
    }
}

/// Every site's choices, most recently changed first, kept to their share of the defaults budget:
/// past it the site changed longest ago goes, as per-site zoom does.
public struct SitePreferenceList: Codable, Equatable, Sendable {
    public private(set) var entries: [SitePreferences]

    public init(entries: [SitePreferences] = []) {
        self.entries = DefaultsBudget.trimmed(
            entries.map(\.normalized).filter { !$0.isEmpty }, to: DefaultsBudget.sitePreferences)
    }

    private enum CodingKeys: String, CodingKey {
        case entries
    }

    /// Reads a stored list. A record that cannot be read at all is left out, and the other
    /// sites keep their choices; before, one such record emptied the whole list.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let read = try c.decode([Lenient].self, forKey: .entries)
        self.init(entries: read.compactMap(\.record))
    }

    /// One record of a stored list, or nil when it cannot be read.
    private struct Lenient: Decodable {
        let record: SitePreferences?
        init(from decoder: any Decoder) throws { record = try? SitePreferences(from: decoder) }
    }

    /// The record stored for exactly `site`, or an empty one.
    public func preferences(forSite site: String) -> SitePreferences {
        let site = site.lowercased()
        return entries.first { $0.site == site } ?? SitePreferences(site: site)
    }

    /// What applies to the page at `url`: each field from the most specific record that covers
    /// the page's site and sets it (news.example.com's own choice, else example.com's). Empty for
    /// a page with no site. `skipping` leaves one record out: what the page would get without
    /// that site's own choice, which is what its Default means. `replacing` stands in for the
    /// stored records of the same sites (private tabs' records, `PrivateSiteChoices`).
    public func resolved(
        for url: URL?, skipping: String? = nil, replacing overrides: [String: SitePreferences] = [:]
    ) -> SitePreferences {
        guard let site = BlockingOffSites.site(of: url) else { return SitePreferences(site: "") }
        var result = SitePreferences(site: site)
        let skipped = skipping?.lowercased()
        let records = entries.filter { overrides[$0.site] == nil } + overrides.values
        let covering = records.filter { $0.covers(site) && $0.site != skipped }
        for entry in covering.sorted(by: { $0.site.count > $1.site.count }) {
            result.requestAs = result.requestAs ?? entry.requestAs
            result.dark = result.dark ?? entry.dark
            result.pointer = result.pointer ?? entry.pointer
            result.autoplay = result.autoplay ?? entry.autoplay
            result.popups = result.popups ?? entry.popups
            result.javaScript = result.javaScript ?? entry.javaScript
            result.minimumFontSize = result.minimumFontSize ?? entry.minimumFontSize
            result.textSize = result.textSize ?? entry.textSize
            result.boldText = result.boldText ?? entry.boldText
            result.hideStickyBars = result.hideStickyBars ?? entry.hideStickyBars
            result.strict = result.strict ?? entry.strict
            result.referrer = result.referrer ?? entry.referrer
            result.tabSwitch = result.tabSwitch ?? entry.tabSwitch
            result.fullScreen = result.fullScreen ?? entry.fullScreen
            result.videoStart = result.videoStart ?? entry.videoStart
            result.clickThrough = result.clickThrough ?? entry.clickThrough
            result.redirects = result.redirects ?? entry.redirects
            result.reader = result.reader ?? entry.reader
            result.likeIPhone = result.likeIPhone ?? entry.likeIPhone
            result.thirdParty = result.thirdParty ?? entry.thirdParty
            result.allowedHosts = result.allowedHosts ?? entry.allowedHosts
        }
        return result
    }

    /// Stores `preferences` as the newest record; an empty one forgets the site.
    public mutating func set(_ preferences: SitePreferences) {
        let record = preferences.normalized
        entries.removeAll { $0.site == record.site }
        if !record.isEmpty { entries.insert(record, at: 0) }
        entries = DefaultsBudget.trimmed(entries, to: DefaultsBudget.sitePreferences)
    }

    /// Reset This Site: forgets every record that applies to `site`, its parent sites' included,
    /// so the site then follows Settings in every field (as turning a per-site switch back on
    /// does for a subdomain).
    public mutating func removeAll(covering site: String) {
        let site = site.lowercased()
        entries.removeAll { $0.covers(site) }
    }

    public var sites: [String] { entries.map(\.site) }
}

/// Settings > Website Settings: every site with a choice of its own, in any of the per-site lists.
public enum WebsiteSettingsIndex {
    /// What a site has set, for the list's subtitle.
    public enum Kind: String, CaseIterable, Comparable, Sendable {
        case zoom, requestAs, dark, minimumFontSize, textSize, boldText, hideStickyBars, pointer, autoplay, popups
        case javaScript, strict, referrer, tabSwitch, fullScreen, videoStart, likeIPhone, clickThrough, redirects
        case reader, thirdParty, blockingOff, bannersOff
        case parametersKept, siteRules

        public static func < (lhs: Kind, rhs: Kind) -> Bool {
            allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
        }
    }

    public struct Item: Equatable, Identifiable, Sendable {
        public var site: String
        public var kinds: [Kind]
        public var id: String { site }
    }

    /// One item per site, sorted by name. `zooms` are hosts as per-site zoom keeps them; the
    /// others are sites as `SiteList` keeps them. Hosts are lowercased and "www." dropped, so a
    /// zoom and a switch for the same site are one item.
    public static func items(
        preferences: SitePreferenceList, zooms: [String], blockingOff: [String], bannersOff: [String],
        parametersKept: [String], siteRules: [String]
    ) -> [Item] {
        var kinds: [String: Set<Kind>] = [:]
        func add(_ hosts: [String], _ kind: Kind) {
            for host in hosts {
                var site = host.lowercased()
                if site.hasPrefix("www.") { site.removeFirst(4) }
                guard !site.isEmpty else { continue }
                kinds[site, default: []].insert(kind)
            }
        }
        for entry in preferences.entries {
            var set: Set<Kind> = []
            if entry.requestAs != nil { set.insert(.requestAs) }
            if entry.dark != nil { set.insert(.dark) }
            if entry.pointer != nil { set.insert(.pointer) }
            if entry.autoplay != nil { set.insert(.autoplay) }
            if entry.popups != nil { set.insert(.popups) }
            if entry.javaScript != nil { set.insert(.javaScript) }
            if entry.minimumFontSize != nil { set.insert(.minimumFontSize) }
            if entry.textSize != nil { set.insert(.textSize) }
            if entry.boldText != nil { set.insert(.boldText) }
            if entry.hideStickyBars != nil { set.insert(.hideStickyBars) }
            if entry.strict != nil { set.insert(.strict) }
            if entry.referrer != nil { set.insert(.referrer) }
            if entry.tabSwitch != nil { set.insert(.tabSwitch) }
            if entry.fullScreen != nil { set.insert(.fullScreen) }
            if entry.videoStart != nil { set.insert(.videoStart) }
            if entry.likeIPhone != nil { set.insert(.likeIPhone) }
            if entry.clickThrough != nil { set.insert(.clickThrough) }
            if entry.redirects != nil { set.insert(.redirects) }
            if entry.reader != nil { set.insert(.reader) }
            if entry.thirdParty != nil || entry.allowedHosts != nil { set.insert(.thirdParty) }
            kinds[entry.site, default: []].formUnion(set)
        }
        add(zooms, .zoom)
        add(blockingOff, .blockingOff)
        add(bannersOff, .bannersOff)
        add(parametersKept, .parametersKept)
        add(siteRules, .siteRules)
        return kinds.keys.sorted().map { Item(site: $0, kinds: kinds[$0, default: []].sorted()) }
    }

    /// An address for a site with no page open, so the per-site lists (which take a page) can
    /// answer for it.
    public static func url(forSite site: String) -> URL? {
        guard !site.isEmpty, !site.contains("/") else { return nil }
        return URL(string: "https://\(site)/")
    }
}

/// Clear Site Data: which of WebKit's data records belong to a site. WebKit names a record by
/// its registrable domain ("example.com" for news.example.com's cookies), so a record matches
/// the site itself, a parent domain of it, or a subdomain of it.
public enum SiteDataMatch {
    public static func matches(displayName: String, site: String) -> Bool {
        let name = displayName.lowercased()
        let site = site.lowercased()
        guard !name.isEmpty, !site.isEmpty else { return false }
        return name == site || site.hasSuffix("." + name) || name.hasSuffix("." + site)
    }
}

/// Autoplay > Block: media a page starts by itself is paused as soon as it reports playing.
/// WebKit's own switch for it (`mediaTypesRequiringUserActionForPlayback`) is per web view and
/// fixed when the view is made, and the browser's clicks are synthetic, so WebKit would refuse
/// the user's own clicks on a play button too. The browser knows when it last clicked into the
/// page or sent the media a command, so it decides here instead.
public enum AutoplayGuard {
    /// How long after a click or a media command a start counts as the user's. Players often
    /// call `play()` a moment after the click, once a source is set.
    public static let userActivationWindow: TimeInterval = 3

    /// Whether to pause media that just reported `event` while `isPlaying`.
    public static func shouldPause(
        event: String, isPlaying: Bool, allowsAutoplay: Bool, lastGesture: Date?, now: Date
    ) -> Bool {
        // Only "play": "playing" comes once the media has buffered, which can be long after the
        // click that started it.
        guard !allowsAutoplay, isPlaying, event == "play" else { return false }
        guard let lastGesture else { return true }
        let elapsed = now.timeIntervalSince(lastGesture)
        return elapsed < 0 || elapsed > userActivationWindow
    }
}
