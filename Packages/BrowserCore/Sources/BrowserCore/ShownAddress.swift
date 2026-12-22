//
//  ShownAddress.swift
//  BrowserCore
//
//  The address a tab names in the toolbar and the status capsule while a main-frame load waits.
//  WebKit's `url` names the address being loaded as soon as the load starts, and the old page
//  stays on screen, and keeps running, until the new one commits. A page that starts a load of
//  another site which never answers could then sit under that site's name and lock: the address
//  bar spoof browsers guard against (docs/bugs/2026-12-07-toolbar-names-pending-load.md).
//
//  The rule is Chromium's (`NavigationControllerImpl::GetVisibleEntry`): the address being loaded
//  is shown only for a load the browser started (a typed address, a bookmark, the phone's link,
//  the tab's first page, Back and Forward from the remote), followed through its server
//  redirects. A load the page started, a link click included, leaves the page on screen named
//  until the next page commits. The browser's clicks are a script's `click()`, so a link the user
//  clicked and one a page's timer clicked reach WebKit alike (`RedirectGuard`); both count as the
//  page's. The status capsule shows the load's progress either way.
//
//  A page's window (`window.open`) is stricter than Chromium: it is named only once a page of its
//  own has committed, whoever started the load. Until then its document is the opener's to write
//  into (docs/bugs/2026-12-22-window-names-uncommitted-address.md). Chromium names the pending
//  address there until another page touches the document (`IsUnmodifiedBlankTab`); WebKit does not
//  tell an app that. Firefox never trusts a window with an opener for its address before that
//  (`checkEmptyPageOrigin`), which is this rule.
//
//  The same record lets the start page hold the page under it: a load the page starts there is
//  refused (`BrowserTab`, docs/bugs/2026-12-07-start-page-over-live-page.md).
//

import Foundation

public struct ShownAddress: Equatable, Sendable {
    /// What the browser asked WebKit for and WebKit has not decided yet.
    public enum Expected: Equatable, Sendable {
        /// A load of this address (`load(_:)`, the tab's first page).
        case address(URL)
        /// Back, Forward, a step in Tab History or a reload: WebKit picks the address from the
        /// tab's own list.
        case history
    }

    /// Who started the main-frame load waiting to commit.
    public enum Pending: Equatable, Sendable {
        case browser
        case page
    }

    public private(set) var expected: Expected?
    public private(set) var pending: Pending?
    /// The tab's web view is a page's window (`PageWindow.Opening.window`).
    private let isWindow: Bool

    public init(isWindow: Bool = false) {
        self.isWindow = isWindow
    }

    /// The browser is about to ask WebKit for `expected`.
    public mutating func browserStarts(_ expected: Expected) {
        self.expected = expected
    }

    /// Whether WebKit's main-frame navigation to `target` is the browser's: the load it asked
    /// for, or a server redirect of a load of its own. Anything else, a redirect of the page's
    /// own load included, is the page's.
    public func isBrowsers(_ target: URL, kind: NavigationKind, isRedirect: Bool) -> Bool {
        if isRedirect { return pending == .browser }
        switch expected {
        case .address(let wanted):
            return wanted.normalizedForComparison == target.normalizedForComparison
        case .history:
            return kind == .backForward || kind == .reload
        case nil:
            return false
        }
    }

    /// WebKit goes ahead with a main-frame navigation `isBrowsers` judged. A new navigation
    /// replaces the one before it, so a page's load that follows the browser's takes the name away
    /// again.
    public mutating func started(byBrowser: Bool, isRedirect: Bool) {
        if !isRedirect { expected = nil }
        pending = byBrowser ? .browser : .page
    }

    /// A main-frame document committed: nothing waits.
    public mutating func committed() {
        pending = nil
    }

    /// What the tab is on. `committed` is the page on screen (`-[WKWebView _committedURL]`, which
    /// follows `pushState` too), `loading` WebKit's `url`. While the page's own load waits, the page
    /// on screen; else WebKit's address, which is the browser's load or the page itself. A window
    /// that has committed nothing is a blank page, whatever it loads. Nil when a tab of the
    /// browser's own has committed nothing and loads nothing: it stays on what the browser asked for.
    public func named(committed: URL?, loading: URL?) -> TabAddress? {
        if isWindow, committed == nil { return .blank }
        return (pending == .page ? committed : loading ?? committed).map(TabAddress.page(at:))
    }

    /// What the tab is on as the browser asks for `url`, before WebKit has started the load.
    public func asked(for url: URL, committed: URL?) -> TabAddress {
        isWindow && committed == nil ? .blank : .page(at: url)
    }
}
