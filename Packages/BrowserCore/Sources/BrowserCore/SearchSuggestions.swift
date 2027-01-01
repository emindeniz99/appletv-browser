//
//  SearchSuggestions.swift
//  BrowserCore
//
//  Search suggestions while the user types in the address bar. They are on unless the user
//  turns them off, in private tabs too (owner, 2026-12-05), and each keystroke goes only to the
//  search engine the user picked: typing is what the person would send that engine anyway when
//  they press Search. `SuggestionThrottle` caps how often an engine is asked.
//

import Foundation

extension SearchEngine {
    /// The engine's own public suggestion endpoint for `query`, or nil when the engine has
    /// none. Every endpoint here answers in the OpenSearch format, `["query", ["a", "b"]]`.
    public func suggestionURL(for query: String) -> URL? {
        let q = query.addingPercentEncoding(withAllowedCharacters: .browserQueryAllowed) ?? query
        let string: String
        switch self {
        // Startpage has no public OpenSearch suggestion endpoint (osuggestions answered empty,
        // 2026-11-07), so it gets none.
        case .startpage: return nil
        case .google: string = "https://suggestqueries.google.com/complete/search?client=firefox&q=\(q)"
        case .duckDuckGo: string = "https://duckduckgo.com/ac/?q=\(q)&type=list"
        case .bing: string = "https://www.bing.com/osjson.aspx?query=\(q)"
        case .brave: string = "https://search.brave.com/api/suggest?q=\(q)"
        case .ecosia: string = "https://ac.ecosia.org/autocomplete?q=\(q)&type=list"
        case .yahoo: string = "https://search.yahoo.com/sugg/os?command=\(q)&output=fxjson"
        }
        return URL(string: string)
    }
}

public enum SearchSuggestions {
    /// The setting's value until the user changes it: on (owner, 2026-12-05). What is typed goes
    /// to the chosen engine anyway when the person searches; the suggestions only send it sooner.
    /// A profile that turned the setting off keeps its stored `false`.
    public static let enabledByDefault = true

    /// Shorter input says too little to be worth a request.
    public static let minimumQueryLength = 2

    /// The request to send for `query`, or nil when nothing may leave the device: suggestions
    /// are off, the input is too short, it is an address rather than a search, or the engine has
    /// no suggestion endpoint. A private tab asks as a normal one does (owner, 2026-12-05): its
    /// search would send the same words to the same engine. `isPrivate` stays in the signature so
    /// each caller states the tab and the tests pin the rule; the request is the same, without
    /// cookies, either way.
    public static func request(for query: String, engine: any WebSearch, enabled: Bool, isPrivate: Bool)
        -> URLRequest?
    {
        guard enabled else { return nil }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= minimumQueryLength,
            URLResolver.url(from: text, engine: engine) == engine.searchURL(for: text),
            let url = engine.suggestionURL(for: text)
        else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 3)
        request.httpShouldHandleCookies = false
        return request
    }

    /// The suggestions in an OpenSearch response, or none when the body is anything else.
    public static func parse(_ data: Data, limit: Int = 6) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [Any], json.count > 1,
            let list = json[1] as? [Any]
        else { return [] }
        return Array(list.compactMap { $0 as? String }.filter { !$0.isEmpty }.prefix(limit))
    }
}

/// A site of the person's own that matches what the search screen holds: a bookmark or a visited page.
public struct SiteMatch: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var url: URL
    public var isBookmark: Bool

    public init(id: UUID, title: String, url: URL, isBookmark: Bool) {
        self.id = id
        self.title = title
        self.url = url
        self.isBookmark = isBookmark
    }

    /// The name shown for the site: its title, else its host.
    public var displayTitle: String { title.isEmpty ? URLResolver.displayHost(url) : title }
}

/// A page open in another tab that matches what the search screen holds.
public struct OpenTab: Identifiable, Equatable, Sendable {
    /// The tab's own id.
    public var id: UUID
    public var title: String
    public var url: URL

    public init(id: UUID, title: String, url: URL) {
        self.id = id
        self.title = title
        self.url = url
    }
}

/// One row of the search screen while something is typed (DESIGN.md, The search screen).
public enum SearchRow: Equatable, Sendable, Identifiable {
    /// The address completed from the person's own sites (`AddressCompletion`): first, above the
    /// row Return acts on, since the field cannot show it after the cursor.
    case completion(SiteMatch)
    /// `<keyword> <words>`: the keyword's engine, for the words (Quick Website Search).
    case keywordSearch(engine: String, words: String)
    /// The text is an address: open it.
    case goTo(String)
    /// The text is words: search the default engine for them.
    case search(engine: String, text: String)
    /// The page is open in another tab: go to that tab instead of opening it again.
    case switchToTab(OpenTab)
    /// The site most likely meant: a bookmark or visited page whose host or title starts with the text.
    case topHit(SiteMatch)
    case site(SiteMatch)
    case suggestion(String)
    case findOnPage

    public var id: String {
        switch self {
        case .completion(let site): "completion|\(site.id)"
        case .keywordSearch(let engine, let words): "keyword|\(engine)|\(words)"
        case .goTo(let text): "go|\(text)"
        case .search(_, let text): "search|\(text)"
        case .switchToTab(let tab): "tab|\(tab.id)"
        case .topHit(let site): "top|\(site.id)"
        case .site(let site): "site|\(site.id)"
        case .suggestion(let text): "suggestion|\(text)"
        case .findOnPage: "find"
        }
    }
}

