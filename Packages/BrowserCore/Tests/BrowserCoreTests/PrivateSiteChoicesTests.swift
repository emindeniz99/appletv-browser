import BrowserCore
import Foundation
import Testing

/// A private tab may change any of This Site's choices, but it must leave nothing behind and must not reach
/// normal tabs: it starts from the site's saved choices, its change wins in private tabs only, the saved
/// values stay exactly as they were (they are what goes to UserDefaults), and everything goes with the last
/// private tab.
@Suite struct PrivateSiteChoicesTests {
    private func url(_ string: String) -> URL { URL(string: string)! }
    private let page = URL(string: "https://example.com/a")!

    private func saved(_ records: SitePreferences...) -> SitePreferenceList {
        SitePreferenceList(entries: records)
    }

    @Test("Precedence: a private change, else the saved choice, else Default; normal tabs see only the saved one")
    func precedence() {
        var choices = PrivateSiteChoices()
        let list = saved(SitePreferences(site: "example.com", dark: true, javaScript: false))
        // Nothing chosen privately: private tabs start from the saved choices.
        #expect(choices.resolved(for: page, saved: list, isPrivate: true).javaScript == false)
        // A private tab turns JavaScript back to Default (on) and Strict Security on.
        var record = choices.preferences(forSite: "example.com", saved: list, isPrivate: true)
        record.javaScript = nil
        record.strict = true
        choices.set(record)
        let inPrivate = choices.resolved(for: page, saved: list, isPrivate: true)
        #expect(inPrivate.allowsJavaScript, "Default chosen in a private tab must override the saved Off")
        #expect(inPrivate.isStrict)
        #expect(inPrivate.dark == true, "the fields it did not change keep the saved choice")
        let inNormal = choices.resolved(for: page, saved: list, isPrivate: false)
        #expect(!inNormal.allowsJavaScript && !inNormal.isStrict)
        // No record anywhere: Default.
        #expect(choices.resolved(for: url("https://other.test/"), saved: list, isPrivate: true).javaScript == nil)
    }

