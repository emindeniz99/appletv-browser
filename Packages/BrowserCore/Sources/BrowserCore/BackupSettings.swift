//
//  BackupSettings.swift
//  BrowserCore
//
//  The settings a backup carries: an allowlist of the profile's own keys, each with the values a
//  normal load accepts. A setting not listed here never reaches a file, and a value a load would
//  not keep (an unknown choice, a speed Settings does not offer) is skipped on the way back in.
//  Device-wide settings (the phone remote's switch, This Network, Ask Before Opening Shared
//  Links) live in the standard suite and are not a profile's to back up.
//

import Foundation

/// One setting's value in a file: a JSON true or false, number or string.
public enum BackupValue: Codable, Equatable, Sendable {
    case flag(Bool)
    case number(Double)
    case text(String)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        // JSONDecoder reads only true and false as a Bool, never 0 or 1.
        if let flag = try? container.decode(Bool.self) {
            self = .flag(flag)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .flag(let flag): try container.encode(flag)
        case .number(let number): try container.encode(number)
        case .text(let text): try container.encode(text)
        }
    }
}

public enum BackupSettings {
    /// What a setting holds, and so which values a restore keeps.
    public enum Rule: Sendable, Equatable {
        case flag
        /// One of these raw values.
        case choice([String])
        /// One of these numbers (a list Settings picks from).
        case number([Double])
        case integer([Int])
        /// A line of text of at most this many characters.
        case text(Int)
        /// The default search engine's id: a built-in raw value or a custom engine's
        /// (`SearchEngines`); one whose engine is not there reads as Google, as at any load.
        case searchEngine
        /// The search engines' records as JSON text (`SearchEngines.records`), kept as a load
        /// keeps them: records a load would drop are left out.
        case searchEngines
        /// Dark Pages: a `DarkPages` raw value. A file or a suite from before Automatic holds a
        /// switch, which reads as On or Off.
        case darkPages
    }

    /// Settings > Pointer Speed and Scroll Speed's choices (`SettingsView.speeds` in the app).
    public static let pointerSpeeds: [Double] = [1.0, 1.6, 2.2, 3.0]

    /// Every setting a backup carries, by its key in the profile's suite (`BrowserSettings.Keys`).
    /// The two lists of raw values below copy enums of the app target (`ArrowButtons`,
    /// `PageMargins`); the app checks them against those enums in debug builds
    /// (`ProfileBackupStore`).
    public static let rules: [String: Rule] = [
        "settings.searchEngine": .searchEngine,
        "settings.searchEngines": .searchEngines,
        "settings.userAgent": .choice(UserAgentMode.allCases.map(\.rawValue)),
        "settings.homePage": .text(BookmarkFile.maxURL),
        "settings.accentTheme": .choice(AccentTheme.allCases.map(\.rawValue)),
        "settings.topShelf": .choice(ShelfLayout.allCases.map(\.rawValue)),
        "settings.searchSuggestions": .flag,
        "settings.blockAds": .flag,
        "settings.restoreTabs": .flag,
        "settings.popups": .flag,
        "settings.historyLimit": .choice(HistoryLimit.allCases.map(\.rawValue)),
        "settings.clearHistoryOnExit": .flag,
        "settings.httpsOnly": .flag,
        "settings.globalPrivacyControl": .flag,
        "settings.cursorSpeed": .number(pointerSpeeds),
        "settings.scrollSpeed": .number(pointerSpeeds),
        "settings.edgeScrolling": .flag,
        "settings.arrowButtons": .choice(appChoices["settings.arrowButtons"] ?? []),
        "settings.pointerMode": .choice(PointerMode.profileChoices.map(\.rawValue)),
        "settings.snapToLinks": .flag,
        "settings.hideIdlePointer": .flag,
        "settings.tapToClick": .flag,
        "settings.defaultZoom": .number(ZoomSteps.levels),
        "settings.fitNarrowPages": .flag,
        "settings.showHints": .flag,
        // The names of the seven shelves, and room for a later version's.
        "settings.shelfOrder": .text(300),
        "settings.showSuggestedSites": .flag,
        "settings.showContinueWatching": .flag,
        "settings.showFavorites": .flag,
        "settings.showSentFromPhone": .flag,
        "settings.showFrequentlyVisited": .flag,
        "settings.showSavedForLater": .flag,
        "settings.showRecentlyClosed": .flag,
        "settings.darkPages": .darkPages,
        "settings.minimumFontSize": .integer(ReadingScale.minimumFontSizes),
        "settings.textSize": .integer(ReadingScale.textSizes),
        "settings.boldText": .flag,
        "settings.hideStickyBars": .flag,
        "settings.textViewer": .flag,
        "settings.cookieBanners": .choice(CookieBannerMode.allCases.map(\.rawValue)),
        "settings.pageMargins": .choice(appChoices["settings.pageMargins"] ?? []),
        "settings.tabSwitchMedia": .choice(TabSwitchMedia.allCases.map(\.rawValue)),
        "settings.fullScreenPlayer": .choice(FullScreenPlayer.allCases.map(\.rawValue)),
        "settings.videoStart": .choice(VideoStart.allCases.map(\.rawValue)),
        "settings.fullScreenLikeIPhone": .flag,
        "settings.clickThroughLayers": .flag,
        "settings.blockRedirects": .flag,
        "settings.checkVideoStreams": .flag,
        "settings.showRemotePresses": .flag,
        "settings.rememberSubtitleLanguage": .flag,
        "settings.rememberAudioLanguage": .flag,
        "settings.rememberSpeed": .choice(RememberSpeed.allCases.map(\.rawValue)),
        "settings.sponsorBlock": .flag,
        "settings.sponsorBlockSponsor": .flag,
        "settings.sponsorBlockSelfPromo": .flag,
        "settings.sponsorBlockInteraction": .flag,
        "settings.sponsorBlockIntro": .flag,
        "settings.sponsorBlockOutro": .flag,
        "settings.sponsorBlockPreview": .flag,
        "settings.sponsorBlockHook": .flag,
        "settings.sponsorBlockFiller": .flag,
        "settings.sponsorBlockMusic": .flag,
        "settings.blockAllCookies": .flag,
        "settings.hideNowPlaying": .flag,
        "settings.trustedClicks": .flag,
        "settings.pageHover": .flag,
        "settings.pictureText": .flag,
        "settings.readerTheme": .choice(ReaderTheme.allCases.map(\.rawValue)),
        "settings.readerFont": .choice(ReaderFont.allCases.map(\.rawValue)),
        "settings.readerTextSize": .integer(ReaderTextSize.levels),
        // Read Aloud's voices (`settings.readAloudVoices`) are not carried: they name voices
        // installed on this Apple TV, and another one may have none of them.
        "settings.readAloudSpeed": .integer(ReadAloudSpeed.levels),
    ]

