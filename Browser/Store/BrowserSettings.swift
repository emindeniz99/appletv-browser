//
//  BrowserSettings.swift
//  Browser
//

import BrowserCore
import BrowserStore
import Foundation
import Observation

@Observable
final class BrowserSettings {
    /// The active profile's settings (`ProfileContext`). Everything here is the profile's, input
    /// settings included (owner, 2026-11-08), except the phone remote's switch and network, which
    /// are the TV's: the paired phones are too.
    static var shared: BrowserSettings { ProfileContext.current.settings }

    @ObservationIgnored private let defaults: UserDefaults
    /// Device-wide settings (`ProfileStorage.device`).
    @ObservationIgnored private let device: UserDefaults

    /// The profile's search engines and which one is the default (`SearchEngines`): the default's
    /// id under the Search Engine key (a built-in one's raw value, as before), the user's engines
    /// and changed keywords as JSON text within `DefaultsBudget.searchEngines`.
    var searchEngines: SearchEngines {
        didSet {
            defaults.set(searchEngines.defaultID, forKey: Keys.searchEngine)
            if searchEngines.records.isEmpty {
                defaults.removeObject(forKey: Keys.searchEngines)
            } else if let data = searchEngines.encoded {
                defaults.set(String(decoding: data, as: UTF8.self), forKey: Keys.searchEngines)
            }
        }
    }
    /// The engine the address bar searches; any of `searchEngines`.
    var searchEngine: SearchEngineEntry {
        get { searchEngines.defaultEngine }
        set { searchEngines.defaultID = newValue.id }
    }
    var userAgentMode: UserAgentMode {
        didSet { defaults.set(userAgentMode.rawValue, forKey: Keys.userAgent) }
    }
    var homePage: String { didSet { defaults.set(homePage, forKey: Keys.homePage) } }
    /// The colour of focus accents, the progress bar and the pointer's hover ring.
    var accentTheme: AccentTheme { didSet { defaults.set(accentTheme.rawValue, forKey: Keys.accentTheme) } }
    /// Settings > Top Shelf: rows, the carousel, or the carousel while something is to continue
    /// (`ShelfLayout`, `ShelfContent.make`).
    var topShelf: ShelfLayout { didSet { defaults.set(topShelf.rawValue, forKey: Keys.topShelf) } }
    /// On until the user turns it off (a stored `false` stays); only the chosen engine is asked,
    /// from private tabs too (see SearchSuggestions).
    var searchSuggestions: Bool {
        didSet { defaults.set(searchSuggestions, forKey: Keys.searchSuggestions) }
    }
    var blockAds: Bool {
        didSet {
            defaults.set(blockAds, forKey: Keys.blockAds)
            ContentBlocker.isEnabled = blockAds
            if blockAds { BlocklistLibrary.shared.apply() }
        }
    }
    /// Whether launch brings back the last session's tabs (On Launch > Last Session) or opens one
    /// tab on the home page. The key is the old Restore Tabs on Launch switch's.
    var restoreTabs: Bool { didSet { defaults.set(restoreTabs, forKey: Keys.restoreTabs) } }
    /// On Launch's app (C32): the bookmark id of a favourite that opens as an app, or nil. Read it
    /// through `onLaunch`, which drops an id whose favourite no longer opens as an app.
    var launchApp: UUID? { didSet { defaults.set(launchApp?.uuidString, forKey: Keys.launchApp) } }
    /// Settings > On Launch, kept in `restoreTabs` and `launchApp`. An app counts only while the
    /// profile's library still has it as an app favourite.
    var onLaunch: OnLaunch {
        get { OnLaunch(restoresSession: restoreTabs, app: launchApp, apps: Set(LibraryStore.shared.apps.map(\.id))) }
        set {
            restoreTabs = newValue.restoresSession
            launchApp = newValue.app
        }
    }
    /// Clear History On Exit: history, video positions and Recently Closed go when the app leaves
    /// the screen. Cookies, tabs and per-site settings stay.
    /// Settings > Privacy > HTTPS-Only: an http page that has no https fails with an error and
    /// an offer to open it over http once, instead of falling back by itself.
    var httpsOnly: Bool {
        didSet { defaults.set(httpsOnly, forKey: Keys.httpsOnly) }
    }
    /// Settings > Privacy > Global Privacy Control (on by default): pages get `Sec-GPC: 1` and
    /// `navigator.globalPrivacyControl`, a request not to sell or share the user's data that
    /// some laws make binding (docs/privacy.md).
    var globalPrivacyControl: Bool {
        didSet { defaults.set(globalPrivacyControl, forKey: Keys.globalPrivacyControl) }
    }
    var clearHistoryOnExit: Bool {
        didSet { defaults.set(clearHistoryOnExit, forKey: Keys.clearHistoryOnExit) }
    }
    /// Settings > Privacy > Allowed Websites Only (C36): this profile's tabs open only the sites
    /// on `allowedSites`; changing either while it is on asks for the lock (`AllowedSitesGate`).
    var allowedSitesOnly: Bool {
        didSet { defaults.set(allowedSitesOnly, forKey: Keys.allowedSitesOnly) }
    }
    /// The sites as typed and cleaned (`AllowedSites.lines`): "example.com", "https://example.com:8443".
    var allowedSites: [String] {
        didSet { defaults.set(allowedSites, forKey: Keys.allowedSites) }
    }
    /// Settings > Privacy > Remove History Items: pages and Continue Watching's videos older than
    /// this go (`HistoryLimit`, `BrowserStore.historyLimit`). One Year until the profile chooses.
    var historyLimit: HistoryLimit {
        didSet {
            defaults.set(historyLimit.rawValue, forKey: Keys.historyLimit)
            onHistoryLimitChange()
        }
    }
    /// The profile's store follows `historyLimit` through this (`ProfileContext`).
    @ObservationIgnored var onHistoryLimitChange: () -> Void = {}
    var openPopupsInNewTab: Bool { didSet { defaults.set(openPopupsInNewTab, forKey: Keys.popups) } }
    var cursorSpeed: Double { didSet { defaults.set(cursorSpeed, forKey: Keys.cursorSpeed) } }
    var scrollSpeed: Double { didSet { defaults.set(scrollSpeed, forKey: Keys.scrollSpeed) } }
    var edgeScrolling: Bool { didSet { defaults.set(edgeScrolling, forKey: Keys.edgeScrolling) } }
    /// What the clickpad's edges and a keyboard's arrow keys do while the pointer shows.
    /// Snap to Links: a pointer coming to rest beside something clickable eases onto it.
    var snapToLinks: Bool { didSet { defaults.set(snapToLinks, forKey: Keys.snapToLinks) } }
    /// Hide Pointer When Idle: the pointer fades after a few still seconds, and the first Select
    /// after that only brings it back (`PointerIdle`, C3).
    var hideIdlePointer: Bool { didSet { defaults.set(hideIdlePointer, forKey: Keys.hideIdlePointer) } }
    /// Tap to Click: a light tap on the clickpad does what Select does, on a page in Pointer or
    /// smart focus (`TapToClick`). Off by default: Apple keeps the press for Select because a
    /// resting thumb taps by accident (docs/research/2026-11-15-pin-entry-and-clickpad-touch.md).
    var tapToClick: Bool { didSet { defaults.set(tapToClick, forKey: Keys.tapToClick) } }
    /// Tap to Click as profile `defaults` keep it, without making their settings object: read
    /// before the first view, when no profile is open yet (`TapToClickInput.isOnInAnyProfile`).
    static func tapToClick(in defaults: UserDefaults) -> Bool { defaults.bool(forKey: Keys.tapToClick) }
    var arrowButtons: ArrowButtons { didSet { defaults.set(arrowButtons.rawValue, forKey: Keys.arrowButtons) } }
    /// The profile's Pointer Mode (Settings > Siri Remote): smart focus (the default since stage
    /// 6c, owner 2026-11-13), the pointer moving with the thumb, or Clicks Only. A site's own
    /// Pointer Mode and a held Select on a page go over it (`PageMode`).
    var pointerMode: PointerMode { didSet { defaults.set(pointerMode.rawValue, forKey: Keys.pointerMode) } }
    var defaultZoom: Double { didSet { defaults.set(defaultZoom, forKey: Keys.defaultZoom) } }
    /// Fit Narrow Pages: a page with a centred column much narrower than the screen is zoomed to
    /// fill its width when it loads, unless its site has a zoom of its own (`FitToWidth`). A page
    /// too wide for its zoom is fitted whether this is on or not (`FitToWidth.afterLoad`).
    var fitNarrowPages: Bool { didSet { defaults.set(fitNarrowPages, forKey: Keys.fitNarrowPages) } }
    var showHints: Bool { didSet { defaults.set(showHints, forKey: Keys.showHints) } }
    /// The start page's Suggested Sites shelf (`SuggestedSites`): on until the profile hides it,
    /// from the shelf's held menu or here (owner, 2026-12-06).
    var showSuggestedSites: Bool { didSet { defaults.set(showSuggestedSites, forKey: Keys.showSuggestedSites) } }
    /// The start page's other shelves, each on until turned off in Settings > Search (owner, 2027-01-01):
    /// on a family TV they tell the room what was opened. Off hides the shelf and deletes nothing.
    var showContinueWatching: Bool { didSet { defaults.set(showContinueWatching, forKey: Keys.showContinueWatching) } }
    var showFavorites: Bool { didSet { defaults.set(showFavorites, forKey: Keys.showFavorites) } }
    var showSentFromPhone: Bool { didSet { defaults.set(showSentFromPhone, forKey: Keys.showSentFromPhone) } }
    var showFrequentlyVisited: Bool {
        didSet { defaults.set(showFrequentlyVisited, forKey: Keys.showFrequentlyVisited) }
    }
    var showSavedForLater: Bool { didSet { defaults.set(showSavedForLater, forKey: Keys.showSavedForLater) } }
    var showRecentlyClosed: Bool { didSet { defaults.set(showRecentlyClosed, forKey: Keys.showRecentlyClosed) } }
    /// The shelves the switches above turned off. Suggested Sites has its own way (`SuggestedSites.shelf`).
    var hiddenShelves: Set<StartPageShelf> {
        var hidden: Set<StartPageShelf> = []
        if !showContinueWatching { hidden.insert(.continueWatching) }
        if !showFavorites { hidden.insert(.favorites) }
        if !showSentFromPhone { hidden.insert(.sentFromPhone) }
        if !showFrequentlyVisited { hidden.insert(.frequentlyVisited) }
        if !showSavedForLater { hidden.insert(.savedForLater) }
        if !showRecentlyClosed { hidden.insert(.recentlyClosed) }
        return hidden
    }
    /// Every shelf in the order the start page draws them, which Move in Settings > Search changes
    /// (owner, 2027-01-02); stored as their names (`StartPageShelf.stored`).
    var shelfOrder: [StartPageShelf] {
        didSet { defaults.set(StartPageShelf.stored(shelfOrder), forKey: Keys.shelfOrder) }
    }
    /// Off, On or Automatic (`DarkPages`); stored as the choice's name. A switch stored by a build
    /// before Automatic reads as On or Off.
    var darkPages: DarkPages { didSet { defaults.set(darkPages.rawValue, forKey: Keys.darkPages) } }
    /// Reading: text drawn smaller than this many CSS pixels grows to it; 0 is Off.
    var minimumFontSize: Int { didSet { defaults.set(minimumFontSize, forKey: Keys.minimumFontSize) } }
    /// Reading: the page's text at this percent of its size, its layout's widths kept.
    var textSize: Int { didSet { defaults.set(textSize, forKey: Keys.textSize) } }
    /// Reading: light text drawn at regular weight, faint text with more contrast.
    var boldText: Bool { didSet { defaults.set(boldText, forKey: Keys.boldText) } }
    /// Reading: bars fixed to the top scroll away with the page, those at the bottom go.
    var hideStickyBars: Bool { didSet { defaults.set(hideStickyBars, forKey: Keys.hideStickyBars) } }
    /// Format JSON and Text (`TextViewer`): JSON answers open as a tree and plain text wraps. On by
    /// default; off shows the raw text WebKit draws. Read as each page loads.
    var textViewer: Bool { didSet { defaults.set(textViewer, forKey: Keys.textViewer) } }
    /// The phone remote's server runs only while this is on and the app is in front (PhoneRemote).
    var phoneRemote: Bool { didSet { device.set(phoneRemote, forKey: Keys.phoneRemote) } }
    /// This Network: where the pairing code sends the phone (the TV's own page, or the public one).
    var phoneRemoteNetwork: PhoneRemoteNetwork {
        didSet { device.set(phoneRemoteNetwork.rawValue, forKey: Keys.phoneRemoteNetwork) }
    }
    /// Ask Before Opening Shared Links: a link a phone shares (Open on TV) waits for an answer on
    /// the TV (`PhoneRemote`, `SharePromptView`). Off by default.
    var askBeforeSharedLinks: Bool { didSet { device.set(askBeforeSharedLinks, forKey: Keys.askBeforeSharedLinks) } }
    /// TEMPORARY (design stage 7 part B): Settings > Advanced > Design Options, the drawings of the
    /// chrome the owner compares on the TV. The TV's, not the profile's. Leaves with `DesignOptions`.
    var designOptions: DesignOptions {
        didSet {
            device.set(designOptions.toolbar.rawValue, forKey: Keys.designToolbar)
            device.set(designOptions.sidebar.rawValue, forKey: Keys.designSidebar)
            device.set(designOptions.glass.rawValue, forKey: Keys.designGlass)
        }
    }
    /// Whether pages reach the screen's edges or stop at the TV's safe area.
    var pageMargins: PageMargins { didSet { defaults.set(pageMargins.rawValue, forKey: Keys.pageMargins) } }
    /// What a tab's media does when another tab is shown (`TabSwitchMedia`); a site may choose its own.
    var tabSwitchMedia: TabSwitchMedia {
        didSet { defaults.set(tabSwitchMedia.rawValue, forKey: Keys.tabSwitchMedia) }
    }
    /// What a site's own full-screen request opens (`FullScreenPlayer`); a site may choose its own.
    var fullScreenPlayer: FullScreenPlayer {
        didSet { defaults.set(fullScreenPlayer.rawValue, forKey: Keys.fullScreenPlayer) }
    }
    /// Whether a video the viewer starts opens in the native player (`VideoStart`); a site may
    /// choose its own.
    var videoStart: VideoStart {
        didSet { defaults.set(videoStart.rawValue, forKey: Keys.videoStart) }
    }
    /// Full Screen Like an iPhone (docs/engine.md, Video): pages are told only a video goes full
    /// screen, so a player that adds its subtitles for an iPhone's player adds them for the
    /// native player. On by default; a site may choose its own.
    var fullScreenLikeIPhone: Bool {
        didSet { defaults.set(fullScreenLikeIPhone, forKey: Keys.fullScreenLikeIPhone) }
    }
    /// Let Clicks Through: invisible layers over the whole page that catch clicks get
    /// `pointer-events: none` (`ClickCatchers`). Off by default; a site may choose its own.
    var clickThroughLayers: Bool {
        didSet { defaults.set(clickThroughLayers, forKey: Keys.clickThroughLayers) }
    }
    /// Check Video Streams (Settings > Advanced): the native player loads every address through
    /// the browser (`PlaybackLoader`), which lets a playlist name http(s) addresses only. On by
    /// default; off is the way back when a site's video breaks
    /// (docs/bugs/2026-12-04-playlist-file-addresses.md).
    var checkVideoStreams: Bool {
        didSet { defaults.set(checkVideoStreams, forKey: Keys.checkVideoStreams) }
    }
    /// Settings > Advanced > Show Remote Presses (C52): a drawn Siri Remote in the corner lights up
    /// each press, for screen recordings (`RemoteVisualizerWindow`). Off by default.
    var showRemotePresses: Bool {
        didSet {
            defaults.set(showRemotePresses, forKey: Keys.showRemotePresses)
            RemoteVisualizerWindow.refresh()
        }
    }
    /// Block Automatic Redirects: a page's navigation to another site that no user action started
    /// is stopped (`RedirectGuard`). Off by default (owner, 2026-11-15); a site may choose its own.
    var blockRedirects: Bool {
        didSet { defaults.set(blockRedirects, forKey: Keys.blockRedirects) }
    }
    /// Remember Subtitle Language and Remember Audio Language (on by default) and Remember Speed
    /// (Per Site by default): the native player starts the next video with the language and speed
    /// chosen last (`PlayerChoices`; owner, 2026-11-15).
    var rememberSubtitleLanguage: Bool {
        didSet { defaults.set(rememberSubtitleLanguage, forKey: Keys.rememberSubtitleLanguage) }
    }
    var rememberAudioLanguage: Bool {
        didSet { defaults.set(rememberAudioLanguage, forKey: Keys.rememberAudioLanguage) }
    }
    var rememberSpeed: RememberSpeed {
        didSet { defaults.set(rememberSpeed.rawValue, forKey: Keys.rememberSpeed) }
    }
    /// Skip Sponsored Segments (SponsorBlock), on by default, and the kinds of segment it skips
    /// (`SponsorCategory.defaultOn` until changed): each kind is a switch of its own, stored
    /// under its `SettingID`'s key.
    var sponsorBlock: Bool {
        didSet { defaults.set(sponsorBlock, forKey: Keys.sponsorBlock) }
    }
    var sponsorBlockCategories: Set<SponsorCategory> {
        didSet {
            for category in SponsorCategory.allCases {
                defaults.set(sponsorBlockCategories.contains(category), forKey: category.settingID.key)
            }
        }
    }
    /// One kind's switch, for Settings and the phone.
    subscript(skips category: SponsorCategory) -> Bool {
        get { sponsorBlockCategories.contains(category) }
        set {
            if newValue {
                sponsorBlockCategories.insert(category)
            } else {
                sponsorBlockCategories.remove(category)
            }
        }
    }
    /// What the native player learned (`PlayerChoices`): written only from a normal tab, only
    /// for what the viewer changed in the player. Clear History empties it.
    private(set) var playerChoices: PlayerChoices {
        didSet {
            if playerChoices.isEmpty {
                defaults.removeObject(forKey: Keys.playerChoices)
            } else if let data = try? JSONEncoder().encode(playerChoices) {
                defaults.set(String(decoding: data, as: UTF8.self), forKey: Keys.playerChoices)
            }
        }
    }
    /// Reader's look and text size (`ReaderAppearance`), for normal tabs; private tabs keep theirs
    /// in memory (`PrivateSession.readerAppearance`, read through `readerAppearance(isPrivate:)`).
    var readerTheme: ReaderTheme {
        didSet { defaults.set(readerTheme.rawValue, forKey: Keys.readerTheme) }
    }
    var readerTextSize: Int {
        didSet { defaults.set(readerTextSize, forKey: Keys.readerTextSize) }
    }
    var readerFont: ReaderFont {
        didSet { defaults.set(readerFont.rawValue, forKey: Keys.readerFont) }
    }
    /// Settings > Reading > Voices: the voice the viewer chose for a language, by the language's
    /// key ("en", "tr"; `ReadAloudVoice.key`) and the voice's identifier. A language not here, or
    /// whose voice the Apple TV no longer has, reads with the best voice it has.
    var readAloudVoices: [String: String] {
        didSet {
            if readAloudVoices.isEmpty {
                defaults.removeObject(forKey: Keys.readAloudVoices)
            } else {
                defaults.set(readAloudVoices, forKey: Keys.readAloudVoices)
            }
        }
    }
    /// Settings > Reading > Speed, in percent of the voice's natural speed (`ReadAloudSpeed`).
    var readAloudSpeed: Int {
        didSet { defaults.set(readAloudSpeed, forKey: Keys.readAloudSpeed) }
    }
    /// Answer Cookie Banners: autoconsent rejects consent pop-ups (`CookieBanners`), from the
    /// next page on, and under Reject or Dismiss also presses the only button of a notice that
    /// offers no choice (`CookieBannerMode`). A site can be switched off on its own.
    var cookieBanners: CookieBannerMode {
        didSet { defaults.set(cookieBanners.rawValue, forKey: Keys.cookieBanners) }
    }
    /// Block All Cookies: WebKit's cookie policy for every store, normal and private tabs alike
    /// (it is per store, never per site). Off by default; sign-ins stop working while it is on.
    var blockAllCookies: Bool {
        didSet {
            defaults.set(blockAllCookies, forKey: Keys.blockAllCookies)
            WebsiteData.applyCookiePolicy()
        }
    }
    /// Hide What's Playing from Other Devices (`NowPlayingPrivacy`): the profile's own choice, nil
    /// until it makes one, which is on exactly for a profile with a PIN (`hidesNowPlaying`).
    var hideNowPlaying: Bool? {
        didSet {
            if let hideNowPlaying {
                defaults.set(hideNowPlaying, forKey: Keys.hideNowPlaying)
            } else {
                defaults.removeObject(forKey: Keys.hideNowPlaying)
            }
        }
    }
    /// Trusted Clicks: WebKit clicks at the pointer as the user (`TrustedClick`), so a site that
    /// checks `isTrusted` takes the click. On by default since 2026-12-17 (the owner's call, after
    /// it worked on the Apple TV); a profile that turned it off keeps it off, since only the
    /// registered default changed. A click WebKit refuses falls back to the script's.
    var trustedClicks: Bool { didSet { defaults.set(trustedClicks, forKey: Keys.trustedClicks) } }
    /// Hover: WebKit moves its own mouse to the pointer (`PointerHover`), so menus, tooltips and
    /// player controls that open under a mouse open under the pointer. On by default, as a mouse
    /// behaves; the switch is there because it rests on private WebKit API
    /// (docs/research/2026-11-09-pointer-hover.md).
    var pageHover: Bool { didSet { defaults.set(pageHover, forKey: Keys.pageHover) } }
    /// Text in Pictures: where smart focus finds nothing that way, it reads the text drawn in the
    /// page's canvases, images and players with Vision, on the TV, and offers each label as a
    /// target (`VisionText`). Off by default: a reading takes about a second and 65 to 130 MB
    /// while it runs (docs/research/2026-11-16-vision-smart-focus.md).
    var pictureText: Bool { didSet { defaults.set(pictureText, forKey: Keys.pictureText) } }
    /// Whether this profile's media stays out of the system's Now Playing.
    var hidesNowPlaying: Bool {
        NowPlayingPrivacy.hides(choice: hideNowPlaying, profileHasPIN: Profiles.shared.active?.hasPIN == true)
    }
    /// True on the first launch after an update when the old global Private Browsing setting was
    /// on. That setting kept no session, so the browser opens its first tab as a private one.
    let openedWithLegacyPrivateBrowsing: Bool
    /// Zoom chosen for each site (keyed by display host), applied whenever that site loads. Kept
    /// to its share of the defaults budget (`SiteZooms`).
    private(set) var siteZooms: SiteZooms {
        didSet { defaults.set(ListJSON.encode(siteZooms), forKey: Keys.siteZooms) }
    }

