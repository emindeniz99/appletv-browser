//
//  PageStyleSheet.swift
//  BrowserCore
//
//  A style sheet WebKit applies to a page itself, as a user style sheet (`_WKUserStyleSheet`,
//  private WebKit API): it is in no element, in neither `document.styleSheets` nor
//  `adoptedStyleSheets`, so the page cannot read its text or remove it, and WebKit applies a
//  change to the pages already open. Safari's own web extensions get `scripting.insertCSS` the
//  same way; uBlock Origin and Brave insert their cosmetic CSS with the user origin for the same
//  reason (docs/bugs/2026-11-16-page-sees-site-rules-style.md compares the ways). The user's site
//  rules (`SiteStyleRules`), Dark Pages' filter, extensions' CSS (`ExtensionStyleSheets`) and the
//  block lists' CSS (`AdvancedStyleSheets`) come this way.
//

import Foundation

public struct PageStyleSheet: Equatable, Hashable, Sendable {
    /// Where the sheet sits in the cascade (`_WKUserStyleLevel`).
    public enum Level: Int, Sendable {
        /// The user's origin: its `!important` beats the page's, its `!important` inline styles
        /// too, so the page cannot show what it hides; its other declarations lose to the page's.
        case user = 0
        /// The page's own origin, ahead of the page's style sheets: it cascades as page CSS does,
        /// winning by specificity or `!important`, and losing a tie to the page's sheets.
        case author = 1
    }

    public var source: String
    public var level: Level
    /// WebKit's match patterns (`UserContentURLPattern`): the documents whose address matches one
    /// get the sheet. WebKit checks each document's own address, so the sheet never reaches a
    /// page of another site, also not while a load of this one is under way.
    public var patterns: [String]
    /// Documents whose address matches one of these never get the sheet (an extension's
    /// `exclude_matches`).
    public var excludePatterns: [String]
    /// False: every frame's document is matched, not only the top one's (an extension's
    /// `all_frames`).
    public var mainFrameOnly: Bool

    public init(
        source: String, level: Level, patterns: [String], excludePatterns: [String] = [], mainFrameOnly: Bool = true
    ) {
        self.source = source
        self.level = level
        self.patterns = patterns
        self.excludePatterns = excludePatterns
        self.mainFrameOnly = mainFrameOnly
    }

    /// The patterns for `site` and its subdomains over http and https (`*` is both in WebKit's
    /// patterns), or none for a text that is not a site (`SiteStyleRules.isSite`): a site of `*`,
    /// or one with a `/`, would make a pattern for every page.
    public static func patterns(forSite site: String) -> [String] {
        guard SiteStyleRules.isSite(site) else { return [] }
        return ["*://\(site)/*", "*://*.\(site)/*"]
    }

    /// The pattern for `host` alone over http and https, without its subdomains, for rules worked
    /// out for that host (`AdvancedStyleSheets`); none for a text that is not a host.
    public static func patterns(forHost host: String) -> [String] {
        SiteStyleRules.isSite(host) ? ["*://\(host)/*"] : []
    }
}
