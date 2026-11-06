//
//  SearchEngine.swift
//  BrowserCore
//

import Foundation

public enum SearchEngine: String, CaseIterable, Identifiable, Codable, Sendable {
    case google, duckDuckGo, bing, brave, ecosia

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .google: return "Google"
        case .duckDuckGo: return "DuckDuckGo"
        case .bing: return "Bing"
        case .brave: return "Brave Search"
        case .ecosia: return "Ecosia"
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