    /// This Site's other choices (request as, Dark, reading, pointer mode, autoplay, pop-ups, JavaScript),
    /// kept to their share of the defaults budget (`SitePreferenceList`).
    private(set) var sitePreferences: SitePreferenceList {
        didSet { defaults.set(ListJSON.encode(sitePreferences), forKey: Keys.sitePreferences) }
    }

    private enum Keys {
        static let searchEngine = "settings.searchEngine"
        static let searchEngines = "settings.searchEngines"
        static let userAgent = "settings.userAgent"
        static let homePage = "settings.homePage"
        static let accentTheme = "settings.accentTheme"
        static let topShelf = "settings.topShelf"
        static let searchSuggestions = "settings.searchSuggestions"
        static let blockAds = "settings.blockAds"
        /// Webby's global Private Browsing switch, replaced by private tabs. Read once, then removed.
        static let legacyPrivateBrowsing = "settings.privateBrowsing"
        static let restoreTabs = "settings.restoreTabs"
        static let launchApp = "settings.launchApp"
        static let popups = "settings.popups"
        static let clearHistoryOnExit = "settings.clearHistoryOnExit"
        static let allowedSitesOnly = "settings.allowedSitesOnly"
        static let allowedSites = "settings.allowedSites"
        static let historyLimit = "settings.historyLimit"
        static let httpsOnly = "settings.httpsOnly"
        static let globalPrivacyControl = "settings.globalPrivacyControl"
        static let cursorSpeed = "settings.cursorSpeed"
        static let scrollSpeed = "settings.scrollSpeed"
        static let edgeScrolling = "settings.edgeScrolling"
        static let arrowButtons = "settings.arrowButtons"
        static let pointerMode = "settings.pointerMode"
        static let snapToLinks = "settings.snapToLinks"
        static let hideIdlePointer = "settings.hideIdlePointer"
        static let tapToClick = "settings.tapToClick"
        static let defaultZoom = "settings.defaultZoom"
        static let fitNarrowPages = "settings.fitNarrowPages"
        static let showHints = "settings.showHints"
        static let showSuggestedSites = "settings.showSuggestedSites"
        static let showContinueWatching = "settings.showContinueWatching"
        static let showFavorites = "settings.showFavorites"
        static let showSentFromPhone = "settings.showSentFromPhone"
        static let shelfOrder = "settings.shelfOrder"
        static let showFrequentlyVisited = "settings.showFrequentlyVisited"
        static let showSavedForLater = "settings.showSavedForLater"
        static let showRecentlyClosed = "settings.showRecentlyClosed"
        static let darkPages = "settings.darkPages"
        static let minimumFontSize = "settings.minimumFontSize"
        static let textSize = "settings.textSize"
        static let boldText = "settings.boldText"
        static let hideStickyBars = "settings.hideStickyBars"
        static let textViewer = "settings.textViewer"
        static let phoneRemote = "settings.phoneRemote"
        static let phoneRemoteNetwork = "settings.phoneRemoteNetwork"
        static let designToolbar = "settings.designToolbar"
        static let designSidebar = "settings.designSidebar"
        static let designGlass = "settings.designGlass"
        static let askBeforeSharedLinks = "settings.askBeforeSharedLinks"
        static let cookieBanners = "settings.cookieBanners"
        static let pageMargins = "settings.pageMargins"
        static let tabSwitchMedia = "settings.tabSwitchMedia"
        static let fullScreenPlayer = "settings.fullScreenPlayer"
        static let videoStart = "settings.videoStart"
        static let fullScreenLikeIPhone = "settings.fullScreenLikeIPhone"
        static let clickThroughLayers = "settings.clickThroughLayers"
        static let blockRedirects = "settings.blockRedirects"
        static let checkVideoStreams = "settings.checkVideoStreams"
        static let showRemotePresses = "settings.showRemotePresses"
        static let rememberSubtitleLanguage = "settings.rememberSubtitleLanguage"
        static let rememberAudioLanguage = "settings.rememberAudioLanguage"
        static let rememberSpeed = "settings.rememberSpeed"
        static let sponsorBlock = "settings.sponsorBlock"
        // Each kind's switch: `SponsorCategory.settingID.key`, listed so the catalog test finds them.
        static let sponsorBlockSponsor = "settings.sponsorBlockSponsor"
        static let sponsorBlockSelfPromo = "settings.sponsorBlockSelfPromo"
        static let sponsorBlockInteraction = "settings.sponsorBlockInteraction"
        static let sponsorBlockIntro = "settings.sponsorBlockIntro"
        static let sponsorBlockOutro = "settings.sponsorBlockOutro"
        static let sponsorBlockPreview = "settings.sponsorBlockPreview"
        static let sponsorBlockHook = "settings.sponsorBlockHook"
        static let sponsorBlockFiller = "settings.sponsorBlockFiller"
        static let sponsorBlockMusic = "settings.sponsorBlockMusic"
        static let playerChoices = "settings.playerChoices"
        static let blockAllCookies = "settings.blockAllCookies"
        static let hideNowPlaying = "settings.hideNowPlaying"
        static let trustedClicks = "settings.trustedClicks"
        static let pageHover = "settings.pageHover"
        static let pictureText = "settings.pictureText"
        static let readerTheme = "settings.readerTheme"
        static let readerTextSize = "settings.readerTextSize"
        static let readerFont = "settings.readerFont"
        static let readAloudVoices = "settings.readAloudVoices"
        static let readAloudSpeed = "settings.readAloudSpeed"
        /// The iCloud bookmark sync switch, which is gone; deleted at launch.
        static let removedICloudSync = "settings.iCloudSync"
        static let siteZooms = "settings.siteZoomList"
        static let sitePreferences = "settings.sitePreferences"
        /// Per-site zoom as an unordered dictionary, before it had a cap; read once, then removed.
        static let legacySiteZooms = "settings.siteZooms"
    }

