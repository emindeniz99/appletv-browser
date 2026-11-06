//
//  URLResolver.swift
//  BrowserCore
//

import Foundation

public enum URLResolver {
    /// Turns whatever the user typed into a URL: a full URL, a bare domain, or a search.
    public static func url(from input: String, engine: SearchEngine) -> URL {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return engine.searchURL(for: "") }

        if let url = URL(string: text), let scheme = url.scheme?.lowercased(),
            ["http", "https", "about", "data", "file"].contains(scheme)
        {
            return url
        }

        if !text.contains(" "), looksLikeHost(text) {
            let prefix = isLocalhost(text) || isIPAddress(text) ? "http://" : "https://"
            if let url = URL(string: prefix + text) { return url }
        }
        return engine.searchURL(for: text)
    }

    private static func looksLikeHost(_ text: String) -> Bool {
        let hostPart = text.split(separator: "/", maxSplits: 1).first.map(String.init) ?? text
        if isLocalhost(text) { return true }
        if isIPAddress(text) { return true }
        let host = hostPart.split(separator: ":").first.map(String.init) ?? hostPart
        let labels = host.split(separator: ".")
        guard labels.count >= 2, let tld = labels.last, tld.count >= 2 else { return false }
        return tld.allSatisfy { $0.isLetter } && labels.allSatisfy { !$0.isEmpty }
    }

    /// The host is exactly localhost, so "localhostbank.com" still gets https.
    private static func isLocalhost(_ text: String) -> Bool {
        let hostPart = text.split(separator: "/").first.map(String.init) ?? text
        let host = hostPart.split(separator: ":").first.map(String.init) ?? hostPart
        return host.lowercased() == "localhost"
    }

    private static func isIPAddress(_ text: String) -> Bool {
        let hostPart = text.split(separator: "/").first.map(String.init) ?? text
        let host = hostPart.split(separator: ":").first.map(String.init) ?? hostPart
        let parts = host.split(separator: ".")
        return parts.count == 4 && parts.allSatisfy { Int($0).map { (0...255).contains($0) } ?? false }
    }

    /// A short, human-friendly host for display (drops "www.").
    public static func displayHost(_ url: URL?) -> String {
        guard let host = url?.host else { return url?.absoluteString ?? "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

extension URL {
    /// Scheme- and trailing-slash-insensitive key for de-duplicating URLs.
    public var normalizedForComparison: String {
        var string = absoluteString.lowercased()
        for prefix in ["https://", "http://"] where string.hasPrefix(prefix) {
            string.removeFirst(prefix.count)
        }
        if string.hasPrefix("www.") { string.removeFirst(4) }
        while string.hasSuffix("/") { string.removeLast() }
        return string
    }
}
