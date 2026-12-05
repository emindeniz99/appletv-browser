import Foundation
import Testing

@testable import BrowserCore

/// The suggested sites (owner, 2026-12-06): one list whose first eight are a new profile's
/// favourites and whose rest is the start page's Suggested Sites shelf until it is hidden; Guest's
/// shelf is the whole list. Each site was checked in the simulator before it went in.
@Suite struct SuggestedSitesTests {
    private let sites = SuggestedSites.all(language: "en")

    @Test("The list holds the sites the owner chose, starters first, each over https")
    func list() {
        #expect(
            SuggestedSites.starters(language: "en").map(\.name) == [
                "YouTube", "Google", "Wikipedia", "Internet Archive", "Radio Garden", "Windy", "Flightradar24",
                "Lichess TV",
            ])
        #expect(
            sites.dropFirst(SuggestedSites.starterCount).map(\.name) == [
                "Google Photos", "TikTok", "Google Arts & Culture", "Reddit", "Khan Academy",
            ])
        for site in sites {
            #expect(site.url.scheme == "https", "\(site.name) opens over https")
        }
        // Two entries for one site would show a tile twice, or one tile for two sites.
        #expect(Set(sites.compactMap { SuggestedSites.Site.bareHost($0.url) }).count == sites.count)
        #expect(Set(sites.map(\.name)).count == sites.count)
        #expect(sites.count <= StartPageShelf.suggestedSites.limit, "Guest's shelf shows the whole list")
    }

    @Test("Wikipedia opens in the app's language, one of its twelve, and in English for any other")
    func wikipediaLanguage() {
        let host = { (language: String?) in
            SuggestedSites.all(language: language).first { $0.name == "Wikipedia" }?.url.host()
        }
        #expect(host("de") == "de.wikipedia.org")
        #expect(host("pt-BR") == "pt.wikipedia.org")
        #expect(host("zh-Hans") == "zh.wikipedia.org")
        #expect(host("tr") == "tr.wikipedia.org")
        #expect(host("sv") == "en.wikipedia.org", "a language the app does not ship")
        #expect(host(nil) == "en.wikipedia.org")
        #expect(SuggestedSites.wikipediaLanguages.count == 12)
    }

    @Test("A new profile is seeded once, only when empty, and never in Guest")
    func seeding() {
        #expect(SuggestedSites.seedsStarters(alreadySeeded: false, hasBookmarks: false, isGuest: false))
        // An existing profile keeps the favourites it has: the flag is set once it was seeded.
        #expect(!SuggestedSites.seedsStarters(alreadySeeded: true, hasBookmarks: false, isGuest: false))
        // A profile that arrived with bookmarks (a restored backup, an iCloud copy) keeps them.
        #expect(!SuggestedSites.seedsStarters(alreadySeeded: false, hasBookmarks: true, isGuest: false))
        // Guest keeps no favourites; it gets the whole list as the shelf instead.
        #expect(!SuggestedSites.seedsStarters(alreadySeeded: false, hasBookmarks: false, isGuest: true))
    }

    @Test("The shelf leaves out every site that is a favourite, keeps the list's order, and hides")
    func shelf() {
        let starters = SuggestedSites.starters(language: "en").map(\.url)
        // A seeded profile sees the rest of the list.
        #expect(
            SuggestedSites.shelf(sites, favorites: starters, isShown: true).map(\.name)
                == sites.dropFirst(SuggestedSites.starterCount).map(\.name))
        // Guest, with no favourites, sees all of it.
        #expect(SuggestedSites.shelf(sites, favorites: [], isShown: true) == sites)
        // A favourite of the same site under another address still counts: `www.`, a path, and
        // Wikipedia in another language.
        let own = [
            URL(string: "https://tiktok.com/@someone")!, URL(string: "https://de.wikipedia.org/wiki/Fernsehen")!,
            URL(string: "https://www.reddit.com/r/aww/")!,
        ]
        let names = SuggestedSites.shelf(sites, favorites: own, isShown: true).map(\.name)
        #expect(!names.contains("TikTok") && !names.contains("Wikipedia") && !names.contains("Reddit"))
        // Google is not Google Photos: one host's favourite leaves the other suggested.
        let google = SuggestedSites.shelf(sites, favorites: [URL(string: "https://www.google.com/")!], isShown: true)
        #expect(!google.map(\.name).contains("Google") && google.map(\.name).contains("Google Photos"))
        // Hidden from the held menu: nothing, whatever the favourites.
        #expect(SuggestedSites.shelf(sites, favorites: [], isShown: false).isEmpty)
    }

    @Test("A seeded profile merged with a copy of the same starters keeps one of each")
    func mergeKeepsOneOfEach() {
        // A profile made on a second Apple TV is seeded before iCloud's copy of the same profile
        // arrives; iCloud's first contact and a backup's Merge go through the restore's plan, which
        // must not add the starters twice.
        let starters = SuggestedSites.starters(language: "en").map {
            BackupBookmark(title: $0.name, url: $0.url, isFavorite: true, dateAdded: Date(timeIntervalSince1970: 1))
        }
        var here = BackupContents()
        here.bookmarks = starters
        var file = BackupContents()
        file.bookmarks =
            starters.map {
                var copy = $0
                copy.id = UUID()
                return copy
            }
            + [
                BackupBookmark(
                    title: "Mine", url: URL(string: "https://mine.example/")!, isFavorite: true, dateAdded: Date())
            ]
        let plan = ProfileBackup.plan(file, current: here, sections: [.bookmarks], mode: .merge)
        #expect(plan.bookmarks?.count == starters.count + 1)
        #expect(plan.report[.bookmarks]?.added == 1 && plan.report[.bookmarks]?.kept == starters.count)
    }
}
