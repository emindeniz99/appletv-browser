//
//  SiteRoot.swift
//  BrowserCore
//
//  "Go to" in This Site: the front page of the site on screen, for a page reached from a
//  search or a deep link whose site has no home link the pointer can find.
//

import Foundation

public enum SiteRoot {
    /// The root of `url`'s host, with its scheme and port ("https://news.example.com/"), or nil
    /// for an address without a web host, or when `url` is the root already.
    public static func url(of url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(), !host.isEmpty
        else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = url.port
        components.path = "/"
        guard let root = components.url else { return nil }
        let path = url.path()
        let atRoot = (path.isEmpty || path == "/") && url.query() == nil && url.fragment() == nil
        return atRoot ? nil : root
    }
}
