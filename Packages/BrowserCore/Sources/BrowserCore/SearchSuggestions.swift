//
//  SearchSuggestions.swift
//  BrowserCore
//
//  Search suggestions while the user types in the address bar. They are off unless the user
//  turns them on, and then each keystroke goes only to the search engine the user picked:
//  typing is what the person would send that engine anyway when they press Search.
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

    /// Whether the engine has a suggestion endpoint at all; Settings says so when it has none.
    public var offersSuggestions: Bool { suggestionURL(for: "a") != nil }
}

public enum SearchSuggestions {
    /// The setting's value until the user changes it: off, so typing stays on the TV.
    public static let enabledByDefault = false

    /// Shorter input says too little to be worth a request.
    public static let minimumQueryLength = 2

    /// The request to send for `query`, or nil when nothing may leave the device: suggestions
    /// are off, the tab is private, the input is too short, it is an address rather than a
    /// search, or the engine has no suggestion endpoint.
    public static func request(for query: String, engine: SearchEngine, enabled: Bool, isPrivate: Bool)
        -> URLRequest?
    {
        guard enabled, !isPrivate else { return nil }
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
