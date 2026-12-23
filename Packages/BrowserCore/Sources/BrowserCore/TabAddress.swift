//
//  TabAddress.swift
//  BrowserCore
//
//  What a tab is on, for everything that names its page: the toolbar and its lock, the reading
//  pill, the tab lists, This Site, Share, Send to Phone, history. A page may be on screen with no
//  site to name: a window whose opener writes into it before a page of its own commits, or an
//  `about:blank`, `blob:` or `data:` page. Until 2026-12-22 the tab held a URL alone, so such a
//  page either looked like the start page or kept the address before it: a page opened a window
//  for another site, stopped it, wrote its own content there, and sat under that site's name and
//  lock (docs/bugs/2026-12-22-window-names-uncommitted-address.md). The three cases are one value,
//  so none of them can be left out where an address is set.
//

import Foundation

public enum TabAddress: Equatable, Sendable {
    /// No page: the browser's own start page.
    case startPage
    /// A web page (http or https) that may be named: the one on screen, or the browser's own load
    /// on its way (`ShownAddress`).
    case web(URL)
    /// A page on screen that no site stands for, and what is shown in a site's place.
    case unnamed(String)

    /// `about:blank`, which a window shows until a page of its own commits.
    public static let blank = TabAddress.unnamed("about:blank")

    /// The page at `url`. Only the scheme of an address without a site is shown: the rest of a
    /// `data:` or `blob:` address is the page's to choose, and could read like a site's name.
    public static func page(at url: URL) -> TabAddress {
        switch url.scheme?.lowercased() {
        case "http", "https": .web(url)
        case "about", nil: .blank
        case let scheme?: .unnamed(scheme + ":")
        }
    }

    /// Whether this is the page on screen, and not one still on its way: `committed` is WebKit's
    /// committed address, which follows `pushState`, nil before the first page. What belongs to the
    /// page on screen (its title, its count of blocked loads) is not this address's before that.
    public func names(committed: URL?) -> Bool {
        self == (committed.map(TabAddress.page(at:)) ?? .blank)
    }

    /// The web address, nil without one: what may be bookmarked, shared, sent to a phone, looked
    /// up in the site settings or written into history.
    public var url: URL? {
        if case .web(let url) = self { return url }
        return nil
    }

    /// What the toolbar and the pill show in the address's place: a site's address, or
    /// `about:blank` and the like, which has no host and is never secure. Nil on the start page.
    public var shown: URL? {
        switch self {
        case .startPage: nil
        case .web(let url): url
        case .unnamed(let text): URL(string: text)
        }
    }

    /// The address that opens this tab's page again in a new engine: after a relaunch, or an idle
    /// tab's engine was freed. An opener's writing cannot come back; what the window was opened
    /// for (`asked`) can, else the last web page the tab had. The browser loads it anew, so it is
    /// that site's own page.
    public func reopening(asked: URL?, lastPage: URL?) -> URL? {
        switch self {
        case .startPage: nil
        case .web(let url): url
        case .unnamed: asked ?? lastPage
        }
    }
}
