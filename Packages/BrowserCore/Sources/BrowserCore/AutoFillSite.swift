//
//  AutoFillSite.swift
//  BrowserCore
//
//  Which site a sign-in prompt fills. The page's own fields are drawn by WebKit and never get
//  focus on tvOS; the browser asks for the values in its own text fields and writes them into
//  the page. Those native fields carry the page's origin, so a password manager can match
//  saved logins to the site, and the prompt shows the host so the user can check it.
//

import Foundation

extension URL {
    /// Scheme, host and port of an http(s) URL, with no path, query or user info. Nil for
    /// anything else.
    public var webOrigin: URL? {
        guard let scheme = scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = host(), !host.isEmpty
        else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host.lowercased()
        components.port = port
        return components.url
    }
}

public enum AutoFillSite {
    /// What the sign-in fields tell AutoFill about the page: its origin only, so the path and
    /// query (which can hold tokens) never reach the password manager. Nil when the page is not
    /// an http(s) page, which leaves the fields unbound rather than bound to the wrong site.
    public static func origin(of pageURL: URL?) -> URL? {
        pageURL?.webOrigin
    }

    /// The site a page reported as its own `location.origin` ("https://example.com:8443"), as a
    /// URL `origin(of:)` accepts. Nil for an opaque origin ("null") and for anything that is not a
    /// bare http(s) origin. The prompt names its site from this, not from the engine's URL, which
    /// already shows a pending navigation's address while the old page is still the one on screen.
    public static func site(reportedOrigin: String?) -> URL? {
        guard let reportedOrigin, let url = URL(string: reportedOrigin), url.path.isEmpty, url.query == nil,
            url.fragment == nil, url.user == nil, url.password == nil
        else { return nil }
        return url.webOrigin
    }

    /// The host shown in the prompt: the full host, with "www." and nothing else removed, so a
    /// look-alike such as "accounts.example.com.evil.test" reads in full.
    public static func displayHost(of pageURL: URL?) -> String? {
        guard let host = origin(of: pageURL)?.host() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// False for plain http, where the password would cross the network unencrypted.
    public static func isSecure(_ pageURL: URL?) -> Bool {
        origin(of: pageURL)?.scheme == "https"
    }
}
