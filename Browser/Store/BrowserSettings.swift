//
//  BrowserSettings.swift
//  Browser
//

import BrowserCore
import Foundation
import Observation

enum UserAgentMode: String, CaseIterable, Identifiable, Codable {
    case desktop, iPad, iPhone, appleTV

    var id: String { rawValue }

    var name: String {
        switch self {
        case .desktop: return "Desktop (Mac Safari)"
        case .iPad: return "iPad"
        case .iPhone: return "iPhone"
        case .appleTV: return "Apple TV (default)"
        }
    }

    var shortName: String {
        switch self {
        case .desktop: return "Desktop"
        case .iPad: return "iPad"
        case .iPhone: return "Mobile"
        case .appleTV: return "Apple TV"
        }
    }

    var userAgent: String? {
        switch self {
        case .desktop:
            return
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        case .iPad:
            return
                "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        case .iPhone:
            return
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        case .appleTV:
            return nil
        }
    }
}

@Observable
final class BrowserSettings {
    static let shared = BrowserSettings()

    @ObservationIgnored private let defaults: UserDefaults

    var searchEngine: SearchEngine {
        didSet { defaults.set(searchEngine.rawValue, forKey: Keys.searchEngine) }
    }
    var userAgentMode: UserAgentMode {
        didSet { defaults.set(userAgentMode.rawValue, forKey: Keys.userAgent) }
    }
    var homePage: String { didSet { defaults.set(homePage, forKey: Keys.homePage) } }
    /// The colour of focus accents, the progress bar and the pointer's hover ring.
    var accentTheme: AccentTheme { didSet { defaults.set(accentTheme.rawValue, forKey: Keys.accentTheme) } }
    /// Off until the user opts in; then only the chosen engine is asked (see SearchSuggestions).
    var searchSuggestions: Bool {
        didSet { defaults.set(searchSuggestions, forKey: Keys.searchSuggestions) }
    }
    var blockAds: Bool {
        didSet {
            defaults.set(blockAds, forKey: Keys.blockAds)
            ContentBlocker.isEnabled = blockAds
        }
    }
    var restoreTabs: Bool { didSet { defaults.set(restoreTabs, forKey: Keys.restoreTabs) } }
    var openPopupsInNewTab: Bool { didSet { defaults.set(openPopupsInNewTab, forKey: Keys.popups) } }
    var cursorSpeed: Double { didSet { defaults.set(cursorSpeed, forKey: Keys.cursorSpeed) } }
    var scrollSpeed: Double { didSet { defaults.set(scrollSpeed, forKey: Keys.scrollSpeed) } }
    var edgeScrolling: Bool { didSet { defaults.set(edgeScrolling, forKey: Keys.edgeScrolling) } }
    var defaultZoom: Double { didSet { defaults.set(defaultZoom, forKey: Keys.defaultZoom) } }
    var showHints: Bool { didSet { defaults.set(showHints, forKey: Keys.showHints) } }
    var darkPages: Bool { didSet { defaults.set(darkPages, forKey: Keys.darkPages) } }
    var iCloudSync: Bool { didSet { defaults.set(iCloudSync, forKey: Keys.iCloudSync) } }
    /// True on the first launch after an update when the old global Private Browsing setting was
    /// on. That setting kept no session, so the browser opens its first tab as a private one.
    let openedWithLegacyPrivateBrowsing: Bool
    /// Zoom chosen for each site (keyed by display host), applied whenever that site loads.
    private(set) var siteZooms: [String: Double] {
        didSet { defaults.set(siteZooms, forKey: Keys.siteZooms) }
    }

    private enum Keys {
        static let searchEngine = "settings.searchEngine"
        static let userAgent = "settings.userAgent"
        static let homePage = "settings.homePage"
        static let accentTheme = "settings.accentTheme"
        static let searchSuggestions = "settings.searchSuggestions"
        static let blockAds = "settings.blockAds"
        /// Webby's global Private Browsing switch, replaced by private tabs. Read once, then removed.
        static let legacyPrivateBrowsing = "settings.privateBrowsing"
        static let restoreTabs = "settings.restoreTabs"
        static let popups = "settings.popups"
        static let cursorSpeed = "settings.cursorSpeed"
        static let scrollSpeed = "settings.scrollSpeed"
        static let edgeScrolling = "settings.edgeScrolling"
        static let defaultZoom = "settings.defaultZoom"
        static let showHints = "settings.showHints"
        static let darkPages = "settings.darkPages"
        static let iCloudSync = "settings.iCloudSync"
        static let siteZooms = "settings.siteZooms"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.searchEngine: SearchEngine.default.rawValue,
            Keys.userAgent: UserAgentMode.desktop.rawValue,
            Keys.homePage: "",
            Keys.searchSuggestions: SearchSuggestions.enabledByDefault,
            Keys.blockAds: true,
            Keys.restoreTabs: true,
            Keys.popups: true,
            Keys.cursorSpeed: 1.6,
            Keys.scrollSpeed: 1.4,
            Keys.edgeScrolling: true,
            Keys.defaultZoom: 1.0,
            Keys.showHints: true,
            Keys.darkPages: false,
            Keys.iCloudSync: true,
        ])
        searchEngine = SearchEngine(rawValue: defaults.string(forKey: Keys.searchEngine) ?? "") ?? .default
        userAgentMode = UserAgentMode(rawValue: defaults.string(forKey: Keys.userAgent) ?? "") ?? .desktop
        homePage = defaults.string(forKey: Keys.homePage) ?? ""
        accentTheme = AccentTheme(stored: defaults.string(forKey: Keys.accentTheme))
        searchSuggestions = defaults.bool(forKey: Keys.searchSuggestions)
        blockAds = defaults.bool(forKey: Keys.blockAds)
        openedWithLegacyPrivateBrowsing = defaults.bool(forKey: Keys.legacyPrivateBrowsing)
        defaults.removeObject(forKey: Keys.legacyPrivateBrowsing)
        restoreTabs = defaults.bool(forKey: Keys.restoreTabs)
        openPopupsInNewTab = defaults.bool(forKey: Keys.popups)
        cursorSpeed = defaults.double(forKey: Keys.cursorSpeed)
        scrollSpeed = defaults.double(forKey: Keys.scrollSpeed)
        edgeScrolling = defaults.bool(forKey: Keys.edgeScrolling)
        defaultZoom = defaults.double(forKey: Keys.defaultZoom)
        showHints = defaults.bool(forKey: Keys.showHints)
        darkPages = defaults.bool(forKey: Keys.darkPages)
        iCloudSync = defaults.bool(forKey: Keys.iCloudSync)
        siteZooms = defaults.dictionary(forKey: Keys.siteZooms) as? [String: Double] ?? [:]
    }

    func zoom(for url: URL?) -> Double {
        guard let url, url.host != nil else { return defaultZoom }
        return siteZooms[URLResolver.displayHost(url)] ?? defaultZoom
    }

    /// Remembers a site's zoom; going back to the default forgets it. Private tabs never call it.
    func setZoom(_ zoom: Double, for url: URL?) {
        guard let url, url.host != nil else { return }
        let host = URLResolver.displayHost(url)
        if abs(zoom - defaultZoom) < 0.01 { siteZooms[host] = nil } else { siteZooms[host] = zoom }
    }

    var homePageURL: URL? {
        let trimmed = homePage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URLResolver.url(from: trimmed, engine: searchEngine)
    }
}
