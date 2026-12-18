//
//  ShelfLink.swift
//  BrowserCore
//
//  The app's links from outside: Top Shelf items, launchers and other apps (README, Links into the
//  app). `appletvbrowser://open?url=<address>` opens a web page, `appletvbrowser://search?q=<words>`
//  searches with the profile's search engine.
//

import Foundation

public enum ShelfLink {
    /// The app's own URL scheme, used by Top Shelf items to open a site in the app.
    public static let urlScheme = "appletvbrowser"

    /// `appletvbrowser://open?url=…`; with `resume`, `&resume=1`: the page's video plays from
    /// where it stopped once the page loads, as from the start page's Continue Watching. With
    /// `asApp`, `&app=1`: a favourite marked Open as App, which opens as the app (`WebApp`) when
    /// the active profile still has it so.
    public static func openLink(for url: URL, resume: Bool = false, asApp: Bool = false) -> URL? {
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        if resume { components.queryItems?.append(URLQueryItem(name: "resume", value: "1")) }
        if asApp { components.queryItems?.append(URLQueryItem(name: "app", value: "1")) }
        return components.url
    }

    /// Whether a link asks for the favourite's app (`openLink(for:resume:asApp:)`).
    public static func opensAsApp(_ link: URL) -> Bool {
        guard target(of: link) != nil else { return false }
        return URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?
            .contains { $0.name == "app" && $0.value == "1" } == true
    }

    /// Whether a link asks for the page's video to play (`openLink(for:resume:)`).
    public static func resumes(_ link: URL) -> Bool {
        guard target(of: link) != nil else { return false }
        return URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?
            .contains { $0.name == "resume" && $0.value == "1" } == true
    }

    /// What a link from outside opens: the page of an `open` link, or the results page of a
    /// `search` link with `engine`. Nil for anything else, so a crafted link opens nothing.
    public static func target(of link: URL, engine: any WebSearch) -> URL? {
        target(of: link) ?? query(of: link).flatMap { SpokenInput.search($0, engine: engine) }
    }

    /// The words of an `appletvbrowser://search?q=…` link; nil for another link or no words.
    public static func query(of link: URL) -> String? {
        guard link.scheme == urlScheme, link.host == "search",
            let value = URLComponents(url: link, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "q" })?.value,
            !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return value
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