    convenience init(defaults: UserDefaults, device: UserDefaults = ProfileStorage.device) {
        self.init(defaults: defaults, device: device, watches: true)
    }

    private init(defaults: UserDefaults, device: UserDefaults, watches: Bool) {
        self.defaults = defaults
        self.device = device
        device.register(defaults: [Keys.phoneRemote: false, Keys.askBeforeSharedLinks: false])
        defaults.register(defaults: [
            Keys.searchEngine: SearchEngine.default.rawValue,
            Keys.userAgent: UserAgentMode.desktop.rawValue,
            Keys.homePage: "",
            Keys.searchSuggestions: SearchSuggestions.enabledByDefault,
            Keys.blockAds: true,
            Keys.restoreTabs: OnLaunch.default.restoresSession,
            Keys.popups: true,
            Keys.clearHistoryOnExit: false,
            Keys.allowedSitesOnly: false,
            Keys.historyLimit: HistoryLimit.default.rawValue,
            Keys.httpsOnly: false,
            Keys.globalPrivacyControl: true,
            Keys.cursorSpeed: 1.6,
            // "Normal" in Settings; 1.4 matched no choice, so the row showed no value.
            Keys.scrollSpeed: 1.6,
            Keys.edgeScrolling: true,
            Keys.arrowButtons: ArrowButtons.movePointer.rawValue,
            // Smart focus is what a new profile gets (DESIGN.md, "Smart focus and the pointer").
            // Putting the pointer back as the default is this one line.
            Keys.pointerMode: PointerMode.smartFocus.rawValue,
            Keys.snapToLinks: true,
            Keys.hideIdlePointer: true,
            Keys.tapToClick: false,
            Keys.defaultZoom: ZoomSteps.defaultPageZoom,
            Keys.fitNarrowPages: false,
            Keys.showHints: true,
            Keys.showSuggestedSites: true,
            Keys.showContinueWatching: true,
            Keys.showFavorites: true,
            Keys.showSentFromPhone: true,
            Keys.showFrequentlyVisited: true,
            Keys.showSavedForLater: true,
            Keys.showRecentlyClosed: true,
            Keys.darkPages: DarkPages.off.rawValue,
            Keys.minimumFontSize: ReadingOptions.standard.minimumFontSize,
            Keys.textSize: ReadingOptions.standard.textSize,
            Keys.boldText: ReadingOptions.standard.boldText,
            Keys.hideStickyBars: ReadingOptions.standard.hideStickyBars,
            Keys.textViewer: true,
            Keys.cookieBanners: CookieBannerMode.default.rawValue,
            Keys.pageMargins: PageMargins.fullScreen.rawValue,
            Keys.tabSwitchMedia: TabSwitchMedia.pause.rawValue,
            Keys.fullScreenPlayer: FullScreenPlayer.native.rawValue,
            Keys.videoStart: VideoStart.page.rawValue,
            Keys.fullScreenLikeIPhone: true,
            Keys.clickThroughLayers: false,
            Keys.blockRedirects: false,
            Keys.checkVideoStreams: true,
            Keys.showRemotePresses: false,
            Keys.rememberSubtitleLanguage: true,
            Keys.rememberAudioLanguage: true,
            Keys.rememberSpeed: RememberSpeed.perSite.rawValue,
            Keys.sponsorBlock: true,
            Keys.sponsorBlockSponsor: true,
            Keys.sponsorBlockSelfPromo: true,
            Keys.sponsorBlockInteraction: true,
            Keys.sponsorBlockIntro: false,
            Keys.sponsorBlockOutro: false,
            Keys.sponsorBlockPreview: false,
            Keys.sponsorBlockHook: false,
            Keys.sponsorBlockFiller: false,
            Keys.sponsorBlockMusic: false,
            Keys.blockAllCookies: false,
            Keys.trustedClicks: true,
            Keys.pageHover: true,
            Keys.pictureText: false,
            Keys.readerTheme: ReaderTheme.automatic.rawValue,
            Keys.readerTextSize: ReaderTextSize.standard,
            Keys.readerFont: ReaderFont.system.rawValue,
            Keys.readAloudSpeed: ReadAloudSpeed.normal,
        ])
        searchEngines = SearchEngines(
            defaultID: defaults.string(forKey: Keys.searchEngine),
            stored: defaults.string(forKey: Keys.searchEngines).map { Data($0.utf8) })
        userAgentMode = UserAgentMode(rawValue: defaults.string(forKey: Keys.userAgent) ?? "") ?? .desktop
        homePage = defaults.string(forKey: Keys.homePage) ?? ""
        accentTheme = AccentTheme(stored: defaults.string(forKey: Keys.accentTheme))
        topShelf = ShelfLayout(rawValue: defaults.string(forKey: Keys.topShelf) ?? "") ?? .automatic
        searchSuggestions = defaults.bool(forKey: Keys.searchSuggestions)
        blockAds = defaults.bool(forKey: Keys.blockAds)
        openedWithLegacyPrivateBrowsing = defaults.bool(forKey: Keys.legacyPrivateBrowsing)
        defaults.removeObject(forKey: Keys.legacyPrivateBrowsing)
        restoreTabs = defaults.bool(forKey: Keys.restoreTabs)
        launchApp = defaults.string(forKey: Keys.launchApp).flatMap(UUID.init(uuidString:))
        openPopupsInNewTab = defaults.bool(forKey: Keys.popups)
        clearHistoryOnExit = defaults.bool(forKey: Keys.clearHistoryOnExit)
        allowedSitesOnly = defaults.bool(forKey: Keys.allowedSitesOnly)
        allowedSites = defaults.stringArray(forKey: Keys.allowedSites) ?? []
        historyLimit = HistoryLimit(stored: defaults.string(forKey: Keys.historyLimit))
        httpsOnly = defaults.bool(forKey: Keys.httpsOnly)
        globalPrivacyControl = defaults.bool(forKey: Keys.globalPrivacyControl)
        cursorSpeed = defaults.double(forKey: Keys.cursorSpeed)
        scrollSpeed = defaults.double(forKey: Keys.scrollSpeed)
        edgeScrolling = defaults.bool(forKey: Keys.edgeScrolling)
        snapToLinks = defaults.bool(forKey: Keys.snapToLinks)
        hideIdlePointer = defaults.bool(forKey: Keys.hideIdlePointer)
        tapToClick = defaults.bool(forKey: Keys.tapToClick)
        arrowButtons = ArrowButtons(rawValue: defaults.string(forKey: Keys.arrowButtons) ?? "") ?? .movePointer
        // Keyboard mode is a site's choice only (`PointerMode.profileChoices`).
        pointerMode =
            PointerMode(rawValue: defaults.string(forKey: Keys.pointerMode) ?? "")
            .flatMap { PointerMode.profileChoices.contains($0) ? $0 : nil } ?? .smartFocus
        // A value from a build with other lists becomes the nearest choice, so no row shows blank.
        defaultZoom = ZoomSteps.defaultPageZoom(stored: defaults.object(forKey: Keys.defaultZoom))
        fitNarrowPages = defaults.bool(forKey: Keys.fitNarrowPages)
        showHints = defaults.bool(forKey: Keys.showHints)
        showSuggestedSites = defaults.bool(forKey: Keys.showSuggestedSites)
        showContinueWatching = defaults.bool(forKey: Keys.showContinueWatching)
        showFavorites = defaults.bool(forKey: Keys.showFavorites)
        showSentFromPhone = defaults.bool(forKey: Keys.showSentFromPhone)
        shelfOrder = StartPageShelf.order(stored: defaults.string(forKey: Keys.shelfOrder))
        showFrequentlyVisited = defaults.bool(forKey: Keys.showFrequentlyVisited)
        showSavedForLater = defaults.bool(forKey: Keys.showSavedForLater)
        showRecentlyClosed = defaults.bool(forKey: Keys.showRecentlyClosed)
        darkPages = DarkPages(stored: defaults.object(forKey: Keys.darkPages))
        minimumFontSize = ReadingScale.nearest(
            defaults.integer(forKey: Keys.minimumFontSize), in: ReadingScale.minimumFontSizes)
        textSize = ReadingScale.nearest(defaults.integer(forKey: Keys.textSize), in: ReadingScale.textSizes)
        boldText = defaults.bool(forKey: Keys.boldText)
        hideStickyBars = defaults.bool(forKey: Keys.hideStickyBars)
        textViewer = defaults.bool(forKey: Keys.textViewer)
        phoneRemote = device.bool(forKey: Keys.phoneRemote)
        phoneRemoteNetwork =
            PhoneRemoteNetwork(rawValue: device.string(forKey: Keys.phoneRemoteNetwork) ?? "") ?? .home
        askBeforeSharedLinks = device.bool(forKey: Keys.askBeforeSharedLinks)
        designOptions = DesignOptions(
            toolbar: device.string(forKey: Keys.designToolbar), sidebar: device.string(forKey: Keys.designSidebar),
            glass: device.string(forKey: Keys.designGlass))
        cookieBanners =
            CookieBannerMode(rawValue: defaults.string(forKey: Keys.cookieBanners) ?? "") ?? .default
        blockAllCookies = defaults.bool(forKey: Keys.blockAllCookies)
        trustedClicks = defaults.bool(forKey: Keys.trustedClicks)
        pageHover = defaults.bool(forKey: Keys.pageHover)
        pictureText = defaults.bool(forKey: Keys.pictureText)
        readerTheme = ReaderTheme(rawValue: defaults.string(forKey: Keys.readerTheme) ?? "") ?? .automatic
        readerTextSize = ReaderTextSize.nearest(defaults.integer(forKey: Keys.readerTextSize))
        readerFont = ReaderFont(rawValue: defaults.string(forKey: Keys.readerFont) ?? "") ?? .system
        readAloudVoices = defaults.dictionary(forKey: Keys.readAloudVoices)?.compactMapValues { $0 as? String } ?? [:]
        readAloudSpeed = ReadAloudSpeed.nearest(defaults.integer(forKey: Keys.readAloudSpeed))
        hideNowPlaying = defaults.optionalBool(forKey: Keys.hideNowPlaying)
        pageMargins = PageMargins(rawValue: defaults.string(forKey: Keys.pageMargins) ?? "") ?? .fullScreen
        tabSwitchMedia = TabSwitchMedia(rawValue: defaults.string(forKey: Keys.tabSwitchMedia) ?? "") ?? .pause
        fullScreenPlayer =
            FullScreenPlayer(rawValue: defaults.string(forKey: Keys.fullScreenPlayer) ?? "") ?? .native
        videoStart = VideoStart(rawValue: defaults.string(forKey: Keys.videoStart) ?? "") ?? .page
        fullScreenLikeIPhone = defaults.bool(forKey: Keys.fullScreenLikeIPhone)
        clickThroughLayers = defaults.bool(forKey: Keys.clickThroughLayers)
        blockRedirects = defaults.bool(forKey: Keys.blockRedirects)
        checkVideoStreams = defaults.bool(forKey: Keys.checkVideoStreams)
        showRemotePresses = defaults.bool(forKey: Keys.showRemotePresses)
        rememberSubtitleLanguage = defaults.bool(forKey: Keys.rememberSubtitleLanguage)
        rememberAudioLanguage = defaults.bool(forKey: Keys.rememberAudioLanguage)
        rememberSpeed = RememberSpeed(rawValue: defaults.string(forKey: Keys.rememberSpeed) ?? "") ?? .perSite
        sponsorBlock = defaults.bool(forKey: Keys.sponsorBlock)
        sponsorBlockCategories = Set(SponsorCategory.allCases.filter { defaults.bool(forKey: $0.settingID.key) })
        playerChoices =
            defaults.string(forKey: Keys.playerChoices).flatMap {
                try? JSONDecoder().decode(PlayerChoices.self, from: Data($0.utf8))
            } ?? PlayerChoices()
        defaults.removeObject(forKey: Keys.removedICloudSync)
        // A list this build cannot read stays as it is, read-only for the run (`storedList`).
        sitePreferences =
            defaults.storedList(forKey: Keys.sitePreferences) { ListJSON.decode(SitePreferenceList.self, from: $0) }
            ?? SitePreferenceList()
        if let stored = defaults.storedList(
            forKey: Keys.siteZooms, decode: { ListJSON.decode(SiteZooms.self, from: $0) })
        {
            siteZooms = stored
        } else if let legacy = defaults.dictionary(forKey: Keys.legacySiteZooms) as? [String: Double] {
            // An initializer's assignment does not run didSet, so the moved list is written here.
            siteZooms = SiteZooms(legacy: legacy)
            defaults.set(ListJSON.encode(siteZooms), forKey: Keys.siteZooms)
        } else {
            siteZooms = SiteZooms()
        }
        defaults.removeObject(forKey: Keys.legacySiteZooms)
        // The keep suite refused a write (its cap, or a list this build cannot read): the change
        // is undone here, and BrowserViewController says so.
        guard watches else { return }
        refusalObserver = NotificationCenter.default.addObserver(
            forName: KeepDefaults.writeRefused, object: nil, queue: .main
        ) { [weak self] note in
            let suite = (note.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, suite == ObjectIdentifier(self.defaults) || suite == ObjectIdentifier(self.device)
                else { return }
                self.revertToStored()
            }
        }
    }

