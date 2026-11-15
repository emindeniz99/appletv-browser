import BrowserCore
import Foundation
import Testing

/// Dark Pages' Automatic (owner, 2026-11-15): a news site set to Automatic is dark at night and
/// normal by day, because the app follows the Apple TV's Appearance and the Appearance's own
/// Automatic is Dark at night. Off and On must not move with the appearance, and what older builds
/// stored (a switch) must still read as the same choice.
@Suite struct DarkPagesTests {
    @Test("Each choice in each appearance: only Automatic follows it")
    func decision() {
        let table: [(DarkPages, DesignAppearance, Bool)] = [
            (.off, .light, false), (.off, .dark, false),
            (.on, .light, true), (.on, .dark, true),
            (.automatic, .light, false), (.automatic, .dark, true),
        ]
        for (choice, appearance, dark) in table {
            #expect(choice.isDark(in: appearance) == dark, "\(choice) in \(appearance)")
        }
    }

    @Test("Settings' Automatic darkens a site with no choice of its own only while the app is Dark")
    func settingsAutomatic() {
        let site = SitePreferences(site: "news.example")
        #expect(site.darkPages(settings: .automatic) == .automatic)
        #expect(site.isDark(settings: .automatic, appearance: .dark))
        #expect(!site.isDark(settings: .automatic, appearance: .light))
    }

    @Test("A parent site's Automatic is what its subdomain's Default gives")
    func parentAutomatic() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "news.example", dark: .automatic))
        let page = URL(string: "https://world.news.example/today")
        #expect(list.resolved(for: page).darkPages(settings: .off) == .automatic)
        #expect(list.resolved(for: page, skipping: "news.example").darkPages(settings: .off) == .off)
    }

    @Test("Settings stored by older builds as a switch read as On and Off; anything unknown is Off")
    func storedSetting() {
        #expect(DarkPages(stored: NSNumber(value: true)) == .on)
        #expect(DarkPages(stored: NSNumber(value: false)) == .off)
        #expect(DarkPages(stored: true) == .on)
        #expect(DarkPages(stored: "automatic") == .automatic)
        #expect(DarkPages(stored: "on") == .on)
        #expect(DarkPages(stored: "dim") == .off)
        #expect(DarkPages(stored: nil) == .off)
    }

    @Test("A site's record from before Automatic reads the same; Automatic survives a round trip")
    func storedSiteRecord() throws {
        func read(_ json: String) throws -> SitePreferences {
            try JSONDecoder().decode(SitePreferences.self, from: Data(json.utf8))
        }
        #expect(try read(#"{"s":"news.example","d":true}"#).dark == .on)
        #expect(try read(#"{"s":"news.example","d":false}"#).dark == .off)
        #expect(try read(#"{"s":"news.example","d":"automatic"}"#).dark == .automatic)
        // A value a later build adds reads as Default for that field alone.
        let later = try read(#"{"s":"news.example","d":"sepia","u":"desktop"}"#)
        #expect(later.dark == nil && later.requestAs == .desktop)
        let record = SitePreferences(site: "news.example", dark: .automatic)
        let again = try JSONDecoder().decode(SitePreferences.self, from: JSONEncoder().encode(record))
        #expect(again == record)
    }

    @Test("A backup carries the choice; a file or suite from before Automatic restores On or Off")
    func backup() {
        let rule = try! #require(BackupSettings.rules["settings.darkPages"])
        #expect(BackupSettings.validated(.text("automatic"), rule) == .text("automatic"))
        #expect(BackupSettings.validated(.flag(true), rule) == .text("on"))
        #expect(BackupSettings.validated(.flag(false), rule) == .text("off"))
        #expect(BackupSettings.validated(.text("sepia"), rule) == nil)
        #expect(BackupSettings.value(fromStored: NSNumber(value: true), rule) == .text("on"))
        #expect(BackupSettings.value(fromStored: "automatic", rule) == .text("automatic"))
        #expect(BackupSettings.storedObject(.text("automatic"), rule) as? String == "automatic")
    }

    @Test("The page menu lists Default, Off, On and Automatic, each with its own identifier")
    func pageMenuChoices() {
        #expect(PageMenu.darkChoices == [nil, .off, .on, .automatic])
        #expect(
            PageMenuRow.dark.actions().map(\.identifier)
                == ["siteDarkPages.default", "siteDarkPages.off", "siteDarkPages.on", "siteDarkPages.automatic"])
        #expect(PageMenu.row(of: .siteDarkPages(.automatic)) == .dark)
    }
}
