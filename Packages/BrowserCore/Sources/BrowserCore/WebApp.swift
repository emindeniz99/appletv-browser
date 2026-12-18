//
//  WebApp.swift
//  BrowserCore
//
//  Favourites as web apps (C32; docs/roadmap/candidates/c32-favourites-web-apps.md). A favourite
//  marked Open as App opens in a tab of its own, which keeps its bookmark's id: the toolbar and the
//  pill stay away while that tab shows a page of the favourite's site, as an installed web app's
//  window shows no browser around it. Opened again, from the start page, the Top Shelf or On
//  Launch, it comes back to that tab, as an app comes back where it was.
//
//  The decisions live here so they are tested without the app: which pages count as the app's,
//  and which tab an app opens in.
//

import Foundation

public enum WebApp {
    /// Whether `page` is one of the app's pages: an http or https page on the favourite's site, its
    /// registrable domain (`MediaRequest.site`), so `www.` and `m.` of one site are one app and a
    /// sign-in on another site shows the browser around it again. The reading pill then says
    /// where the tab went: another site must never pass for the app.
    public static func isInScope(_ page: URL?, app: URL) -> Bool {
        guard let page, let pageSite = site(of: page), let appSite = site(of: app) else { return false }
        return pageSite == appSite
    }

    /// Where an app opens.
    public enum Placement<ID: Equatable & Sendable>: Equatable, Sendable {
        /// Its own tab, open already: shown as it is.
        case show(ID)
        /// The empty tab on screen (a start page with no page behind it) becomes the app's.
        case loadHere
        /// A new tab, on the side the request came from.
        case newTab
    }

    /// A tab as `placement` sees it.
    public struct Tab<ID: Equatable & Sendable>: Equatable, Sendable {
        public var id: ID
        /// The bookmark whose app the tab holds, if any.
        public var app: UUID?
        public var isPrivate: Bool
        /// The tab shows the start page and has no page behind it.
        public var isEmpty: Bool

        public init(id: ID, app: UUID?, isPrivate: Bool, isEmpty: Bool) {
            self.id = id
            self.app = app
            self.isPrivate = isPrivate
            self.isEmpty = isEmpty
        }
    }

    /// The tab for the app of bookmark `app`, asked for on the `isPrivate` side: its own tab on that
    /// side when one is open, so the app keeps where it was; else the empty tab on screen, so no
    /// empty tab is left behind; else a new one. A private request never takes a normal tab, nor
    /// the other way round: the side decides what the site may keep.
    public static func placement<ID>(app: UUID, isPrivate: Bool, tabs: [Tab<ID>], current: ID?) -> Placement<ID> {
        if let own = tabs.first(where: { $0.app == app && $0.isPrivate == isPrivate }) { return .show(own.id) }
        if let current, let shown = tabs.first(where: { $0.id == current }), shown.isEmpty,
            shown.isPrivate == isPrivate
        {
            return .loadHere
        }
        return .newTab
    }

    private static func site(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(percentEncoded: false), !host.isEmpty
        else { return nil }
        return MediaRequest.site(of: host)
    }
}