    @ObservationIgnored private var refusalObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var reverting = false

    /// Every setting back to what its suite holds: a refused write never leaves a choice on
    /// screen that would be gone at the next launch. Settings the suite still holds are
    /// assigned their own value, which writes nothing new.
    func revertToStored() {
        guard !reverting else { return }
        reverting = true
        defer { reverting = false }
        let stored = BrowserSettings(stored: defaults, device: device)
        func take<Value: Equatable>(_ path: ReferenceWritableKeyPath<BrowserSettings, Value>) {
            if self[keyPath: path] != stored[keyPath: path] { self[keyPath: path] = stored[keyPath: path] }
        }
        take(\.searchEngines)
        take(\.userAgentMode)
        take(\.homePage)
        take(\.accentTheme)
        take(\.topShelf)
        take(\.searchSuggestions)
        take(\.blockAds)
        take(\.restoreTabs)
        take(\.launchApp)
        take(\.httpsOnly)
        take(\.globalPrivacyControl)
        take(\.clearHistoryOnExit)
        take(\.allowedSitesOnly)
        take(\.allowedSites)
        take(\.historyLimit)
        take(\.openPopupsInNewTab)
        take(\.cursorSpeed)
        take(\.scrollSpeed)
        take(\.edgeScrolling)
        take(\.snapToLinks)
        take(\.hideIdlePointer)
        take(\.tapToClick)
        take(\.arrowButtons)
        take(\.pointerMode)
        take(\.defaultZoom)
        take(\.fitNarrowPages)
        take(\.showHints)
        take(\.showSuggestedSites)
        take(\.showContinueWatching)
        take(\.showFavorites)
        take(\.showSentFromPhone)
        take(\.shelfOrder)
        take(\.showFrequentlyVisited)
        take(\.showSavedForLater)
        take(\.showRecentlyClosed)
        take(\.darkPages)
        take(\.minimumFontSize)
        take(\.textSize)
        take(\.boldText)
        take(\.hideStickyBars)
        take(\.textViewer)
        take(\.phoneRemote)
        take(\.phoneRemoteNetwork)
        take(\.askBeforeSharedLinks)
        take(\.designOptions)
        take(\.pageMargins)
        take(\.tabSwitchMedia)
        take(\.fullScreenPlayer)
        take(\.videoStart)
        take(\.fullScreenLikeIPhone)
        take(\.clickThroughLayers)
        take(\.blockRedirects)
        take(\.checkVideoStreams)
        take(\.showRemotePresses)
        take(\.rememberSubtitleLanguage)
        take(\.rememberAudioLanguage)
        take(\.rememberSpeed)
        take(\.sponsorBlock)
        take(\.sponsorBlockCategories)
        take(\.playerChoices)
        take(\.cookieBanners)
        take(\.blockAllCookies)
        take(\.hideNowPlaying)
        take(\.trustedClicks)
        take(\.pageHover)
        take(\.pictureText)
        take(\.readerTheme)
        take(\.readerTextSize)
        take(\.readerFont)
        take(\.readAloudVoices)
        take(\.readAloudSpeed)
        take(\.siteZooms)
        take(\.sitePreferences)
    }

