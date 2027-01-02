//
//  SettingsCatalog.swift
//  BrowserCore
//
//  Which of the TV's settings the phone shows and changes (docs/remote.md, Settings on the
//  phone), and which it never does, with the reason. The app turns each `SettingID` into a row of
//  the description it sends (`SettingsDescription`, next to `BrowserSettings`): its title, the
//  line under it, its value and its allowed values in the TV's language. The phone draws only
//  what the description holds, so a new TV setting reaches it by one more case here and its row.
//
//  `SettingsCatalogTests` reads the app's sources and holds every key `BrowserSettings` stores
//  and every row of the Settings screen to this list: each one is here or in `leftOut`.
//

import Foundation

/// How the phone shows a setting and what its value is on the wire.
public enum SettingKind: String, Sendable, CaseIterable {
    /// A JSON boolean.
    case toggle = "switch"
    /// One of the description's `choices`, by its value.
    case choice
    /// One of an ordered list of numbers (a zoom, a size), by its value: the phone steps it.
    case number
    /// One line of text.
    case text
}

/// The sections of the description: the TV's Settings pages that hold settings a phone changes,
/// in the order the TV lists them (`SettingsPage` in the app). Ad Blocking is the page General
/// opens, so it follows General.
public enum SettingSection: String, Sendable, CaseIterable {
    case general, adBlocking, search, appearance, reading, tabs, siriRemote, privacy
}

/// A setting the phone may change. The raw value is its id on the wire and, after `settings.`,
/// its key in the profile's defaults, for each one `isStored` says `BrowserSettings` keeps.
public enum SettingID: String, Sendable, CaseIterable {
    case searchEngine, searchSuggestions, homePage
    case showContinueWatching, showFavorites, showSentFromPhone, showSuggestedSites, showFrequentlyVisited
    case showSavedForLater, showRecentlyClosed
    case accentTheme, topShelf
    case minimumFontSize, textSize, boldText, hideStickyBars, textViewer, readAloudSpeed
    case userAgent, darkPages, popups, pageMargins, defaultZoom, fitNarrowPages, fullScreenPlayer, videoStart
    case fullScreenLikeIPhone
    case rememberSubtitleLanguage, rememberAudioLanguage, rememberSpeed
    case sponsorBlock, sponsorBlockSponsor, sponsorBlockSelfPromo, sponsorBlockInteraction, sponsorBlockIntro
    case sponsorBlockOutro, sponsorBlockPreview, sponsorBlockHook, sponsorBlockFiller, sponsorBlockMusic
    case clickThroughLayers, blockRedirects, cookieBanners
    case restoreTabs, tabSwitchMedia
    case blockAds, blockUnsafeSites
    case cursorSpeed, scrollSpeed, arrowButtons, pointerMode, edgeScrolling, snapToLinks, hideIdlePointer, pageHover
    case tapToClick, trustedClicks, pictureText
    case historyLimit, clearHistoryOnExit, httpsOnly, globalPrivacyControl, hideNowPlaying, blockAllCookies
    case allowedSitesOnly, allowedSites

    /// The key `BrowserSettings` stores it under.
    public var key: String { "settings." + rawValue }

    /// Whether `BrowserSettings` stores it under `key`. Block Malware & Phishing Sites does not:
    /// it reads and writes the choices of its block lists (`UnsafeSites`).
    public var isStored: Bool { self != .blockUnsafeSites }

    public var kind: SettingKind {
        switch self {
        case .homePage, .allowedSites: .text
        case .minimumFontSize, .textSize, .defaultZoom, .readAloudSpeed: .number
        case .searchEngine, .accentTheme, .topShelf, .userAgent, .darkPages, .restoreTabs, .pageMargins,
            .tabSwitchMedia, .fullScreenPlayer, .videoStart, .rememberSpeed, .cookieBanners,
            .cursorSpeed, .scrollSpeed, .arrowButtons, .pointerMode, .historyLimit:
            .choice
        default: .toggle
        }
    }

