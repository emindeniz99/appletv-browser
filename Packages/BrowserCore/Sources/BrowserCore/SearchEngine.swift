//
//  SearchEngine.swift
//  BrowserCore
//
//  Yahoo and Startpage, and their query URLs, come from nebula-browser
//  (alan-maldonado/appletv-nebula-browser, at 30809e0): _Project/Browser/BrowserPreferencesStore.m,
//  BrowserSearchEngines(). Google stays the default.
//

import Foundation

/// The raw values are stored in settings, so they must never change.
public enum SearchEngine: String, CaseIterable, Identifiable, Codable, Sendable {
    case google, duckDuckGo, bing, brave, ecosia, yahoo, startpage

    /// Google is the default; the engines from Nebula are a choice, never a change by themselves.
    public static let `default` = SearchEngine.google

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .google: return "Google"
        case .duckDuckGo: return "DuckDuckGo"
        case .bing: return "Bing"
        case .brave: return "Brave Search"
        case .ecosia: return "Ecosia"
        case .yahoo: return "Yahoo"
        case .startpage: return "Startpage"
        }
    }

    public func searchURL(for query: String) -> URL {
        let q = query.addingPercentEncoding(withAllowedCharacters: .browserQueryAllowed) ?? query
        let string: String
        switch self {
        case .google: string = "https://www.google.com/search?q=\(q)"
        case .duckDuckGo: string = "https://duckduckgo.com/?q=\(q)"
        case .bing: string = "https://www.bing.com/search?q=\(q)"
        case .brave: string = "https://search.brave.com/search?q=\(q)"
        case .ecosia: string = "https://www.ecosia.org/search?q=\(q)"
        case .yahoo: string = "https://search.yahoo.com/search?p=\(q)"
        case .startpage: string = "https://www.startpage.com/sp/search?query=\(q)"
        }
        return URL(string: string) ?? URL(string: "https://duckduckgo.com")!
    }
}

extension CharacterSet {
    public static let browserQueryAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&+=?#")
        return set
    }()
}
