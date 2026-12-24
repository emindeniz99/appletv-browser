import Foundation
import Testing

@testable import BrowserCore

/// Website Language and App Language must not move each other (owner, 2026-11-16): the website
/// list WebKit gets never comes from the app's language, and the app's localization never from the
/// website choice. Quit Now must show exactly when the next launch would differ from this one.
@Suite struct LanguagesTests {
    /// The TV of the owner: English, region UK.
    private let tvUK = ["en-GB"]
    private let available = ["en", "tr", "Base"]

    @Test("Automatic tells sites the TV's languages, and a choice tells them only that language")
    func websiteLanguages() {
        #expect(WebsiteLanguage.automatic.languages(tv: ["en-GB", "tr-TR"]) == ["en-GB", "tr-TR"])
        #expect(WebsiteLanguage.automatic.effective(tv: tvUK) == "en-GB")
        #expect(WebsiteLanguage.language("tr-TR").languages(tv: tvUK) == ["tr-TR"])
        #expect(WebsiteLanguage.language("tr-TR").effective(tv: tvUK) == "tr-TR")
        // A TV list the app could not read leaves WebKit to its own choice: nothing to tell it.
        #expect(WebsiteLanguage.automatic.effective(tv: []) == nil)
    }

    @Test("The stored value reads back; anything not offered is Automatic, never a tag sent to sites")
    func websiteStored() {
        for tag in WebsiteLanguage.choices {
            #expect(WebsiteLanguage(stored: WebsiteLanguage.language(tag).stored) == .language(tag))
        }
        #expect(WebsiteLanguage.automatic.stored == nil)
        #expect(WebsiteLanguage(stored: nil) == .automatic)
        #expect(WebsiteLanguage(stored: "automatic") == .automatic)
        #expect(WebsiteLanguage(stored: "tr") == .automatic)
        #expect(WebsiteLanguage(stored: "x-evil,en;q=1") == .automatic)
    }

    @Test("The offered languages: every app language, no duplicates, each a language with a region")
    func choices() {
        for language in ["en", "tr", "de", "fr", "es", "it", "pt", "nl", "ru", "ja", "ko", "zh"] {
            #expect(WebsiteLanguage.choices.contains { $0.hasPrefix(language + "-") }, "no \(language)")
        }
        #expect(Set(WebsiteLanguage.choices).count == WebsiteLanguage.choices.count)
        for tag in WebsiteLanguage.choices {
            let locale = Locale(identifier: tag)
            #expect(locale.language.languageCode != nil, "\(tag) has no language")
            #expect(locale.region != nil, "\(tag) has no region")
        }
    }

    @Test("Settings lists them by name in the menus' language, none first: the app has twelve languages")
    func order() {
        let german = Locale(identifier: "de")
        let name = { (tag: String) in german.localizedString(forIdentifier: tag) ?? tag }
        let ordered = WebsiteLanguage.ordered(named: name)
        #expect(Set(ordered) == Set(WebsiteLanguage.choices) && ordered.count == WebsiteLanguage.choices.count)
        #expect(ordered.map(name) == ordered.map(name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        // "Arabisch (Saudi-Arabien)" first in German; English and Turkish where their names fall.
        #expect(ordered.first == "ar-SA")
        #expect(ordered.firstIndex(of: "tr-TR")! > ordered.firstIndex(of: "es-ES")!)
    }

    @Test("An extension's getAcceptLanguages says what WebKit sends: the tag, then its language")
    func acceptLanguages() {
        #expect(WebsiteLanguage.acceptLanguages("tr-TR") == ["tr-TR", "tr"])
        #expect(WebsiteLanguage.acceptLanguages("en-GB") == ["en-GB", "en"])
        #expect(WebsiteLanguage.acceptLanguages("tr") == ["tr"])
    }

    @Test("App Language: a choice is that localization whatever the TV says; Automatic follows the TV")
    func appLocalization() {
        #expect(AppLanguage.language("tr").localization(available: available, tv: tvUK) == "tr")
        #expect(AppLanguage.english.localization(available: available, tv: ["tr-TR"]) == "en")
        #expect(AppLanguage.automatic.localization(available: available, tv: tvUK) == "en")
        #expect(AppLanguage.automatic.localization(available: available, tv: ["tr-TR", "en-GB"]) == "tr")
        // A TV language the app has no strings for: the next one it has.
        #expect(AppLanguage.automatic.localization(available: available, tv: ["de-DE", "tr-TR"]) == "tr")
    }

    @Test("App Language writes AppleLanguages only for a choice; Automatic leaves the TV's list")
    func appleLanguages() {
        #expect(AppLanguage.automatic.appleLanguages == nil)
        #expect(AppLanguage.language("tr").appleLanguages == ["tr"])
        #expect(AppLanguage.english.appleLanguages == ["en"])
        for choice in AppLanguage.choices(available: available) {
            #expect(AppLanguage(stored: choice.stored, available: available) == choice)
        }
        // A language this build does not have (a later build's, or a hand-edited value) is Automatic.
        #expect(AppLanguage(stored: "de", available: available) == .automatic)
        #expect(AppLanguage(stored: "Base", available: available) == .automatic)
    }

    @Test("App Language offers every localization the bundle has, so a new language needs no list in code")
    func appChoices() {
        #expect(AppLanguage.choices(available: available) == [.automatic, .language("en"), .language("tr")])
        let german = ["Base", "de", "en", "tr"]
        #expect(AppLanguage.choices(available: german).contains(.language("de")))
        #expect(AppLanguage(stored: "de", available: german) == .language("de"))
        #expect(AppLanguage.automatic.localization(available: german, tv: ["de-AT", "en-GB"]) == "de")
    }

    @Test("Quit Now shows only when the next launch would tell sites or show menus differently")
    func needsRelaunch() {
        func pending(
            _ website: WebsiteLanguage, _ app: AppLanguage, website running: String? = "en-GB",
            app runningApp: String = "en",
            supported: Bool = true
        ) -> Bool {
            Languages.needsRelaunch(
                website: website, app: app, tv: tvUK, available: available, runningWebsite: running,
                runningApp: runningApp, websiteSupported: supported)
        }
        // As launched: nothing to apply.
        #expect(!pending(.automatic, .automatic))
        // Choosing what Automatic already gives changes nothing a quit would show.
        #expect(!pending(.language("en-GB"), .english))
        // Each setting on its own asks for the quit.
        #expect(pending(.language("tr-TR"), .automatic))
        #expect(pending(.automatic, .language("tr")))
        // Back to what is running: the offer goes again.
        #expect(!pending(.language("tr-TR"), .automatic, website: "tr-TR"))
        // Without the override WebKit ignores the website choice, so a quit would not apply it.
        #expect(!pending(.language("tr-TR"), .automatic, website: nil, supported: false))
        #expect(pending(.language("tr-TR"), .language("tr"), website: nil, supported: false))
    }

    @Test(
        "A language's own name takes its capital from its own alphabet, whatever the menus' language",
        arguments: [
            ("it", "Italiano"), ("tr", "Türkçe"), ("de", "Deutsch"), ("pt-BR", "Português (Brasil)"),
            ("ru", "Русский"), ("ja", "日本語"),
            // Azerbaijani has the dotted capital too: its "i" becomes "İ", as in Turkish.
            ("az", "Azərbaycan"), ("id", "Indonesia"),
        ])
    func ownNames(code: String, name: String) {
        #expect(AppLanguage.ownName(of: code) == name)
    }
}