    public var section: SettingSection {
        switch self {
        case .searchEngine, .searchSuggestions, .homePage, .showContinueWatching, .showFavorites,
            .showSentFromPhone, .showSuggestedSites, .showFrequentlyVisited, .showSavedForLater,
            .showRecentlyClosed:
            .search
        case .accentTheme, .topShelf: .appearance
        case .minimumFontSize, .textSize, .boldText, .hideStickyBars, .textViewer, .readAloudSpeed: .reading
        case .userAgent, .cookieBanners, .darkPages, .popups, .pageMargins, .defaultZoom, .fitNarrowPages,
            .fullScreenPlayer, .videoStart, .fullScreenLikeIPhone, .rememberSubtitleLanguage, .rememberAudioLanguage,
            .rememberSpeed, .sponsorBlock, .sponsorBlockSponsor, .sponsorBlockSelfPromo, .sponsorBlockInteraction,
            .sponsorBlockIntro, .sponsorBlockOutro, .sponsorBlockPreview, .sponsorBlockHook, .sponsorBlockFiller,
            .sponsorBlockMusic,
            .clickThroughLayers, .blockRedirects:
            .general
        case .restoreTabs, .tabSwitchMedia: .tabs
        case .blockAds, .blockUnsafeSites: .adBlocking
        case .cursorSpeed, .scrollSpeed, .arrowButtons, .pointerMode, .edgeScrolling, .snapToLinks, .hideIdlePointer,
            .pageHover, .tapToClick, .trustedClicks, .pictureText:
            .siriRemote
        case .historyLimit, .clearHistoryOnExit, .httpsOnly, .globalPrivacyControl, .hideNowPlaying, .blockAllCookies,
            .allowedSitesOnly, .allowedSites:
            .privacy
        }
    }

    /// The settings Guest's own Settings screen shows: its session's, kept in memory.
    public var inGuest: Bool {
        switch self {
        case .searchEngine, .userAgent, .darkPages, .minimumFontSize, .textSize, .boldText, .hideStickyBars: true
        default: false
        }
    }

    /// Allowed Websites Only and its list: while the switch is on, a change that loosens them asks
    /// the phone for the owner profile's PIN, or the profile's own when the owner has none
    /// (`AllowedSitesGate`), as the TV asks.
    public var isLocked: Bool { self == .allowedSitesOnly || self == .allowedSites }

    /// The Settings screen's row for it: its accessibility identifier after `settings.`.
    public var row: String {
        switch self {
        case .accentTheme: "accentColor"
        case .popups: "openPopupsInNewTab"
        case .restoreTabs: "onLaunch"
        case .blockAds: "adBlocking"
        default: rawValue
        }
    }
}

public enum SettingsCatalog {
    /// A block list's switch of Settings > Ad Blocking: `blocklist.` and the list's id. They are
    /// as many as the catalogs hold, so they are not `SettingID`s.
    public static let blockListPrefix = "blocklist."
    /// Settings > Reading > Voices' choice for one language: `readAloudVoice.` and the language's
    /// key (`ReadAloudVoice.key`: "en", "tr"). They are as many as the languages the Apple TV has
    /// voices for, so they are not `SettingID`s; they follow the Reading section.
    public static let readAloudVoicePrefix = "readAloudVoice."

    /// The keys `BrowserSettings` stores that the phone never changes as an item, and why.
    public static let leftOutKeys: [String: String] = [
        "settings.phoneRemote": "The phone remote's own switch: a phone may not turn the remote off. TV only.",
        "settings.phoneRemoteNetwork": "This Network decides how phones reach the TV. TV only.",
        "settings.askBeforeSharedLinks": "It guards the TV against links a phone sends. TV only.",
        "settings.websiteLanguage":
            "The TV's, not a profile's, and it applies only after Quit Now on the TV (`LanguageSettings`). TV only.",
        "settings.appLanguage":
            "The TV's, not a profile's, and it applies only after Quit Now on the TV (`LanguageSettings`). TV only.",
        "settings.designToolbar": "TEMPORARY Design Options, compared on the TV by the owner. TV only.",
        "settings.designSidebar": "TEMPORARY Design Options, compared on the TV by the owner. TV only.",
        "settings.designGlass": "TEMPORARY Design Options, compared on the TV by the owner. TV only.",
        "settings.checkVideoStreams":
            "Settings > Advanced, the native player's safety switch: turned off only to try a site whose video breaks. TV only.",
        "settings.showRemotePresses":
            "Settings > Advanced, a drawing of the remote for screen recordings made on the TV. TV only.",
        "settings.shelfOrder":
            "The order of the start page's shelves: a phone moves them with Move Up and Move Down on the TV's Settings screen (the screen list).",
        "settings.showHints": "Not on the Settings screen: the one-time hints (UI tests turn them off).",
        "settings.launchApp":
            "On Launch's app (C32): the phone sets it through On Launch's choices (`restoreTabs`), one per app favourite.",
        "settings.privateBrowsing": "Webby's old switch, read once at launch and removed.",
        "settings.iCloudSync": "A removed switch, deleted at launch.",
        "settings.siteZooms": "The old per-site zoom list, read once and removed.",
        "settings.siteZoomList": "Per-site zoom: the Library's Websites page resets it.",
        "settings.sitePreferences": "This Site's choices per site: the Library's Websites page resets them.",
        "settings.playerChoices":
            "What the native player learned (languages, speeds), not a choice: Clear History empties it.",
        "settings.searchEngines": "The engines' list: the description's engines, changed with `engine` commands.",
        "settings.readerTheme":
            "Reader's look: not on the Settings screen; the page menu's Theme sets it while Reader shows.",
        "settings.readerTextSize":
            "Reader's text size: not on the Settings screen; the page menu's Zoom row sets it while Reader shows.",
        "settings.readerFont":
            "Reader's typeface: not on the Settings screen; the page menu's Theme sets it while Reader shows.",
        "settings.readAloudVoices":
            "Read Aloud's voice per language: each language is an item of its own (`readAloudVoice.<language>`).",
    ]

