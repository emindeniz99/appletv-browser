//
//  Languages.swift
//  BrowserCore
//
//  Settings > General's Website Language and App Language, which do not affect each other
//  (docs/research/2026-11-16-language-settings.md). WebKit tells sites the languages it is given at
//  engine load (`WKContextConfigurationSetOverrideLanguages`), and only the first of them, so
//  Website Language is one language. The app's menus follow the app's `AppleLanguages`. Both are
//  read when the browser opens, so a change takes effect at the next launch; until then Settings
//  offers to quit (`Languages.needsRelaunch`).
//

import Foundation

/// The language websites are told: the TV's, or one the user picks.
public enum WebsiteLanguage: Hashable, Sendable {
    /// The TV's languages (Settings > General > Apple TV Languages), first one first.
    case automatic
    /// A language tag from `choices`.
    case language(String)

    /// The languages Settings offers. Their names come from the system
    /// (`Locale.localizedString(forIdentifier:)`), so a longer list costs no translation. Each has
    /// a region, because WebKit tells sites a tag with its base after it ("tr-TR,tr;q=0.9") and
    /// some sites pick English by region.
    public static let choices = [
        "ar-SA", "da-DK", "de-DE", "el-GR", "en-GB", "en-US", "es-ES", "es-MX", "fi-FI", "fr-FR", "he-IL", "hi-IN",
        "it-IT", "ja-JP", "ko-KR", "nb-NO", "nl-NL", "pl-PL", "pt-BR", "pt-PT", "ru-RU", "sv-SE", "tr-TR", "uk-UA",
        "zh-CN", "zh-TW",
    ]

    /// `choices` in the order Settings lists them: by `name`, each tag's name in the menus'
    /// language, as App Language lists its own. No language comes first: the app has twelve, and
    /// Automatic, above the list, already names the TV's.
    public static func ordered(named name: (String) -> String) -> [String] {
        choices.map { (tag: $0, name: name($0)) }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        .map(\.tag)
    }

    /// What the device's suite holds: a tag of `choices`. Anything else (nothing, "automatic", a tag
    /// this build does not offer) is Automatic.
    public init(stored: String?) {
        if let stored, Self.choices.contains(stored) { self = .language(stored) } else { self = .automatic }
    }

    /// What to store: nil for Automatic, which removes the key.
    public var stored: String? {
        switch self {
        case .automatic: nil
        case .language(let tag): tag
        }
    }

    /// The list WebKit is given at engine load: the TV's languages for Automatic.
    public func languages(tv: [String]) -> [String] {
        switch self {
        case .automatic: tv
        case .language(let tag): [tag]
        }
    }

    /// The language sites receive: the first of `languages(tv:)`, which is all WebKit sends.
    public func effective(tv: [String]) -> String? { languages(tv: tv).first }

    /// What `navigator.languages` and Accept-Language say for `tag`, as WebKit sends it ("tr-TR"
    /// gives "tr-TR,tr;q=0.9"): the tag, then its language alone when that differs. An extension's
    /// `i18n.getAcceptLanguages` answers the same.
    public static func acceptLanguages(_ tag: String) -> [String] {
        let base = String(tag.prefix { $0 != "-" && $0 != "_" })
        return base.isEmpty || base == tag ? [tag] : [tag, base]
    }
}

/// The language of the app's own menus: Automatic, or one of the app's localizations. The
/// localizations are the bundle's (`Bundle.main.localizations`, one per language of the String
/// Catalogs), so a language added to the catalogs is offered with no list here
/// (docs/localization.md).
public enum AppLanguage: Hashable, Sendable {
    /// The TV's language, or English when the app has none of the TV's languages.
    case automatic
    /// A localization of the app ("en", "tr", "de"), whatever the TV's language.
    case language(String)

    /// The development language, which every string has.
    public static let english = AppLanguage.language("en")

    /// What the device's suite holds: one of the `available` localizations. Anything else (nothing,
    /// or a language this build does not have) is Automatic.
    public init(stored: String?, available: [String]) {
        if let stored, Self.offered(available).contains(stored) { self = .language(stored) } else { self = .automatic }
    }

    /// What to store: nil for Automatic, which removes the key.
    public var stored: String? {
        switch self {
        case .automatic: nil
        case .language(let code): code
        }
    }

    /// The app's `AppleLanguages`, which the system reads at launch to pick the app's
    /// localization: nil for Automatic, so the TV's list applies.
    public var appleLanguages: [String]? { stored.map { [$0] } }

    /// The localization the menus show under this choice, from the bundle's `available` ones.
    /// Automatic picks as the system does from the TV's languages.
    public func localization(available: [String], tv: [String]) -> String {
        if case .language(let code) = self { return code }
        return Bundle.preferredLocalizations(from: Self.offered(available), forPreferences: tv).first ?? "en"
    }

    /// The choices Settings offers: Automatic, then each localization.
    public static func choices(available: [String]) -> [AppLanguage] {
        [.automatic] + offered(available).map(AppLanguage.language)
    }

    /// A localization named in its own language ("Türkçe"), with its script or region when it has one
    /// ("Português (Brasil)", "中文（简体）"). The capital follows that language's rules, not the
    /// menus': under Turkish menus Italian read "İtaliano"
    /// (docs/bugs/2026-12-23-language-names-capitalised-by-the-apps-language.md).
    public static func ownName(of code: String) -> String {
        let locale = Locale(identifier: code)
        return (locale.localizedString(forIdentifier: code) ?? code).capitalized(with: locale)
    }

    /// The bundle's localizations without Base, which is no language.
    static func offered(_ available: [String]) -> [String] { available.filter { $0 != "Base" } }
}

public enum Languages {
    /// Whether the stored choices differ from what this run uses, so Settings offers Quit Now. Only
    /// a difference counts: choosing English on a TV whose Automatic is English changes nothing.
    /// The website language counts only when WebKit took the list at launch (`websiteSupported`);
    /// without it sites get the app's language whatever the setting says.
    public static func needsRelaunch(
        website: WebsiteLanguage, app: AppLanguage, tv: [String], available: [String], runningWebsite: String?,
        runningApp: String, websiteSupported: Bool
    ) -> Bool {
        if websiteSupported, website.effective(tv: tv) != runningWebsite { return true }
        return app.localization(available: available, tv: tv) != runningApp
    }
}