    /// The settings as `defaults` holds them, for `revertToStored` to compare with: it watches
    /// nothing.
    private convenience init(stored defaults: UserDefaults, device: UserDefaults) {
        self.init(defaults: defaults, device: device, watches: false)
    }

    /// The zoom a page of `url` loads at: the site's, else Default Page Zoom. In a private tab a
    /// zoom chosen there comes first (`PrivateSession`).
    func zoom(for url: URL?, isPrivate: Bool) -> Double {
        siteZoom(for: url, isPrivate: isPrivate) ?? defaultZoom
    }

    /// Whether the owner chose a zoom for this site (Zoom In or Out, Fit to Width in This Site),
    /// at any level; the automatic fit leaves such a site alone.
    func hasSiteZoom(for url: URL?, isPrivate: Bool) -> Bool {
        siteZoom(for: url, isPrivate: isPrivate) != nil
    }

    /// Remembers a site's zoom, at any level; nil is Default, which forgets it. From a private tab
    /// it is kept in memory for private tabs only (`PrivateSession`).
    func setZoom(_ zoom: Double?, for url: URL?, isPrivate: Bool) {
        guard let url, url.host != nil else { return }
        let host = URLResolver.displayHost(url)
        if isPrivate {
            PrivateSession.choices.setZoom(zoom, forHost: host)
        } else {
            siteZooms.set(zoom, for: host)
        }
    }