    /// The Settings screen's rows (accessibility identifiers after `settings.`) that are not a
    /// setting the phone changes, and why.
    public static let leftOutRows: [String: String] = [
        "setHomePage": "An action on the page on screen: This Site's Set as Home Page on the phone does it.",
        "userscripts": "Add-ons have their own page (roadmap step 11, item 1).",
        "extensions": "Add-ons have their own page (roadmap step 11, item 1).",
        "websiteSettings": "The Library's Websites page.",
        "controlsGuide": "Opens a guide on the TV; nothing to set.",
        "sendFeedback": "Opens Send Feedback, a QR code of GitHub's form for a phone to read; nothing to set.",
        "page": "A page of Settings: it opens the page; its settings are listed one by one.",
        "deletedProfile": "Recently Deleted and its Restore: profiles, their PINs and locks, TV only.",
        "phoneRemote": "The phone remote's own security. TV only.",
        "pairPhone": "Shows the code that pairs a phone: the phone remote's own security. TV only.",
        "phoneRemoteNetwork": "The phone remote's own security. TV only.",
        "askBeforeSharedLinks": "The phone remote's own security. TV only.",
        "websiteLanguage": "The TV's language for websites, applied by Quit Now on the TV. TV only.",
        "appLanguage": "The TV's language for the menus, applied by Quit Now on the TV. TV only.",
        "quitNow": "Quits the app on the TV so the languages apply: an action, TV only.",
        "pairedPhone": "Paired phones: the phone remote's own security. TV only.",
        "forgetPairedPhones": "Paired phones: the phone remote's own security. TV only.",
        "forgetPairedPhonesConfirm": "Forget All Phones' question: the phone remote's own security, TV only.",
        "noPairedPhones": "A status line under the empty Paired Phones list, not a setting.",
        "clearWebsiteData": "Destructive: TV only.",
        "clearCache": "An action, not a value: TV only.",
        "clearHistory": "Destructive: TV only (the Library's History page clears history).",
        "clearAll": "Clear History & Website Data: destructive, TV only.",
        "clearAllConfirm": "The button of Clear History & Website Data's question: destructive, TV only.",
        "searchEngines": "The engines: the description's engines, changed with `engine` commands.",
        "myFilters": "My Filters and the lists added by address have their own page in the Library (`filters`).",
        "clearLog": "An action on the diagnostics log: TV only.",
        "checkVideoStreams": "Settings > Advanced, the native player's safety switch: TV only.",
        "showRemotePresses":
            "Settings > Advanced, a drawing of the remote for screen recordings made on the TV. TV only.",
        "profile": "Profiles, their PINs and locks: TV only.",
        "addProfile": "Profiles, their PINs and locks: TV only.",
        "askAtLaunch": "Profiles, their PINs and locks: TV only.",
        "lockAfter": "Profiles, their PINs and locks: TV only.",
        "iCloudSync": "The device's iCloud copy of every profile: TV only.",
        "iCloudApply": "Opens the profile again on the TV: TV only.",
        "iCloudRemove": "Destructive, and for every profile: TV only.",
        "readAloudVoices":
            "A page of Settings: it opens Voices; each language is an item (`readAloudVoice.<language>`).",
        "readAloudSample": "Plays a sample on the TV: an action, not a value.",
        "design": "TEMPORARY Design Options: drawings of the chrome the owner compares on the TV; TV only.",
    ]

    /// The ids of the settings in `section`, in the Settings screen's order.
    public static func ids(in section: SettingSection, guest: Bool) -> [SettingID] {
        SettingID.allCases.filter { $0.section == section && (!guest || $0.inGuest) }
    }
}
