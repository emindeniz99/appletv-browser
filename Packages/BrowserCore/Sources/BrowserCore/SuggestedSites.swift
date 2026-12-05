//
//  SuggestedSites.swift
//  BrowserCore
//
//  Well-known sites worth opening on a TV (docs/research/2026-12-05-start-page-suggested-sites.md;
//  owner, 2026-12-06). One list, in order: a new profile gets the first `starterCount` as its
//  favourites, and the start page's Suggested Sites shelf shows the rest of the list, less any
//  site that is a favourite, until the profile hides it. Guest keeps no favourites, so its shelf
//  is the whole list. Most of them have no Apple TV app, which is where a browser earns its
//  place; each was opened in the tvOS 27.2 simulator on 2026-12-06 before it went in.
//
//  The sites are well known and named here on purpose (AGENTS.md allows those). Keeping the list
//  current: run the research note's `tvos_apps.py` and open each site again, every six months.
//

import Foundation

public enum SuggestedSites {
    /// One site: the name its tile shows and the address it opens.
    public struct Site: Equatable, Sendable {
        public let name: String
        public let url: URL
        /// Wikipedia is one site in many languages: a favourite on any `*.wikipedia.org` is it.
        let anyLanguage: Bool

        /// Nil only for an address that does not parse; every one below does (`SuggestedSitesTests`).
        init?(_ name: String, _ address: String, anyLanguage: Bool = false) {
            guard let url = URL(string: address) else { return nil }
            self.name = name
            self.url = url
            self.anyLanguage = anyLanguage
        }

        /// Whether `url` is this site: the same host, `www.` aside, or any language of Wikipedia.
        public func matches(_ url: URL) -> Bool {
            guard let host = Self.bareHost(url), let mine = Self.bareHost(self.url) else { return false }
            if host == mine { return true }
            return anyLanguage && host.hasSuffix(".wikipedia.org")
        }

        static func bareHost(_ url: URL) -> String? {
            guard let host = url.host()?.lowercased() else { return nil }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }

    /// How many of the list a new profile gets as favourites (owner, 2026-12-06: about eight).
    public static let starterCount = 8

    /// The Wikipedia each of the app's twelve languages opens (docs/localization.md); any other
    /// language opens the English one. Brazilian Portuguese reads `pt`, Simplified Chinese `zh`.
    static let wikipediaLanguages: Set<String> = [
        "en", "tr", "de", "fr", "es", "it", "pt", "nl", "ru", "ja", "ko", "zh",
    ]

    /// The Wikipedia host for `language`, an app localization such as `de`, `pt-BR` or `zh-Hans`.
    static func wikipediaHost(language: String?) -> String {
        let code =
            (language ?? "en").lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first
            .map(String.init) ?? "en"
        return "\(wikipediaLanguages.contains(code) ? code : "en").wikipedia.org"
    }

    /// The whole list, in order, for the app's language. The first `starterCount` are the
    /// starters: sites that play here and need no sign-in.
    public static func all(language: String?) -> [Site] {
        [
            Site("YouTube", "https://www.youtube.com/"),
            Site("Google", "https://www.google.com/"),
            Site("Wikipedia", "https://\(wikipediaHost(language: language))/", anyLanguage: true),
            Site("Internet Archive", "https://archive.org/details/movies"),
            Site("Radio Garden", "https://radio.garden/"),
            Site("Windy", "https://www.windy.com/"),
            Site("Flightradar24", "https://www.flightradar24.com/"),
            Site("Lichess TV", "https://lichess.org/tv"),
            // The shelf's own: they need a sign-in for the best of them, or nag for one.
            Site("Google Photos", "https://photos.google.com/"),
            Site("TikTok", "https://www.tiktok.com/explore"),
            Site("Google Arts & Culture", "https://artsandculture.google.com/"),
            Site("Reddit", "https://www.reddit.com/"),
            Site("Khan Academy", "https://www.khanacademy.org/"),
        ].compactMap(\.self)
    }

    /// What a new profile gets as its favourites.
    public static func starters(language: String?) -> [Site] {
        Array(all(language: language).prefix(starterCount))
    }

    /// Whether a profile's library gets the starters now: once per profile, only into an empty
    /// library (a profile that came with bookmarks, from iCloud or a backup, keeps them as they
    /// are), and never in Guest, which keeps no favourites.
    public static func seedsStarters(alreadySeeded: Bool, hasBookmarks: Bool, isGuest: Bool) -> Bool {
        !alreadySeeded && !hasBookmarks && !isGuest
    }

    /// The Suggested Sites shelf: the list, less every site that is a favourite, in the list's
    /// order; nothing once the profile hid the shelf.
    public static func shelf(_ sites: [Site], favorites: [URL], isShown: Bool) -> [Site] {
        guard isShown else { return [] }
        return sites.filter { site in !favorites.contains { site.matches($0) } }
    }
}
