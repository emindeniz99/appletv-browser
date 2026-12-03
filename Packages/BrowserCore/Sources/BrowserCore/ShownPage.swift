//
//  ShownPage.swift
//  BrowserCore
//
//  The page a tab shows while a load may be waiting to replace it. As soon as a main-frame load
//  starts, WebKit's `WKWebView.url` (and the tab's address after it) names the address being
//  loaded, while the old page stays on screen until the new one commits (docs/privacy.md,
//  Sign-in prompts and AutoFill). A page can start a load that never answers. So a choice that a
//  page's own request reaches is taken for the page on screen, and one that lets the page do more
//  must hold for the load waiting too: otherwise a page borrows the choices of any site it starts
//  loading (docs/bugs/2026-12-03-rule-guard-names-pending-site.md). The same rule is
//  `ExtensionScripting.mayInject` for extensions, `ElementPicker.Selection.site(inTabAt:)` for the
//  picker and `PageFill`'s origin for sign-in prompts.
//

import Foundation

public struct ShownPage: Equatable, Sendable {
    /// The address the main frame last committed: the page on screen. Nil before the first.
    public var committed: URL?
    /// `WKWebView.url`: the address being loaded while a load waits, else the committed one.
    public var loading: URL?

    public init(committed: URL?, loading: URL?) {
        self.committed = committed
        self.loading = loading
    }

    /// Whether `allows` holds for the page on screen and for the load waiting to replace it. A
    /// web view with no address (`loading` nil) waits for nothing.
    public func allows(_ allows: (URL?) -> Bool) -> Bool {
        allows(committed) && (loading.map { allows($0) } ?? true)
    }

    /// Whether `document`, the address a document read for itself in a world its page cannot
    /// reach (`location.href` in WebKit's client world), is the page on screen: it, the committed
    /// page and the load waiting are one site, as `SiteList` names it. False when any of them has
    /// no site, so a report from a page that is leaving, or from one that has gone, is not taken
    /// for the page that comes next.
    public func shows(_ document: URL?) -> Bool {
        guard let site = BlockingOffSites.site(of: document) else { return false }
        return BlockingOffSites.site(of: committed) == site && BlockingOffSites.site(of: loading) == site
    }
}
