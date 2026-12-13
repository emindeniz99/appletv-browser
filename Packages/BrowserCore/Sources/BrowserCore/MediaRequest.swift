//
//  MediaRequest.swift
//  BrowserCore
//
//  What the native player sends when it fetches a page's video or subtitles outside WebKit.
//  Some hosts serve their media only with the right Referer (hotlink protection) or the page's
//  cookies, so the player sends what a browser would for the same request: a Referer after the
//  strict-origin-when-cross-origin policy, from the document that loaded the video (a frame's
//  own address for a video in a frame), and cookies only when the video, its frame and the page
//  are one site, as WebKit's third-party cookie blocking would have it.
//

import Foundation
import PublicSuffixList

public enum MediaRequest {

    /// The Referer a request for `mediaURL` carries, from the document `referrerURL` (strict-origin-when-cross-origin,
    /// the default policy of WebKit and other browsers).
    public enum Referrer: Equatable, Sendable {
        /// None: the document is not http(s), or the request drops from https to plain http.
        case none
        /// The document's origin and a slash, for a request to another origin.
        case origin(String)
        /// The document's address without fragment or credentials, for a request to its own origin.
        case full(String)

        public var value: String? {
            switch self {
            case .none: return nil
            case .origin(let value), .full(let value): return value
            }
        }

        /// What the diagnostics log says, without the address.
        public var kind: String {
            switch self {
            case .none: return "none"
            case .origin: return "origin"
            case .full: return "full address"
            }
        }
    }