    /// Clear History: the per-site zoom list names sites the user visited.
    func clearSiteZooms() {
        siteZooms = SiteZooms()
    }

    /// The zoom kept for exactly this page's host, or nil (This Site > Page Zoom's Default).
    func siteZoom(for url: URL?, isPrivate: Bool) -> Double? {
        guard let url, url.host != nil else { return nil }
        let host = URLResolver.displayHost(url)
        return PrivateSession.choices.zoom(forHost: host, saved: siteZooms.zoom(for: host), isPrivate: isPrivate)
    }

    /// What This Site chose for the page at `url`, its parent sites' choices included.
    /// The site rules every navigation passes (`NavigationRules`): the profile's Allowed Websites
    /// while Allowed Websites Only is on.
    var navigationRules: NavigationRules {
        NavigationRules(allowed: allowedSitesOnly ? AllowedSites(allowedSites) : nil)
    }

    /// Whether search, and its suggestions, stay on: off while Allowed Websites Only is on and the
    /// engine's results are not on the list.
    var allowsSearch: Bool {
        navigationRules.allowsSearch(with: searchEngine.searchURL(for: "search"))
    }

    func sitePreferences(for url: URL?, isPrivate: Bool) -> SitePreferences {
        PrivateSession.choices.resolved(for: url, saved: sitePreferences, isPrivate: isPrivate)
    }

