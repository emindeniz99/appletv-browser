//
//  URLResolver.swift
//  BrowserCore
//

import Foundation

public enum URLResolver {
    /// Where typed input goes, and, for a host typed without a scheme, the http address to try
    /// when https cannot connect (HTTPS first).
    public struct Resolution: Equatable, Sendable {
        public let url: URL
        /// Nil unless `url` is https because the user typed no scheme.
        public let httpFallback: URL?
    }

    /// Turns whatever the user typed into a URL: a full URL, a bare domain, or a search.
    public static func url(from input: String, engine: any WebSearch) -> URL {
        resolve(input, engine: engine).url
    }

    /// As `url(from:engine:)`, with the http address to fall back to. A bare host gets https first;
    /// localhost, IP addresses and `.local` hosts (LAN devices, which rarely serve https) get http
    /// and no fallback.
    public static func resolve(_ input: String, engine: any WebSearch) -> Resolution {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return Resolution(url: engine.searchURL(for: ""), httpFallback: nil) }

        if let url = URL(string: text), let scheme = url.scheme?.lowercased(),
            ["http", "https", "about", "data", "file"].contains(scheme)
        {
            return Resolution(url: url, httpFallback: nil)
        }

        if !text.contains(" "), looksLikeHost(text) {
            if isLocalhost(text) || isIPAddress(text) || isLocalNetworkName(text) {
                if let url = URL(string: "http://" + text) { return Resolution(url: url, httpFallback: nil) }
            } else if let url = URL(string: "https://" + text) {
                return Resolution(url: url, httpFallback: URL(string: "http://" + text))
            }
        }
        return Resolution(url: engine.searchURL(for: text), httpFallback: nil)
    }

    /// Whether a failed https load of a typed host should try http instead: the server refused or
    /// dropped the connection, did not answer, or its TLS failed (no certificate, an untrusted or
    /// expired one). A host that does not exist fails the same way over http, so it does not.
    public static func fallsBackToHTTP(errorDomain: String, code: Int) -> Bool {
        guard errorDomain == NSURLErrorDomain else { return false }
        switch code {
        case NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost,
            NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
            NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
            NSURLErrorServerCertificateNotYetValid, NSURLErrorClientCertificateRejected,
            NSURLErrorClientCertificateRequired:
            return true
        default:
            return false
        }
    }

    /// What to offer to search for when the address typed as `input` could not load: the typed
    /// text, when it was taken as an address (not already a search) and the load failed because
    /// the host does not exist or nothing answered there, as for a word that only looks like a
    /// host ("node.js", "tv.show"). Nil for every other failure, where a search would not help.
    public static func searchOffer(for input: String, engine: any WebSearch, errorDomain: String, code: Int)
        -> String?
    {
        guard errorDomain == NSURLErrorDomain else { return nil }
        switch code {
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorCannotConnectToHost:
            break
        default:
            return nil
        }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, resolve(text, engine: engine).url != engine.searchURL(for: text) else { return nil }
        return text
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

    /// A Bonjour name on the local network ("printer.local").
    private static func isLocalNetworkName(_ text: String) -> Bool {
        let hostPart = text.split(separator: "/").first.map(String.init) ?? text
        let host = hostPart.split(separator: ":").first.map(String.init) ?? hostPart
        return host.lowercased().hasSuffix(".local")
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
    public var normalizedForComparison: String { Self.normalizedForComparison(absoluteString) }

    /// `normalizedForComparison` of an address as `absoluteString` gives it, for a store that keeps
    /// the address and not the key.
    public static func normalizedForComparison(_ absoluteString: String) -> String {
        var string = absoluteString.lowercased()
        for prefix in ["https://", "http://"] where string.hasPrefix(prefix) {
            string.removeFirst(prefix.count)
        }
        if string.hasPrefix("www.") { string.removeFirst(4) }
        while string.hasSuffix("/") { string.removeLast() }
        return string
    }
}
