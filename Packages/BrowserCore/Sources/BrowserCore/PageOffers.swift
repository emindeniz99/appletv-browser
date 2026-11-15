//
//  PageOffers.swift
//  BrowserCore
//
//  What the page on screen offers right now, as rows at the top of the page menu above Zoom: a
//  redirect the browser stopped (C55). They come and go with the page; the menu's own eleven rows
//  keep their places under them.
//

import Foundation

/// One row the page offers in the page menu.
public enum PageOffer: Hashable, Sendable {
    /// Opens the redirect the browser stopped, once.
    case allowRedirect
    /// Sets the site's Automatic Redirects to Allow and opens the stopped redirect.
    case alwaysAllowRedirects

    /// A stable name for UI tests and the phone's screen list (`page.offer.<name>`).
    public var identifier: String {
        switch self {
        case .allowRedirect: "offer.allowRedirect"
        case .alwaysAllowRedirects: "offer.alwaysAllowRedirects"
        }
    }

    /// The order the rows are listed in.
    public static func ordered(_ offers: [PageOffer]) -> [PageOffer] {
        func rank(_ offer: PageOffer) -> Int {
            switch offer {
            case .allowRedirect: 10
            case .alwaysAllowRedirects: 11
            }
        }
        var seen = Set<PageOffer>()
        return offers.filter { seen.insert($0).inserted }.sorted { rank($0) < rank($1) }
    }
}