    /// The Referer for a request for `mediaURL` made by the document at `referrerURL`: the full
    /// address for the document's own origin; its origin alone for any other origin, of the same
    /// site or another, and for an address longer than 4096 characters (as the Referrer Policy
    /// spec cuts it); nothing from https to http or from a document that is not http(s).
    public static func referrer(mediaURL: URL, referrerURL: URL?) -> Referrer {
        guard let referrerURL, let mediaScheme = webScheme(mediaURL), let referrerScheme = webScheme(referrerURL),
            let origin = originString(of: referrerURL)
        else { return .none }
        if referrerScheme == "https" && mediaScheme == "http" { return .none }
        guard isSameOrigin(mediaURL, referrerURL) else { return .origin(origin + "/") }
        var components = URLComponents(url: referrerURL, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        components?.user = nil
        components?.password = nil
        guard let full = components?.url?.absoluteString else { return .origin(origin + "/") }
        return full.count > 4096 ? .origin(origin + "/") : .full(full)
    }

    /// Headers for a media request made by the document at `referrerURL` (`referrer(mediaURL:referrerURL:)`).
    public static func headers(mediaURL: URL, referrerURL: URL?) -> [String: String] {
        guard let value = referrer(mediaURL: mediaURL, referrerURL: referrerURL).value else { return [:] }
        return ["Referer": value]
    }

    /// The headers a media request keeps when the server redirects it from `from` to `to`
    /// (owner, 2026-11-09, after jacknjill's Nebula branch): `Origin` never goes with a media
    /// request, and a redirect to another host drops `Referer` too. Hosts that hand out signed
    /// media addresses behind a redirector refuse a request that carries either. A `Cookie` set
    /// by hand was matched to the first host (`cookies(_:for:pageURL:frameURL:)`), so it stays
    /// behind too. A redirect within the host keeps the Referer, so hotlink protection there still
    /// sees the page. A hop from https to plain http counts as another host (`RedirectRule`): the
    /// Referer and the cookie would go in clear. Header names are matched without regard to case.
    /// `request`, the next hop of a redirect from `from`, with only the headers `redirectHeaders`
    /// keeps. Setting `allHTTPHeaderFields` adds and replaces fields but removes none, so each
    /// dropped field is removed by name (the Referer and the cookie went on to another host until
    /// 2026-12-13).
    public static func redirected(_ request: URLRequest, from: URL) -> URLRequest {
        guard let to = request.url else { return request }
        let fields = request.allHTTPHeaderFields ?? [:]
        let kept = redirectHeaders(fields, from: from, to: to)
        var next = request
        for name in fields.keys where kept[name] == nil { next.setValue(nil, forHTTPHeaderField: name) }
        return next
    }

    public static func redirectHeaders(_ headers: [String: String], from: URL, to: URL) -> [String: String] {
        let otherHost = !RedirectRule.staysOnHost(from: from, to: to)
        return headers.filter { name, _ in
            let name = name.lowercased()
            return name != "origin" && !(otherHost && (name == "referer" || name == "cookie"))
        }
    }

    /// True when a request for `mediaURL` may carry the tab's cookies: the video, the page and,
    /// for a video in a frame, that frame (`frameURL`) are http(s) and one site, and the request
    /// does not drop from https to plain http. A frame from another site gets no cookies, even
    /// for the page's own site, as with WebKit's third-party cookie blocking.
    public static func sendsCookies(mediaURL: URL, pageURL: URL?, frameURL: URL? = nil) -> Bool {
        guard let pageURL, let mediaScheme = webScheme(mediaURL), let pageScheme = webScheme(pageURL),
            let mediaHost = mediaURL.host()?.lowercased(), let pageHost = pageURL.host()?.lowercased()
        else { return false }
        if pageScheme == "https" && mediaScheme == "http" { return false }
        let pageSite = site(of: pageHost)
        if let frameURL {
            guard let frameScheme = webScheme(frameURL), let frameHost = frameURL.host()?.lowercased(),
                site(of: frameHost) == pageSite
            else { return false }
            if frameScheme == "https" && mediaScheme == "http" { return false }
        }
        return site(of: mediaHost) == pageSite
    }

    /// The address of a frame's document as WebKit reports the frame (`WKFrameInfo`): its
    /// request's http(s) address, else its security origin (a frame on `about:blank` or
    /// `srcdoc` has its parent's origin), else nil (an opaque origin, a sandboxed frame).
    /// `originPort` 0 is the scheme's default port.
    public static func frameDocumentURL(
        requestURL: URL?, originScheme: String, originHost: String, originPort: Int
    ) -> URL? {
        if let requestURL, webScheme(requestURL) != nil, requestURL.host()?.isEmpty == false { return requestURL }
        let scheme = originScheme.lowercased()
        guard scheme == "http" || scheme == "https", !originHost.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = originHost
        components.port = originPort > 0 ? originPort : nil
        components.path = "/"
        return components.url
    }

    /// Same scheme, host and port, with the scheme's default port filled in.
    static func isSameOrigin(_ a: URL, _ b: URL) -> Bool {
        guard let schemeA = webScheme(a), let schemeB = webScheme(b), schemeA == schemeB,
            let hostA = a.host()?.lowercased(), let hostB = b.host()?.lowercased(), hostA == hostB
        else { return false }
        return (a.port ?? defaultPort(schemeA)) == (b.port ?? defaultPort(schemeB))
    }

    /// "scheme://host[:port]" as browsers serialise an origin: the default port left out.
    static func originString(of url: URL) -> String? {
        guard let scheme = webScheme(url), let host = url.host(), !host.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host.lowercased()
        if let port = url.port, port != defaultPort(scheme) { components.port = port }
        return components.url?.absoluteString
    }

    private static func defaultPort(_ scheme: String) -> Int { scheme == "https" ? 443 : 80 }

    /// The tab's cookies that a request for `mediaURL` would carry: none unless
    /// `sendsCookies(mediaURL:pageURL:frameURL:)`, otherwise those whose domain, path and Secure
    /// flag fit the URL and that have not expired.
    public static func cookies(
        _ cookies: [HTTPCookie], for mediaURL: URL, pageURL: URL?, frameURL: URL? = nil, now: Date = Date()
    ) -> [HTTPCookie] {
        guard sendsCookies(mediaURL: mediaURL, pageURL: pageURL, frameURL: frameURL) else { return [] }
        return cookies.filter { applies($0, to: mediaURL, now: now) }
    }

    /// The same for a tab whose page may be waiting for a load (`ShownPage`): the rule of the page
    /// on screen, and none unless the load waiting would send them too. While a load waits,
    /// WebKit's `url` is already the next address, so a page that started a load of the video's
    /// site would otherwise send that site's cookies with its own video
    /// (docs/bugs/2026-12-03-rule-guard-names-pending-site.md).
    public static func cookies(
        _ cookies: [HTTPCookie], for mediaURL: URL, page: ShownPage, frameURL: URL? = nil, now: Date = Date()
    ) -> [HTTPCookie] {
        guard page.allows({ sendsCookies(mediaURL: mediaURL, pageURL: $0, frameURL: frameURL) }) else { return [] }
        return Self.cookies(cookies, for: mediaURL, pageURL: page.committed, frameURL: frameURL, now: now)
    }

    /// Those of `cookies` that a request for `url` carries (`applies(_:to:now:)`): what
    /// AVFoundation does with the cookies given to an asset (`AVURLAssetHTTPCookiesKey`), which the
    /// native player's loader does for itself.
    public static func cookies(_ cookies: [HTTPCookie], applyingTo url: URL, now: Date = Date()) -> [HTTPCookie] {
        cookies.filter { applies($0, to: url, now: now) }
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

    /// The site a host belongs to: its registrable domain under the Public Suffix List
    /// (swift-psl), so "a.github.io" and "b.github.io" are two sites and "bbc.co.uk" is one. An IP
    /// address, a single label ("localhost") and a public suffix itself are their own site. An
    /// internationalised host may come as Unicode, percent-encoded (what `URL.host()` gives) or
    /// Punycode; the answer is Punycode.
    public static func site(of host: String) -> String {
        var host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".[]"))
        if host.contains(":") || host.allSatisfy({ $0.isNumber || $0 == "." }) { return host }
        if host.contains("%") { host = host.removingPercentEncoding ?? host }
        if !host.allSatisfy(\.isASCII) {
            // Foundation's own IDNA, as WebKit sends the host.
            guard let ascii = URL(string: "https://\(host)/")?.host(percentEncoded: false), ascii.allSatisfy(\.isASCII)
            else { return host }
            host = ascii.lowercased()
        }
        return PublicSuffixList.effectiveTLDPlusOne(host) ?? host
    }

    private static func webScheme(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return scheme
    }
}
