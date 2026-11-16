import BrowserCore
import Foundation
import Testing

/// This Site is where a user fixes one site without touching the others: ask YouTube for its desktop page,
/// keep one site dark, stop a site's pop-ups. A choice must reach that site and its subdomains and nothing else,
/// win over Settings (and over the built-in exceptions, or the user could never undo them), stay within its
/// share of UserDefaults, and go entirely when the user resets the site.
@Suite struct SitePreferencesTests {
    private func url(_ string: String) -> URL { URL(string: string)! }

    @Test("A site's choice covers www and its subdomains, never a look-alike host")
    func covering() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "Example.com", dark: .on))
        #expect(list.resolved(for: url("https://www.example.com/a")).dark == .on)
        #expect(list.resolved(for: url("https://news.example.com/")).dark == .on)
        #expect(list.resolved(for: url("https://notexample.com/")).dark == nil)
        #expect(list.resolved(for: url("https://example.com.evil.test/")).dark == nil)
        #expect(list.resolved(for: url("about:blank")).dark == nil)
        #expect(list.resolved(for: nil).dark == nil)
    }

    @Test("A subdomain's own choice wins over its site's, field by field")
    func mostSpecificWins() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "example.com", requestAs: .iPad, dark: .on))
        list.set(SitePreferences(site: "news.example.com", dark: .off))
        let news = list.resolved(for: url("https://news.example.com/"))
        #expect(news.dark == .off)
        #expect(news.requestAs == .iPad)
        #expect(list.resolved(for: url("https://shop.example.com/")).dark == .on)
    }

    @Test("Default for a subdomain means what its site chose, not Settings")
    func defaultInherits() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "example.com", dark: .on))
        list.set(SitePreferences(site: "news.example.com", dark: .off))
        let page = url("https://news.example.com/")
        #expect(list.resolved(for: page, skipping: "news.example.com").dark == .on)
        #expect(list.resolved(for: page, skipping: "example.com").dark == .off)
    }

    @Test("Request As: the site's choice, else Settings with the built-in exceptions")
    func requestAs() {
        let youtube = url("https://www.youtube.com/watch?v=1")
        let none = SitePreferences(site: "youtube.com")
        // No choice: Settings' Desktop becomes iPhone on YouTube, the built-in exception.
        #expect(none.userAgent(settings: .desktop, for: youtube) == .iPhone)
        #expect(none.userAgent(settings: .iPad, for: youtube) == .iPad)
        // The site's choice beats both, so the exception can be undone for one site.
        let desktop = SitePreferences(site: "youtube.com", requestAs: .desktop)
        #expect(desktop.userAgent(settings: .iPad, for: youtube) == .desktop)
        let appleTV = SitePreferences(site: "youtube.com", requestAs: .appleTV)
        #expect(appleTV.userAgent(settings: .desktop, for: youtube).userAgent == nil)
    }

    @Test("Dark: the site's choice beats Settings; Default follows it")
    func dark() {
        #expect(SitePreferences(site: "a.test", dark: .on).isDark(settings: .off, appearance: .light))
        #expect(!SitePreferences(site: "a.test", dark: .off).isDark(settings: .on, appearance: .dark))
        #expect(SitePreferences(site: "a.test").isDark(settings: .on, appearance: .light))
        #expect(!SitePreferences(site: "a.test").isDark(settings: .off, appearance: .dark))
        // Automatic on the site wins over Settings' On by day, and over Off at night.
        #expect(!SitePreferences(site: "a.test", dark: .automatic).isDark(settings: .on, appearance: .light))
        #expect(SitePreferences(site: "a.test", dark: .automatic).isDark(settings: .off, appearance: .dark))
    }

    @Test("Autoplay allowed and JavaScript on are the defaults, so they are never stored")
    func defaultsAreNotStored() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "a.test", autoplay: true, javaScript: true))
        #expect(list.entries.isEmpty)
        list.set(SitePreferences(site: "a.test", autoplay: false, javaScript: false))
        #expect(list.entries.count == 1)
        #expect(!list.resolved(for: url("https://a.test/")).allowsAutoplay)
        #expect(!list.resolved(for: url("https://a.test/")).allowsJavaScript)
        #expect(SitePreferences(site: "b.test").allowsJavaScript)
        // Setting every field back to its default forgets the site.
        list.set(SitePreferences(site: "a.test"))
        #expect(list.entries.isEmpty)
    }

    @Test("Changing a site makes it the newest; the list keeps one record per site")
    func order() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "a.test", dark: .on))
        list.set(SitePreferences(site: "b.test", pointer: .smartFocus))
        var a = list.preferences(forSite: "a.test")
        a.popups = .block
        list.set(a)
        #expect(list.sites == ["a.test", "b.test"])
        #expect(list.preferences(forSite: "a.test") == SitePreferences(site: "a.test", dark: .on, popups: .block))
        #expect(list.preferences(forSite: "c.test") == SitePreferences(site: "c.test"))
    }

    @Test("Reset This Site forgets the site and the parent sites whose choices it showed")
    func reset() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "example.com", dark: .on))
        list.set(SitePreferences(site: "news.example.com", pointer: .smartFocus))
        list.set(SitePreferences(site: "other.test", javaScript: false))
        list.removeAll(covering: "news.example.com")
        #expect(list.sites == ["other.test"])
        #expect(list.resolved(for: url("https://news.example.com/")) == SitePreferences(site: "news.example.com"))
    }

    @Test("A record stays small, and past the share the site changed longest ago goes")
    func budget() throws {
        let full = SitePreferences(
            site: "example.com", requestAs: .iPhone, dark: .on, pointer: .smartFocus, autoplay: false, popups: .block,
            javaScript: false)
        #expect(try JSONEncoder().encode(full).count <= 100)
        #expect(try JSONEncoder().encode(SitePreferences(site: "example.com", dark: .on)).count <= 32)
        var list = SitePreferenceList()
        for n in 0..<(DefaultsBudget.sitePreferences.maxItems + 50) {
            list.set(
                SitePreferences(
                    site: "site\(n).example.org", requestAs: .iPad, dark: .on, pointer: .pointer, popups: .allow))
        }
        #expect(list.entries.count <= DefaultsBudget.sitePreferences.maxItems)
        #expect(try JSONEncoder().encode(list.entries).count <= DefaultsBudget.sitePreferences.maxBytes)
        #expect(list.sites.first == "site249.example.org")
        #expect(!list.sites.contains("site0.example.org"))
        // 200 sites with one choice each, the common case, all fit.
        var common = SitePreferenceList()
        for n in 0..<200 { common.set(SitePreferences(site: "site\(n).example", dark: .on)) }
        #expect(common.entries.count == 200)
    }

    /// Pointer Mode's "scroll" left the app on 2026-11-14. Decoded strictly, one record holding
    /// it failed the whole list, and every site lost its choices; an unknown value must cost that
    /// one field only, and an unreadable record only itself.
    @Test("An unknown value reads as Default for its field alone, and the other sites keep their choices")
    func unknownValues() throws {
        let stored = #"""
            {"entries":[
              {"s":"a.test","d":true,"u":"iPhone"},
              {"s":"b.test","p":"scroll","w":"block","j":false},
              {"s":"c.test","p":"pointer","r":"someday","m":"keepPlaying","v":"hologram"},
              {"d":true},
              {"s":"d.test","u":"desktop"},
              {"s":"e.test","p":"cursor","t":150}
            ]}
            """#
        let list = try JSONDecoder().decode(SitePreferenceList.self, from: Data(stored.utf8))
        #expect(
            list.sites == ["a.test", "b.test", "c.test", "d.test", "e.test"],
            "a record without a site is left out alone")
        #expect(list.preferences(forSite: "a.test") == SitePreferences(site: "a.test", requestAs: .iPhone, dark: .on))
        #expect(
            list.preferences(forSite: "b.test") == SitePreferences(site: "b.test", popups: .block, javaScript: false),
            "the unknown Pointer Mode is Default; Pop-ups and JavaScript keep their choices")
        #expect(
            list.preferences(forSite: "c.test")
                == SitePreferences(site: "c.test", pointer: .pointer, tabSwitch: .keepPlaying),
            "an unknown referrer and player read as Default")
        #expect(list.preferences(forSite: "d.test").requestAs == .desktop)
        // "cursor" is what Pointer was stored as before 2026-11-16. The suites were migrated
        // (`StoreStep.pointerModeRenamed`); in a backup or an iCloud value it is dropped.
        #expect(
            list.preferences(forSite: "e.test") == SitePreferences(site: "e.test", textSize: 150),
            "the old \"cursor\" reads as Default; Text Size keeps its choice")
    }

    @Test("A stored list reads back the same")
    func roundTrip() throws {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "a.test", requestAs: .appleTV, pointer: .smartFocus, popups: .allow))
        let data = try JSONEncoder().encode(list)
        #expect(try JSONDecoder().decode(SitePreferenceList.self, from: data) == list)
    }
}

/// Settings > Website Settings lists every site the user changed anything for, wherever the choice is kept, so
/// a setting made months ago on a page long closed can still be found and undone.
@Suite struct WebsiteSettingsIndexTests {
    @Test("One item per site from every list, with what each has, sorted by name")
    func items() {
        var preferences = SitePreferenceList()
        preferences.set(SitePreferences(site: "b.test", requestAs: .desktop, javaScript: false))
        let items = WebsiteSettingsIndex.items(
            preferences: preferences, zooms: ["www.B.test", "c.test"], blockingOff: ["a.test"],
            bannersOff: ["a.test"], parametersKept: [], siteRules: ["d.test", "d.test"])
        #expect(items.map(\.site) == ["a.test", "b.test", "c.test", "d.test"])
        #expect(items[0].kinds == [.blockingOff, .bannersOff])
        #expect(items[1].kinds == [.zoom, .requestAs, .javaScript])
        #expect(items[2].kinds == [.zoom])
        #expect(items[3].kinds == [.siteRules])
    }

    @Test("A site with nothing set is not listed")
    func empty() {
        #expect(
            WebsiteSettingsIndex.items(
                preferences: SitePreferenceList(), zooms: [], blockingOff: [], bannersOff: [], parametersKept: [],
                siteRules: []
            ).isEmpty)
    }

    @Test("A listed site has an address the per-site lists answer for")
    func address() {
        let address = WebsiteSettingsIndex.url(forSite: "news.example.com")
        #expect(address?.absoluteString == "https://news.example.com/")
        #expect(BlockingOffSites.site(of: address) == "news.example.com")
        #expect(WebsiteSettingsIndex.url(forSite: "") == nil)
    }
}

/// Clear Site Data must take this site's cookies and storage, which WebKit files under the registrable domain,
/// and leave every other site signed in.
@Suite struct SiteDataMatchTests {
    @Test("The site, its parent domain and its subdomains match; other sites do not")
    func matching() {
        #expect(SiteDataMatch.matches(displayName: "example.com", site: "example.com"))
        #expect(SiteDataMatch.matches(displayName: "example.com", site: "news.example.com"))
        #expect(SiteDataMatch.matches(displayName: "cdn.example.com", site: "example.com"))
        #expect(!SiteDataMatch.matches(displayName: "notexample.com", site: "example.com"))
        #expect(!SiteDataMatch.matches(displayName: "example.com.evil.test", site: "example.com"))
        #expect(!SiteDataMatch.matches(displayName: "", site: "example.com"))
    }
}

/// Autoplay > Block stops a page from starting media by itself, but a click on the page's own play button
/// must still play: the browser's clicks are synthetic, so WebKit cannot tell them apart and the app decides.
@Suite struct AutoplayGuardTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("Blocked: a start with no recent click is paused")
    func pausesAutoplay() {
        #expect(
            AutoplayGuard.shouldPause(event: "play", isPlaying: true, allowsAutoplay: false, lastGesture: nil, now: now)
        )
        #expect(
            AutoplayGuard.shouldPause(
                event: "play", isPlaying: true, allowsAutoplay: false,
                lastGesture: now.addingTimeInterval(-AutoplayGuard.userActivationWindow - 1), now: now))
    }

    @Test("Blocked: a start right after a click or a media command plays")
    func clickPlays() {
        #expect(
            !AutoplayGuard.shouldPause(
                event: "play", isPlaying: true, allowsAutoplay: false, lastGesture: now.addingTimeInterval(-0.5),
                now: now))
    }

    @Test("Allowed, or a report that is not a start, is left alone")
    func leftAlone() {
        #expect(
            !AutoplayGuard.shouldPause(event: "play", isPlaying: true, allowsAutoplay: true, lastGesture: nil, now: now)
        )
        #expect(
            !AutoplayGuard.shouldPause(
                event: "pause", isPlaying: false, allowsAutoplay: false, lastGesture: nil, now: now))
        // "playing" follows buffering, often seconds after the click; only "play" is judged.
        #expect(
            !AutoplayGuard.shouldPause(
                event: "playing", isPlaying: true, allowsAutoplay: false, lastGesture: nil, now: now))
        #expect(
            !AutoplayGuard.shouldPause(
                event: "timeupdate", isPlaying: true, allowsAutoplay: false, lastGesture: nil, now: now))
    }
}

/// Strict Security and the referrer are for sites the owner distrusts or does not want told where he came from.
/// They must reach the site's subdomains like every other choice, cost nothing when left at Default, show in
/// Website Settings so they can be found and undone, and send exactly the header the choice names.
@Suite struct SitePrivacyChoiceTests {
    private func url(_ string: String) -> URL { URL(string: string)! }

    @Test("Strict Security and the referrer cover subdomains, and a subdomain's own choice wins")
    func covering() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "example.com", strict: true, referrer: .omitted))
        list.set(SitePreferences(site: "news.example.com", referrer: .origin))
        let news = list.resolved(for: url("https://news.example.com/a"))
        #expect(news.isStrict)
        #expect(news.referrer == .origin)
        let shop = list.resolved(for: url("https://shop.example.com/"))
        #expect(shop.referrer == .omitted)
        #expect(!list.resolved(for: url("https://other.test/")).isStrict)
        #expect(list.resolved(for: url("https://other.test/")).referrer == nil)
    }

    @Test("Strict off is what Default means, so it is not stored; a referrer choice is")
    func normalized() throws {
        #expect(SitePreferences(site: "example.com", strict: false).isEmpty)
        #expect(!SitePreferences(site: "example.com", strict: true).isEmpty)
        #expect(!SitePreferences(site: "example.com", referrer: .omitted).isEmpty)
        let json = String(
            decoding: try JSONEncoder().encode(SitePreferences(site: "a.com", strict: true, referrer: .omitted)),
            as: UTF8.self)
        #expect(json.contains(#""x":true"#) && json.contains(#""r":"none""#))
        // A record with every field still fits far inside one item of the share.
        let full = SitePreferences(
            site: "a-rather-long-subdomain.example-site.com", requestAs: .desktop, dark: .on, pointer: .smartFocus,
            autoplay: false, popups: .block, javaScript: false, strict: true, referrer: .origin)
        #expect(try JSONEncoder().encode(full).count < DefaultsBudget.sitePreferences.maxItemBytes / 2)
    }

    @Test("Origin Only sends the page's origin with a slash; None sends an empty override; non-web pages keep WebKit's")
    func header() {
        #expect(
            SiteReferrer.origin.header(for: url("https://www.example.com/path?q=secret#f"))
                == "https://www.example.com/")
        #expect(SiteReferrer.origin.header(for: url("http://127.0.0.1:8590/referrer")) == "http://127.0.0.1:8590/")
        #expect(SiteReferrer.omitted.header(for: url("https://example.com/a")) == "")
        #expect(SiteReferrer.origin.header(for: url("about:blank")) == nil)
        #expect(SiteReferrer.origin.header(for: nil) == nil)
    }

    @Test("Website Settings lists a site whose only choice is Strict Security or the referrer")
    func listed() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "strict.test", strict: true))
        list.set(SitePreferences(site: "quiet.test", referrer: .omitted))
        let items = WebsiteSettingsIndex.items(
            preferences: list, zooms: [], blockingOff: [], bannersOff: [], parametersKept: [], siteRules: [])
        #expect(items.map(\.site) == ["quiet.test", "strict.test"])
        #expect(items.first { $0.site == "strict.test" }?.kinds == [.strict])
        #expect(items.first { $0.site == "quiet.test" }?.kinds == [.referrer])
    }
}