    /// What the page's media does when another tab is shown: the site's choice, else Settings'.
    func tabSwitchMedia(for url: URL?, isPrivate: Bool) -> TabSwitchMedia {
        sitePreferences(for: url, isPrivate: isPrivate).tabSwitch(settings: tabSwitchMedia)
    }

    /// What the page's own full-screen request opens: the site's choice, else Settings'.
    func fullScreenPlayer(for url: URL?, isPrivate: Bool) -> FullScreenPlayer {
        sitePreferences(for: url, isPrivate: isPrivate).fullScreen(settings: fullScreenPlayer)
    }

    /// What a video the viewer starts on the page at `url` does; a private tab's site choice
    /// lives in memory (`PrivateSession`).
    func videoStart(for url: URL?, isPrivate: Bool) -> VideoStart {
        sitePreferences(for: url, isPrivate: isPrivate).videoStart(settings: videoStart)
    }

    /// Whether the page at `url` is told only a video goes full screen (Full Screen Like an
    /// iPhone): the site's choice, else Settings'.
    func isLikeIPhone(for url: URL?, isPrivate: Bool) -> Bool {
        sitePreferences(for: url, isPrivate: isPrivate).isLikeIPhone(settings: fullScreenLikeIPhone)
    }

    /// Whether invisible click-catching layers on the page let clicks through: the site's
    /// choice, else Settings'.
    func clicksThrough(for url: URL?, isPrivate: Bool) -> Bool {
        sitePreferences(for: url, isPrivate: isPrivate).clicksThrough(settings: clickThroughLayers)
    }

    /// Whether the page at `url` stops automatic redirects to other sites: the site's choice,
    /// else Settings'.
    func blocksRedirects(for url: URL?, isPrivate: Bool) -> Bool {
        sitePreferences(for: url, isPrivate: isPrivate).blocksRedirects(settings: blockRedirects)
    }

    /// What Default means for `site`'s own record: Settings, or a parent site's own choice.
    func sitePreferences(for url: URL?, skipping site: String, isPrivate: Bool) -> SitePreferences {
        PrivateSession.choices.resolved(for: url, skipping: site, saved: sitePreferences, isPrivate: isPrivate)
    }

    /// The record for exactly `site`, as This Site shows it.
    func sitePreferences(forSite site: String, isPrivate: Bool) -> SitePreferences {
        PrivateSession.choices.preferences(forSite: site, saved: sitePreferences, isPrivate: isPrivate)
    }

    /// Stores one site's choices; from a private tab in memory, for private tabs only.
    func setSitePreferences(_ preferences: SitePreferences, isPrivate: Bool) {
        if isPrivate {
            PrivateSession.choices.set(preferences)
        } else {
            sitePreferences.set(preferences)
        }
    }

    /// Reset This Site: forgets the choices that apply to `site`.
    func removeSitePreferences(covering site: String) {
        sitePreferences.removeAll(covering: site)
    }

    /// Clear History: the list names sites the user visited, as the zoom list does.
    func clearSitePreferences() {
        sitePreferences = SitePreferenceList()
    }

    /// Clear History: the player's languages and speeds go too; the speeds name sites.
    func clearPlayerChoices() {
        playerChoices = PlayerChoices()
    }

    /// Clear Site Data: the site's remembered speed goes.
    func forgetPlayerSpeed(site: String) {
        playerChoices.forget(site: site)
    }

    /// The viewer changed these in the native player on a page of `url`: each is kept when its
    /// Remember setting is on, and never from a private tab (the owner's rule: private tabs
    /// store nothing).
    func remember(
        subtitles: PlayerChoices.Subtitles?, audio: String?, speed: Double?, on url: URL?, isPrivate: Bool
    ) {
        guard !isPrivate else { return }
        var choices = playerChoices
        if rememberSubtitleLanguage, let subtitles { choices.choose(subtitles: subtitles) }
        if rememberAudioLanguage, let audio { choices.choose(audio: audio) }
        if let speed { choices.choose(speed: speed, site: BlockingOffSites.site(of: url), mode: rememberSpeed) }
        if choices != playerChoices { playerChoices = choices }
    }

    /// What the player starts a video on `url` with, from what it learned: the subtitles and
    /// audio language when their settings are on, and the speed under Remember Speed.
    func playerStart(for url: URL?) -> (subtitles: PlayerChoices.Subtitles?, audio: String?, speed: Float?) {
        (
            rememberSubtitleLanguage ? playerChoices.subtitles : nil,
            rememberAudioLanguage ? playerChoices.audio : nil,
            PlayerChoices.offered(playerChoices.startSpeed(site: BlockingOffSites.site(of: url), mode: rememberSpeed))
        )
    }

    /// The agent to send to `url`: This Site's choice, else Settings' with the built-in
    /// exceptions.
    func userAgent(for url: URL?, isPrivate: Bool) -> UserAgentMode {
        sitePreferences(for: url, isPrivate: isPrivate).userAgent(settings: userAgentMode, for: url)
    }

    /// The appearance the app is drawn in, which Dark Pages' Automatic follows: the system's, or
    /// the one `-WBAppearance` asks for. The same for every profile, so not stored with one;
    /// `BrowserViewController` sets it at launch and on every change of its traits.
    static var appearance: DesignAppearance = .dark

    /// What Reader looks like in a normal tab, or in a private one (`PrivateSession`, which starts
    /// from the normal tabs' look and keeps its changes in memory).
    func readerAppearance(isPrivate: Bool) -> ReaderAppearance {
        if isPrivate, let own = PrivateSession.readerAppearance { return own }
        return ReaderAppearance(theme: readerTheme, textSize: readerTextSize, font: readerFont)
    }

    /// Changes Reader's look: for normal tabs in the profile's settings, for private tabs in memory only.
    func setReaderAppearance(_ appearance: ReaderAppearance, isPrivate: Bool) {
        if isPrivate {
            PrivateSession.readerAppearance = appearance
            return
        }
        if readerTheme != appearance.theme { readerTheme = appearance.theme }
        if readerTextSize != appearance.textSize { readerTextSize = appearance.textSize }
        if readerFont != appearance.font { readerFont = appearance.font }
    }

