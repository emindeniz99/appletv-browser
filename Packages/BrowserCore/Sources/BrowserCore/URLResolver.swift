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
    /// localhost, IP addresses (IPv6 too), `.local` hosts and a single name with a port ("nas:5000"),
    /// all LAN devices, which rarely serve https, get http and no fallback. A single name without a
    /// port is a search.
    public static func resolve(_ input: String, engine: any WebSearch) -> Resolution {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return Resolution(url: engine.searchURL(for: ""), httpFallback: nil) }

        if let url = URL(string: text), let scheme = url.scheme?.lowercased(),
            ["http", "https", "about", "data", "file"].contains(scheme)
        {
            return Resolution(url: url, httpFallback: nil)
        }

        if !text.contains(" "), let typed = TypedHost(text) {
            if typed.isLocal {
                if let url = URL(string: "http://" + typed.address) { return Resolution(url: url, httpFallback: nil) }
            } else if typed.hasDomainName, let url = URL(string: "https://" + text) {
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

    /// Typed text without a scheme, split into its host, port and the rest (path, query), when the
    /// host part could name a host at all. Whether it opens is `isLocal` or `hasDomainName`.
    struct TypedHost {
        /// The host as typed, without brackets.
        let host: String
        /// The digits after the host's colon, nil without one.
        let port: Substring?
        /// From the first "/" on.
        let rest: Substring

        init?(_ text: String) {
            let slash = text.firstIndex(of: "/") ?? text.endIndex
            let hostPart = text[..<slash]
            rest = text[slash...]
            if hostPart.hasPrefix("[") {
                // A bracketed IPv6 literal, as in an address: "[::1]:8080".
                guard let close = hostPart.firstIndex(of: "]") else { return nil }
                host = String(hostPart[hostPart.index(after: hostPart.startIndex)..<close])
                let after = hostPart[hostPart.index(after: close)...]
                if after.isEmpty {
                    port = nil
                } else if after.hasPrefix(":") {
                    port = after.dropFirst()
                } else {
                    return nil
                }
                guard Self.isIPv6(host) else { return nil }
            } else if hostPart.filter({ $0 == ":" }).count > 1 {
                // Two colons or more: only an IPv6 address without brackets, which has no port.
                guard Self.isIPv6(String(hostPart)) else { return nil }
                host = String(hostPart)
                port = nil
            } else if let colon = hostPart.firstIndex(of: ":") {
                host = String(hostPart[..<colon])
                port = hostPart[hostPart.index(after: colon)...]
            } else {
                host = String(hostPart)
                port = nil
            }
            guard !host.isEmpty else { return nil }
        }

        /// The address to open over http: an IPv6 host gets its brackets back.
        var address: String {
            let bracketed = host.contains(":") ? "[\(host)]" : host
            return bracketed + (port.map { ":" + $0 } ?? "") + rest
        }

        /// Opened over http with no https try: localhost, an IP address, a `.local` name, or a
        /// single-label name with a port ("nas:5000"). LAN devices rarely serve https.
        var isLocal: Bool {
            let lowered = host.lowercased()
            if lowered == "localhost" || Self.isIPv4(host) || host.contains(":") { return true }
            if lowered.hasSuffix(".local") { return hasDomainName }
            return isSingleLabel && hasValidPort
        }

        /// A dotted name ending in a top-level domain of letters ("example.com", "router.lan").
        var hasDomainName: Bool {
            let labels = host.split(separator: ".", omittingEmptySubsequences: false)
            guard labels.count >= 2, let tld = labels.last, tld.count >= 2 else { return false }
            return tld.allSatisfy(\.isLetter) && labels.allSatisfy { !$0.isEmpty }
        }

        /// One DNS label with a letter in it: "nas", "my-box". The letter keeps "10:30" a search.
        private var isSingleLabel: Bool {
            guard let first = host.first, let last = host.last, first != "-", last != "-" else { return false }
            return host.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" }
                && host.contains(where: \.isLetter)
        }

        /// A port of 1 to 65535 in digits.
        private var hasValidPort: Bool {
            guard let port, !port.isEmpty, port.count <= 5, port.allSatisfy({ ("0"..."9").contains($0) }),
                let number = Int(port)
            else { return false }
            return (1...65535).contains(number)
        }

        private static func isIPv4(_ host: String) -> Bool {
            let parts = host.split(separator: ".", omittingEmptySubsequences: false)
            return parts.count == 4 && parts.allSatisfy { Int($0).map { (0...255).contains($0) } ?? false }
        }

        /// An IPv6 address as `inet_pton` reads it, a zone included ("fe80::1%en0", which `URL`
        /// writes as "%25en0").
        private static func isIPv6(_ host: String) -> Bool {
            var address = in6_addr()
            return host.withCString { inet_pton(AF_INET6, $0, &address) } == 1
        }
    }

    /// A short, human-friendly host for display (drops "www.").
    public static func displayHost(_ url: URL?) -> String {
        guard let host = url?.host else { return url?.absoluteString ?? "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

extension URL {
    /// The key bookmarks, history, Save for Later and video positions compare pages by: http and
    /// https, `www.`, a trailing slash and the case of the scheme and host do not count. The path,
    /// query and fragment keep their case, since a server may tell them apart (Wikipedia's
    /// `Red_Dwarf` and `Red_dwarf` are two articles).
    public var normalizedForComparison: String { Self.normalizedForComparison(absoluteString) }

    /// `normalizedForComparison` of an address as `absoluteString` gives it, for a store that keeps
    /// the address and not the key.
    public static func normalizedForComparison(_ absoluteString: String) -> String {
        var string = lowercasingSchemeAndHost(absoluteString)
        for prefix in ["https://", "http://"] where string.hasPrefix(prefix) {
            string.removeFirst(prefix.count)
        }
        if string.hasPrefix("www.") { string.removeFirst(4) }
        while string.hasSuffix("/") { string.removeLast() }
        return string
    }

    /// `address` with its scheme and host (with the port) in lower case and the rest as it was.
    /// The user name and password before an "@" keep their case.
    private static func lowercasingSchemeAndHost(_ address: String) -> String {
        guard let colon = address.firstIndex(of: ":"), colon != address.startIndex,
            address[..<colon].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) })
        else { return address }
        let scheme = address[..<colon].lowercased()
        let afterScheme = address[address.index(after: colon)...]
        guard afterScheme.hasPrefix("//") else { return scheme + ":" + afterScheme }
        let authorityStart = afterScheme.index(afterScheme.startIndex, offsetBy: 2)
        let authorityEnd = afterScheme[authorityStart...].firstIndex { "/?#".contains($0) } ?? afterScheme.endIndex
        let authority = afterScheme[authorityStart..<authorityEnd]
        let hostStart = authority.lastIndex(of: "@").map { authority.index(after: $0) } ?? authority.startIndex
        return scheme + "://" + authority[..<hostStart] + authority[hostStart...].lowercased()
            + afterScheme[authorityEnd...]
    }
}