extension SearchSuggestions {
    /// The rows for `text`, in the order the screen shows them (DESIGN.md, The search screen):
    ///
    /// 1. the completion, when the text starts the address of a site of the person's own
    ///    (`AddressCompletion.best`);
    /// 2. the row Return would act on: Quick Website Search when the first word is an engine's
    ///    keyword, else Go to for an address or a search of the default engine. Return keeps acting
    ///    on what the field shows, not on the completion it does not show. An address left in
    ///    spoken form by dictation goes to the address it means (`submission`), and a search for the
    ///    words as they stand follows it, since they can be words after all ("cooking with dot art");
    /// 3. Switch to Tab, for the pages open in other tabs (`openTabs`). A page listed here is not a
    ///    top hit, Bookmarks or History row too: that row would open it a second time. The
    ///    completion stays, since Down from the keyboard lands on it;
    /// 4. the top hit, a site of the person's own, when there is no completion: the completion
    ///    is the top hit then;
    /// 5. the rest of their Bookmarks and History;
    /// 6. the engine's suggestions;
    /// 7. Find on This Page, when a page is open.
    ///
    /// The person's own sites come before the engine's guesses: they are the likeliest target and
    /// need no network. Nothing typed gives no rows (the screen then shows Favorites).
    public static func rows(
        for text: String, engines: SearchEngines, completion: SiteMatch? = nil, tabs: [OpenTab] = [],
        sites: [SiteMatch], suggestions: [String], pageIsOpen: Bool, dictated: Bool = false
    ) -> [SearchRow] {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return [] }
        var rows: [SearchRow] = []
        if let completion { rows.append(.completion(completion)) }
        if let keyword = engines.keywordSearch(typed) {
            rows.append(.keywordSearch(engine: keyword.engine.name, words: keyword.words))
        } else {
            let engine = engines.defaultEngine
            let target = submission(for: typed, engines: engines, dictated: dictated)
            let isAddress = URLResolver.url(from: target, engine: engine) != engine.searchURL(for: target)
            if isAddress { rows.append(.goTo(target)) }
            // Words are a search of their own; "example.com." is only the address it means.
            if !isAddress || typed.contains(where: \.isWhitespace) {
                rows.append(.search(engine: engine.name, text: typed))
            }
        }
        let open = openTabs(for: typed, in: tabs)
        rows += open.map(SearchRow.switchToTab)
        let shown = Set((open.map(\.url) + [completion?.url].compactMap { $0 }).map(\.normalizedForComparison))
        let listed = sites.filter { !shown.contains($0.url.normalizedForComparison) }
        let top = completion == nil ? topHit(for: typed, in: listed) : nil
        if let top { rows.append(.topHit(top)) }
        rows += listed.filter { $0.id != top?.id }.map(SearchRow.site)
        // The row above already searches for the typed words: the engine echoing them adds nothing.
        rows += suggestions.filter { $0.caseInsensitiveCompare(typed) != .orderedSame }.map(SearchRow.suggestion)
        if pageIsOpen { rows.append(.findOnPage) }
        return rows
    }

    /// What Return, and the row it acts on, opens for the field's `text`: the address that
    /// dictation left in spoken form means ("example dot com" is "example.com";
    /// `SpokenInput.typedAddress`, C8), else the text as typed. `dictated` says the text came in as
    /// dictation (`SpokenInput.isDictatedChange`). A Quick Website Search keyword keeps the text.
    public static func submission(for text: String, engines: SearchEngines, dictated: Bool) -> String {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard engines.keywordSearch(typed) == nil else { return typed }
        return SpokenInput.typedAddress(typed, dictated: dictated, engine: engines.defaultEngine) ?? typed
    }

    /// How many Switch to Tab rows the screen shows: more would push the person's sites off it.
    public static let openTabLimit = 3

    /// The `tabs` whose title or host holds `text`, or whose address starts with it: those whose
    /// title or host starts with it first, each group in the order given. A page open in several tabs
    /// is listed once, as the first of them.
    public static func openTabs(for text: String, in tabs: [OpenTab]) -> [OpenTab] {
        let typed = withoutScheme(text)
        guard !typed.isEmpty else { return [] }
        var starting: [OpenTab] = []
        var holding: [OpenTab] = []
        for tab in tabs {
            let host = URLResolver.displayHost(tab.url).lowercased()
            let title = tab.title.lowercased()
            if host.hasPrefix(typed) || title.hasPrefix(typed) || withoutScheme(tab.url.absoluteString).hasPrefix(typed)
            {
                starting.append(tab)
            } else if host.contains(typed) || title.contains(typed) {
                holding.append(tab)
            }
        }
        var seen = Set<String>()
        return Array(
            (starting + holding).filter { seen.insert($0.url.normalizedForComparison).inserted }.prefix(openTabLimit))
    }

    /// `text` in lower case, without spaces around it, `https://` and `www.`.
    private static func withoutScheme(_ text: String) -> String {
        var typed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for scheme in ["https://", "http://"] where typed.hasPrefix(scheme) { typed.removeFirst(scheme.count) }
        if typed.hasPrefix("www.") { typed.removeFirst(4) }
        return typed
    }

    /// The first of `sites` whose host or title starts with `text`, a bookmark before a visited page,
    /// or nil: a site that only contains the text is a match, not a top hit.
    public static func topHit(for text: String, in sites: [SiteMatch]) -> SiteMatch? {
        let typed = withoutScheme(text)
        guard !typed.isEmpty else { return nil }
        let ordered = sites.filter(\.isBookmark) + sites.filter { !$0.isBookmark }
        return ordered.first { site in
            URLResolver.displayHost(site.url).lowercased().hasPrefix(typed) || site.title.lowercased().hasPrefix(typed)
        }
    }
}