    /// Whether the site's articles open in Reader by themselves (Website Settings' Use Reader
    /// Automatically); a private tab's choice is in memory.
    func usesReaderAutomatically(for url: URL?, isPrivate: Bool) -> Bool {
        sitePreferences(for: url, isPrivate: isPrivate).usesReaderAutomatically
    }

    /// Dark Pages for the page at `url`: This Site's choice, else Dark Pages in Settings.
    func darkPages(for url: URL?, isPrivate: Bool) -> DarkPages {
        sitePreferences(for: url, isPrivate: isPrivate).darkPages(settings: darkPages)
    }

    /// Whether the page at `url` is darkened now: its Dark Pages in the app's appearance.
    func isDarkPages(for url: URL?, isPrivate: Bool) -> Bool {
        darkPages(for: url, isPrivate: isPrivate).isDark(in: Self.appearance)
    }

    /// Settings' reading choices.
    var reading: ReadingOptions {
        ReadingOptions(
            minimumFontSize: minimumFontSize, textSize: textSize, boldText: boldText, hideStickyBars: hideStickyBars)
    }

    /// The reading choices for the page at `url`: This Site's, else Settings'.
    func reading(for url: URL?, isPrivate: Bool) -> ReadingOptions {
        sitePreferences(for: url, isPrivate: isPrivate).reading(settings: reading)
    }

    var homePageURL: URL? {
        let trimmed = homePage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URLResolver.url(from: trimmed, engine: searchEngine)
    }
}

/// What the arrow buttons do while the pointer shows (`ArrowPress`).
enum ArrowButtons: String, CaseIterable {
    /// Move the pointer: a step on a tap, gliding faster while held (`PointerKeys`).
    case movePointer
    /// Jump the page up, down, left or right, as before.
    case scrollPage

    var localizedName: String {
        switch self {
        case .movePointer: String(localized: "Move Pointer", comment: "Arrow Buttons setting")
        case .scrollPage: String(localized: "Scroll Page", comment: "Arrow Buttons setting")
        }
    }
}

extension PointerMode {
    var localizedName: String {
        switch self {
        case .smartFocus: String(localized: "Smart Focus", comment: "Pointer Mode: the arrows move between links")
        case .pointer: String(localized: "Pointer", comment: "Pointer Mode: the pointer moves with the thumb")
        case .clicksOnly:
            String(
                localized: "Click Only",
                comment: "Pointer Mode: the pointer shows, the surface only clicks (tvOS Settings' Clickpad word)")
        case .keys:
            String(
                localized: "Keyboard",
                comment: "Pointer Mode, a site's choice: the remote's arrows and Select reach the page as keyboard keys"
            )
        }
    }

    var systemImage: String {
        switch self {
        case .smartFocus: "square.dashed"
        case .pointer: "cursorarrow"
        case .clicksOnly: "hand.tap"
        case .keys: "keyboard"
        }
    }
}

extension DarkPages {
    var localizedName: String {
        switch self {
        case .off: String(localized: "Off")
        case .on: String(localized: "On")
        case .automatic: String(localized: "Automatic")
        }
    }
}

extension ReaderFont {
    var localizedName: String {
        switch self {
        case .system:
            String(
                localized: "readerFont.system", defaultValue: "System", comment: "A Reader typeface: the app's own font"
            )
        case .serif: String(localized: "Serif", comment: "A Reader typeface: letters with serifs, as in a printed book")
        }
    }
}

extension ReaderTheme {
    var localizedName: String {
        switch self {
        case .automatic: String(localized: "Automatic")
        case .light: String(localized: "Light", comment: "A Reader theme: dark text on a white page")
        case .sepia: String(localized: "Sepia")
        case .grey: String(localized: "Gray", comment: "A Reader theme: light text on dark gray")
        case .dark: String(localized: "Dark", comment: "A Reader theme: light text on a black page")
        }
    }
}

extension TabSwitchMedia {
    var localizedName: String {
        switch self {
        case .pause: String(localized: "Pause the Media", comment: "When You Switch Tabs setting")
        case .keepPlaying: String(localized: "Keep Playing", comment: "When You Switch Tabs setting")
        }
    }
}

extension FullScreenPlayer {
    var localizedName: String {
        switch self {
        case .native: String(localized: "Native Player", comment: "Full-screen player setting")
        case .site: String(localized: "Site's Player", comment: "Full-screen player setting")
        }
    }
}

extension VideoStart {
    var localizedName: String {
        switch self {
        case .page: String(localized: "Play in the Page", comment: "When You Start a Video setting")
        case .native: String(localized: "Open the Native Player", comment: "When You Start a Video setting")
        }
    }
}

extension RememberSpeed {
    var localizedName: String {
        switch self {
        case .perSite: String(localized: "Per Site", comment: "Remember Speed setting")
        case .allSites: String(localized: "All Sites", comment: "Remember Speed setting")
        case .off: String(localized: "Off")
        }
    }
}

extension ShelfLayout {
    var localizedName: String {
        switch self {
        case .automatic: String(localized: "Automatic", comment: "Top Shelf setting")
        case .rows: String(localized: "Rows", comment: "Top Shelf setting")
        case .carousel: String(localized: "Carousel", comment: "Top Shelf setting")
        }
    }
}

extension HistoryLimit {
    /// Safari's words for its Remove History Items choices.
    var localizedName: String {
        switch self {
        case .oneDay: String(localized: "After One Day", comment: "Remove History Items setting")
        case .oneWeek: String(localized: "After One Week", comment: "Remove History Items setting")
        case .twoWeeks: String(localized: "After Two Weeks", comment: "Remove History Items setting")
        case .oneMonth: String(localized: "After One Month", comment: "Remove History Items setting")
        case .oneYear: String(localized: "After One Year", comment: "Remove History Items setting")
        case .manually: String(localized: "Manually", comment: "Remove History Items setting")
        }
    }
}

extension OnLaunch {
    var localizedName: String {
        switch self {
        case .lastSession: String(localized: "Last Session", comment: "On Launch setting")
        case .homePage: String(localized: "Home Page", comment: "On Launch setting")
        // A favourite that opens as an app, by the name its tile shows.
        case .app(let id): LibraryStore.shared.bookmarks.first { $0.id == id }?.tileTitle ?? ""
        }
    }
}

extension CookieBannerMode {
    var localizedName: String {
        switch self {
        case .off: String(localized: "Off")
        case .reject: String(localized: "Reject")
        case .rejectOrDismiss:
            String(
                localized: "Reject or Dismiss",
                comment:
                    "Answer Cookie Banners setting: also press OK on a cookie notice that offers no choice")
        }
    }
}

/// Phone Remote > This Network: which copy of the loader the pairing code opens (docs/remote.md).
/// Both reach the same panel; only the transport differs.
enum PhoneRemoteNetwork: String, CaseIterable {
    /// The TV's own page over HTTP: no internet needed, as safe as the home network is trusted.
    case home
    /// The public HTTPS page, which reaches the TV over WebTransport pinned to the TV's
    /// certificate: safe on any network, and it trusts whoever hosts the page.
    case shared

    var localizedName: String {
        switch self {
        case .home: String(localized: "Home (private network)", comment: "Phone Remote network choice")
        case .shared: String(localized: "Shared or public network", comment: "Phone Remote network choice")
        }
    }
}

/// Where a page ends: at the screen's edges, or at the TV's safe area.
enum PageMargins: String, CaseIterable {
    /// The page fills the whole screen.
    case fullScreen
    /// The page stops at the safe area, for a TV that overscans and would cut its edges off.
    case safeArea

    var localizedName: String {
        switch self {
        case .fullScreen: String(localized: "Full Screen", comment: "Page Margins setting")
        case .safeArea: String(localized: "Safe Area", comment: "Page Margins setting")
        }
    }
}
