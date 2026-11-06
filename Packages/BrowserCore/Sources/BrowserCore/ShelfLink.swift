//
//  ShelfLink.swift
//  BrowserCore
//
//  Deep links from Top Shelf items into the app.
//

import Foundation

public enum ShelfLink {
    /// The app's own URL scheme, used by Top Shelf items to open a site in the app.
    public static let urlScheme = "appletvbrowser"

    public static func openLink(for url: URL) -> URL? {
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        return components.url
    }

    /// The website a `appletvbrowser://open?url=…` link points at.
    public static func target(of link: URL) -> URL? {
        guard link.scheme == urlScheme, link.host == "open",
            let value = URLComponents(url: link, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value,
            let url = URL(string: value), let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        else { return nil }
        return url
    }
}