    @Test("A subdomain's own record wins field by field, private or saved, as it does for normal tabs")
    func subdomains() {
        var choices = PrivateSiteChoices()
        let list = saved(SitePreferences(site: "news.example.com", javaScript: false))
        choices.set(SitePreferences(site: "example.com", dark: true, javaScript: true))
        let news = choices.resolved(for: url("https://news.example.com/"), saved: list, isPrivate: true)
        #expect(news.javaScript == false && news.dark == true)
        // The subdomain's private record stands in for its saved one.
        choices.set(SitePreferences(site: "news.example.com", javaScript: true))
        #expect(choices.resolved(for: url("https://news.example.com/"), saved: list, isPrivate: true).allowsJavaScript)
        #expect(
            !choices.resolved(for: url("https://news.example.com/"), saved: list, isPrivate: false).allowsJavaScript)
        // Skipping the site's own record is what This Site's Default rows show: the parent's.
        let parent = choices.resolved(
            for: url("https://news.example.com/"), skipping: "news.example.com", saved: list, isPrivate: true)
        #expect(parent.dark == true)
    }

    @Test("Nothing private can be written: the type has no encoded form and the saved values are never changed")
    func neverWritten() throws {
        var choices = PrivateSiteChoices()
        let list = saved(SitePreferences(site: "example.com", dark: true))
        let off = BlockingOffSites(hosts: ["other.test"])
        let rules = SiteStyleRules(rules: [SiteStyleRule(site: "example.com", kind: .hide, text: ".ad")])
        // What the app writes to UserDefaults, with sorted keys so two encodings compare.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let before = try [encoder.encode(list), encoder.encode(off), encoder.encode(rules)]
        choices.set(SitePreferences(site: "example.com", dark: false))
        choices.setZoom(1.5, forHost: "example.com")
        choices.set(.blocking, off: true, for: page)
        _ = choices.hide(SiteStyleRule(site: "example.com", kind: .hide, text: ".banner"))
        choices.showHiddenElements(for: page, saved: rules)
        let after = try [encoder.encode(list), encoder.encode(off), encoder.encode(rules)]
        #expect(before == after)
        #expect(!((choices as Any) is any Encodable), "an Encodable session could reach disk")
    }

    @Test("When the private tabs end, every private choice goes and private tabs follow the saved ones again")
    func endsWithPrivateTabs() {
        var choices = PrivateSiteChoices()
        let list = saved(SitePreferences(site: "example.com", dark: true))
        let rules = SiteStyleRules(rules: [SiteStyleRule(site: "example.com", kind: .hide, text: ".ad")])
        choices.set(SitePreferences(site: "example.com", dark: false))
        choices.setZoom(2, forHost: "example.com")
        choices.set(.cookieBanners, off: true, for: page)
        choices.showHiddenElements(for: page, saved: rules)
        #expect(!choices.isEmpty)
        choices.end()
        #expect(choices.isEmpty)
        #expect(choices.resolved(for: page, saved: list, isPrivate: true).dark == true)
        #expect(choices.zoom(forHost: "example.com", saved: nil, isPrivate: true) == nil)
        #expect(!choices.isOff(.cookieBanners, for: page, saved: CookieBannerOffSites(), isPrivate: true))
        #expect(choices.rules(for: page, saved: rules, isPrivate: true).count == 1)
    }

    @Test("Zoom: a private zoom, or a private Default over a saved zoom, applies in private tabs only")
    func zoom() {
        var choices = PrivateSiteChoices()
        choices.setZoom(1.5, forHost: "example.com")
        #expect(choices.zoom(forHost: "example.com", saved: nil, isPrivate: true) == 1.5)
        #expect(choices.zoom(forHost: "example.com", saved: nil, isPrivate: false) == nil)
        choices.setZoom(nil, forHost: "example.com")
        #expect(choices.zoom(forHost: "example.com", saved: 2, isPrivate: true) == nil)
        #expect(choices.zoom(forHost: "example.com", saved: 2, isPrivate: false) == 2)
    }

    @Test(
        "Blocking off in a private tab covers the site and its subdomains in private tabs, and holds against the saved list"
    )
    func blockingSwitch() {
        var choices = PrivateSiteChoices()
        var off = BlockingOffSites()
        choices.set(.blocking, off: true, for: url("https://www.example.com/"))
        #expect(choices.isOff(.blocking, for: url("https://news.example.com/"), saved: off, isPrivate: true))
        #expect(!choices.isOff(.blocking, for: page, saved: off, isPrivate: false))
        #expect(!choices.isOff(.cookieBanners, for: page, saved: CookieBannerOffSites(), isPrivate: true))
        // A normal tab turning blocking off and on again leaves the private choice in force.
        off.set(true, for: page)
        choices.set(.blocking, off: false, for: page)
        #expect(!choices.isOff(.blocking, for: page, saved: off, isPrivate: true))
        #expect(choices.isOff(.blocking, for: page, saved: off, isPrivate: false))
        // A subdomain's private choice wins over its site's.
        choices.set(.blocking, off: true, for: url("https://news.example.com/"))
        #expect(choices.isOff(.blocking, for: url("https://news.example.com/"), saved: off, isPrivate: true))
        #expect(!choices.isOff(.blocking, for: url("https://shop.example.com/"), saved: off, isPrivate: true))
    }

    @Test("Hide an Element and Show Hidden Elements Again in a private tab touch private tabs only")
    func hiddenElements() {
        var choices = PrivateSiteChoices()
        let rules = SiteStyleRules(rules: [SiteStyleRule(site: "example.com", kind: .hide, text: ".ad")])
        #expect(choices.hide(SiteStyleRule(site: "example.com", kind: .hide, text: ".banner")) == .added)
        #expect(choices.rules(for: page, saved: rules, isPrivate: true).map(\.text) == [".banner", ".ad"])
        #expect(choices.rules(for: page, saved: rules, isPrivate: false).map(\.text) == [".ad"])
        #expect(choices.hide(SiteStyleRule(site: "example.com", kind: .hide, text: "a{}")) == .invalid)
        choices.showHiddenElements(for: page, saved: rules)
        #expect(choices.rules(for: page, saved: rules, isPrivate: true).isEmpty)
        #expect(choices.rules(for: page, saved: rules, isPrivate: false).count == 1)
    }

    @Test("Reset This Site in a private tab forgets only the private choices covering the site")
    func reset() {
        var choices = PrivateSiteChoices()
        let list = saved(SitePreferences(site: "example.com", dark: true))
        let rules = SiteStyleRules(rules: [SiteStyleRule(site: "example.com", kind: .hide, text: ".ad")])
        choices.set(SitePreferences(site: "example.com", dark: false))
        choices.set(SitePreferences(site: "other.test", dark: false))
        choices.setZoom(2, forHost: "news.example.com")
        choices.set(.trackingParameters, off: true, for: page)
        choices.showHiddenElements(for: page, saved: rules)
        choices.reset(site: "news.example.com", saved: rules)
        let news = url("https://news.example.com/")
        #expect(choices.resolved(for: news, saved: list, isPrivate: true).dark == true, "back to the saved choice")
        #expect(choices.zoom(forHost: "news.example.com", saved: nil, isPrivate: true) == nil)
        #expect(!choices.isOff(.trackingParameters, for: news, saved: TrackingParameterSites(), isPrivate: true))
        #expect(choices.rules(for: news, saved: rules, isPrivate: true).count == 1)
        #expect(choices.resolved(for: url("https://other.test/"), saved: list, isPrivate: true).dark == false)
    }
}