    /// The raw values of the app target's setting enums, which this library cannot see.
    public static let appChoices: [String: [String]] = [
        "settings.arrowButtons": ["movePointer", "scrollPage"],
        "settings.pageMargins": ["fullScreen", "safeArea"],
    ]

    /// `value` as a load would keep it for a setting of `rule`, or nil: a choice the build does
    /// not know, a number Settings does not offer, text that is too long or holds control
    /// characters.
    public static func validated(_ value: BackupValue, _ rule: Rule) -> BackupValue? {
        switch (rule, value) {
        case (.flag, .flag):
            return value
        case (.choice(let choices), .text(let text)):
            return choices.contains(text) ? value : nil
        case (.number(let choices), .number(let number)):
            return choices.first { abs($0 - number) < 1e-9 }.map(BackupValue.number)
        case (.integer(let choices), .number(let number)):
            return choices.first { Double($0) == number }.map { .number(Double($0)) }
        case (.text(let limit), .text(let text)):
            let clean = !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
            return clean && text.count <= limit ? value : nil
        case (.darkPages, .flag(let on)):
            return .text(DarkPages(on).rawValue)
        case (.darkPages, .text(let text)):
            return DarkPages(rawValue: text) == nil ? nil : value
        case (.searchEngine, .text(let id)):
            return SearchEngines.isEngineID(id) ? value : nil
        case (.searchEngines, .text(let text)):
            // The load itself: what it keeps, written as the app writes it.
            let engines = SearchEngines(defaultID: nil, stored: Data(text.utf8))
            guard !engines.records.isEmpty, let data = engines.encoded else { return nil }
            return .text(String(decoding: data, as: UTF8.self))
        default:
            return nil
        }
    }

    /// The value the suite holds for a setting of `rule`, as a file carries it; nil when there is
    /// none or it is not one the rule allows.
    public static func value(fromStored stored: Any?, _ rule: Rule) -> BackupValue? {
        switch stored {
        case let text as String:
            return validated(.text(text), rule)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() || rule == .flag {
                return validated(.flag(number.boolValue), rule)
            }
            return validated(.number(number.doubleValue), rule)
        default:
            return nil
        }
    }

    /// What the suite gets for `value`: an NSNumber for a switch or a number, an Int for an
    /// integer setting (as `UserDefaults.set(_:Int)` writes it), else the string.
    public static func storedObject(_ value: BackupValue, _ rule: Rule) -> Any {
        switch value {
        case .flag(let flag): return NSNumber(value: flag)
        case .number(let number):
            if case .integer = rule { return NSNumber(value: Int(number)) }
            return NSNumber(value: number)
        case .text(let text): return text
        }
    }
}
