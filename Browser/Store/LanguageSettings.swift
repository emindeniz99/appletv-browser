//
//  LanguageSettings.swift
//  Browser
//
//  Settings > General > Website Language and App Language (`Languages` in BrowserCore). Both are
//  the TV's, not a profile's: WebKit takes the website list once per launch for every process, and
//  the system picks the app's localization once per launch. So they live in the device's suite,
//  take effect at the next launch, and Settings offers Quit Now while they differ from what this
//  run uses (`QuitToApply`).
//
//  App Language also writes the app's `AppleLanguages` in the standard suite, the one place the
//  system reads it (docs/storage.md, Files). Website Language reaches WebKit through
//  `WebKitRuntime.overrideLanguages` at launch, which keeps the app's `AppleLanguages` from
//  reaching sites.
//

import BrowserCore
import Foundation
import Observation

@MainActor @Observable
final class LanguageSettings {
    /// Made at its first read, which is `applyAtLaunch`'s: right after the stored data reaches this
    /// build's format and before WebKit launches any process.
    static let shared = LanguageSettings()

    @ObservationIgnored private let device: UserDefaults

    var websiteLanguage: WebsiteLanguage {
        didSet { store(websiteLanguage.stored, forKey: Keys.websiteLanguage) }
    }
    var appLanguage: AppLanguage {
        didSet {
            store(appLanguage.stored, forKey: Keys.appLanguage)
            // Read by the system at the next launch only.
            if let languages = appLanguage.appleLanguages {
                UserDefaults.standard.set(languages, forKey: Self.appleLanguagesKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.appleLanguagesKey)
            }
        }
    }

    /// The TV's languages (Settings > General > Apple TV Languages), first one first, from the
    /// global domain: the app's own `AppleLanguages` holds App Language's choice.
    let tvLanguages: [String]
    /// The language sites get in this run; nil when WebKit took no list (`websiteSupported`).
    let runningWebsite: String?
    /// The localization the menus show in this run.
    let runningApp: String
    /// Whether WebKit took the website list at launch. Without it Website Language is dimmed.
    let websiteSupported: Bool

    enum Keys {
        static let websiteLanguage = "settings.websiteLanguage"
        static let appLanguage = "settings.appLanguage"
    }

    static let appleLanguagesKey = "AppleLanguages"

    private init(device: UserDefaults, tvLanguages: [String], runningWebsite: String?, websiteSupported: Bool) {
        self.device = device
        self.tvLanguages = tvLanguages
        self.runningWebsite = runningWebsite
        self.websiteSupported = websiteSupported
        runningApp = Bundle.main.preferredLocalizations.first ?? "en"
        websiteLanguage = WebsiteLanguage(stored: device.string(forKey: Keys.websiteLanguage))
        appLanguage = AppLanguage(stored: device.string(forKey: Keys.appLanguage), available: Bundle.main.localizations)
    }

    /// At launch, before WebKit launches any process: tells WebKit the website language and keeps
    /// what this run uses (`shared`).
    static func applyAtLaunch() {
        let languages = shared
        Diagnostics.log(
            .launch,
            "Languages: websites \(languages.runningWebsite ?? "the app's (no override)"), menus \(languages.runningApp)"
        )
    }

    /// Reads the TV's languages and the stored choices, and hands WebKit the website list.
    private convenience init() {
        let device = ProfileStorage.device
        let tv =
            CFPreferencesCopyAppValue(Self.appleLanguagesKey as CFString, kCFPreferencesAnyApplication) as? [String]
            ?? []
        let languages = WebsiteLanguage(stored: device.string(forKey: Keys.websiteLanguage)).languages(tv: tv)
        let supported = !languages.isEmpty && WebKitRuntime.overrideLanguages(languages)
        self.init(
            device: device, tvLanguages: tv, runningWebsite: supported ? languages.first : nil,
            websiteSupported: supported)
    }

    /// Whether a quit and reopen would change what sites are told or what the menus show.
    var needsRelaunch: Bool {
        Languages.needsRelaunch(
            website: websiteLanguage, app: appLanguage, tv: tvLanguages, available: Bundle.main.localizations,
            runningWebsite: runningWebsite, runningApp: runningApp, websiteSupported: websiteSupported)
    }

    /// What an extension's `i18n.getAcceptLanguages` answers: what sites are told in this run.
    var acceptLanguages: [String] {
        WebsiteLanguage.acceptLanguages(runningWebsite ?? Locale.preferredLanguages.first ?? "en")
    }

    /// Website Language's choices with their names in the menus' language: Automatic names the
    /// TV's language.
    var websiteChoices: [(String, WebsiteLanguage)] {
        let automatic = WebsiteLanguage.automatic.effective(tv: tvLanguages).map(Self.name)
        let automaticName =
            automatic.map { String(localized: "Automatic: \($0)", comment: "Website Language: the TV's language") }
            ?? String(localized: "Automatic")
        // The app's own languages first, as `choices` lists them; the rest by name.
        let named = WebsiteLanguage.choices.map { (Self.name($0), WebsiteLanguage.language($0)) }
        let rest = named.dropFirst(3).sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
        return [(automaticName, .automatic)] + named.prefix(3) + rest
    }

    /// App Language's choices: Automatic, then each language in itself, so it reads whatever the
    /// menus show now, in the order of those names ("Deutsch", "English", "Türkçe").
    var appChoices: [(String, AppLanguage)] {
        let available = Bundle.main.localizations
        let automatic = AppLanguage.automatic.localization(available: available, tv: tvLanguages)
        let named = AppLanguage.choices(available: available).compactMap { choice -> (String, AppLanguage)? in
            guard let code = choice.stored else { return nil }
            return (Self.ownName(code), choice)
        }
        let name = String(localized: "Automatic: \(Self.ownName(automatic))", comment: "App Language: the TV's")
        return [(name, .automatic)] + named.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    /// `tag` named in the menus' language ("English (United Kingdom)").
    private static func name(_ tag: String) -> String {
        Locale.current.localizedString(forIdentifier: tag) ?? tag
    }

    /// A language named in itself ("Türkçe"), with its script or region when the localization
    /// names one ("Português (Brasil)", "中文（简体）").
    private static func ownName(_ code: String) -> String {
        (Locale(identifier: code).localizedString(forIdentifier: code) ?? code).localizedCapitalized
    }

    private func store(_ value: String?, forKey key: String) {
        if let value { device.set(value, forKey: key) } else { device.removeObject(forKey: key) }
    }
}
