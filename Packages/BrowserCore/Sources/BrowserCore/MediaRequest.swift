//
//  MediaRequest.swift
//  BrowserCore
//
//  What the native player sends when it fetches a page's video or subtitles outside WebKit.
//  Some sites only serve their media with the page's cookies or Referer, so the player
//  carries them, but only to the page's own site: a video on another site gets neither, as
//  WebKit's third-party cookie blocking would have it.
//

import Foundation

public enum MediaRequest {

    /// True when a request for `mediaURL` may carry the page's cookies and Referer: both are
    /// http(s), on the same site, and the request does not drop from https to plain http.
    public static func sharesPageContext(mediaURL: URL, pageURL: URL?) -> Bool {
        guard let pageURL, let mediaScheme = webScheme(mediaURL), let pageScheme = webScheme(pageURL),
            let mediaHost = mediaURL.host()?.lowercased(), let pageHost = pageURL.host()?.lowercased()
        else { return false }
        if pageScheme == "https" && mediaScheme == "http" { return false }
        return site(of: mediaHost) == site(of: pageHost)
    }

    /// Headers for a media request, after the strict-origin-when-cross-origin policy: the full
    /// page URL for the page's own origin, the origin alone for another origin of the same
    /// site, and nothing for another site or from https to http.
    public static func headers(mediaURL: URL, pageURL: URL?) -> [String: String] {
        guard let pageURL, sharesPageContext(mediaURL: mediaURL, pageURL: pageURL) else { return [:] }
        guard isSameOrigin(mediaURL, pageURL) else {
            guard let origin = pageURL.webOrigin?.absoluteString else { return [:] }
            return ["Referer": origin + "/"]
        }
        // The page URL without its fragment, which browsers never send.
        var components = URLComponents(url: pageURL, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        components?.user = nil
        components?.password = nil
        guard let referer = components?.url?.absoluteString else { return [:] }
        return ["Referer": referer]
    }

    /// Same scheme, host and port, with the scheme's default port filled in.
    static func isSameOrigin(_ a: URL, _ b: URL) -> Bool {
        guard let schemeA = webScheme(a), let schemeB = webScheme(b), schemeA == schemeB,
            let hostA = a.host()?.lowercased(), let hostB = b.host()?.lowercased(), hostA == hostB
        else { return false }
        let defaultPort = schemeA == "https" ? 443 : 80
        return (a.port ?? defaultPort) == (b.port ?? defaultPort)
    }

    /// The page's cookies that a request for `mediaURL` would carry: none for another site,
    /// otherwise those whose domain, path and Secure flag fit the URL and that have not
    /// expired.
    public static func cookies(_ cookies: [HTTPCookie], for mediaURL: URL, pageURL: URL?, now: Date = Date())
        -> [HTTPCookie]
    {
        guard sharesPageContext(mediaURL: mediaURL, pageURL: pageURL) else { return [] }
        return cookies.filter { applies($0, to: mediaURL, now: now) }
    }

    /// RFC 6265 matching: a host-only cookie goes to its host alone, a domain cookie
    /// (".example.com") to the domain and its subdomains; the path must be a prefix on a `/`
    /// boundary; a Secure cookie needs https.
    static func applies(_ cookie: HTTPCookie, to url: URL, now: Date) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        if let expires = cookie.expiresDate, expires <= now { return false }
        if cookie.isSecure && webScheme(url) != "https" { return false }
        let domain = cookie.domain.lowercased()
        if domain.hasPrefix(".") {
            let bare = String(domain.dropFirst())
            guard host == bare || host.hasSuffix(domain) else { return false }
        } else if host != domain {
            return false
        }
        let path = url.path.isEmpty ? "/" : url.path
        let cookiePath = cookie.path.isEmpty ? "/" : cookie.path
        guard path.hasPrefix(cookiePath) else { return false }
        return path.count == cookiePath.count || cookiePath.hasSuffix("/")
            || path[path.index(path.startIndex, offsetBy: cookiePath.count)] == "/"
    }

    /// The site a host belongs to: its registrable domain, approximated without the Public
    /// Suffix List as the last two labels, or three under a country code's common
    /// second-level label ("example.co.uk"). An IP address or a single label is its own site.
    /// Hosts under one shared hosting suffix ("a.github.io", "b.github.io") count as one site;
    /// the cookie match above still gives each only its own cookies.
    public static func site(of host: String) -> String {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if host.contains(":") || host.allSatisfy({ $0.isNumber || $0 == "." }) { return host }
        let labels = host.split(separator: ".")
        guard labels.count > 2 else { return host }
        let topLevel = labels[labels.count - 1]
        let second = labels[labels.count - 2]
        let count = topLevel.count == 2 && countryCodeSecondLevels.contains(String(second)) ? 3 : 2
        return labels.suffix(count).joined(separator: ".")
    }

    /// Second-level labels that country codes use as public suffixes (co.uk, com.au, ac.jp).
    static let countryCodeSecondLevels: Set<String> = ["co", "com", "net", "org", "gov", "edu", "ac", "or", "ne", "go"]

    private static func webScheme(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return scheme
    }
}
