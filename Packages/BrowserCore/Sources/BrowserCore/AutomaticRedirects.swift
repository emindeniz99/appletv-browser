//
//  AutomaticRedirects.swift
//  BrowserCore
//
//  Block Automatic Redirects (C55): a main-frame navigation to another site that no user action
//  started, such as a timer or a script sending the page to an ad host, is stopped on the sites
//  where it is on. Off everywhere by default (owner, 2026-11-15); a site turns it on in Website
//  Settings, and Settings > General turns it on for every site.
//
//  What counts as a user action. WebKit's own word is no help here: the browser's clicks are
//  synthetic (a script's `click()`), so WebKit sees no user gesture on any of them, and a page's
//  timer that calls `click()` on a link reports a link activation (`WKNavigationTypeLinkActivated`)
//  just as the user's click does. So the browser keeps its own record, as it does for pop-ups
//  (`PopupPolicy`): when it last clicked into the page or loaded an address itself. A navigation
//  within `activationWindow` of that, before the next page commits, is the user's: the HTML
//  standard's transient activation, which browsers keep for about five seconds and which ends
//  with the document. The rest is allowed when it stays on the page's site, moves through history,
//  continues a load already allowed (a server redirect), posts a form, or goes back to a site the
//  user came through since their last action: sign-in (OAuth, OpenID Connect, SAML) and payment
//  (3-D Secure) flows hand back to the site that sent the user, by a script or an auto-submitted
//  form, with no click. A search engine's bounce page the user clicked a result into (Bing's
//  `/ck/a`, Brave Search's `/go/`, DuckDuckGo's `/l/`), or X's `t.co`, may send them on: its only job is to forward
//  the result, by a script that runs once the page is up. What is left, a page sending the user to
//  a site they never chose, is stopped, and the page menu offers it: Allow Once loads it as the
//  browser's own load, and Always Allow on This Site sets the site to Allow.
//
//  The bounce paths come from wBlock's redirect guard (commit 3920898, GPL-3.0; the idea and the
//  public URL paths only, no code). wBlock lets those pages through whoever opened them; here only
//  a bounce page the user's own load committed counts.
//

import Foundation

/// Automatic Redirects for one site, instead of Settings' Block Automatic Redirects.
public enum SiteRedirects: String, Codable, CaseIterable, Sendable {
    /// A navigation to another site that no user action started is stopped.
    case block
    /// Every navigation goes ahead, as without the setting.
    case allow

    /// Whether the site's pages stop automatic redirects: its own choice, else Settings'.
    public static func blocks(site: SiteRedirects?, settings: Bool) -> Bool {
        switch site {
        case .block: true
        case .allow: false
        case nil: settings
        }
    }
}

/// One tab's record of what the user started, and the decision for each main-frame navigation.
public struct RedirectGuard: Equatable, Sendable {
    /// How long a click into the page, or a load the browser started, counts for the navigation
    /// it causes: a click's handler may first fetch something, then set `location`. Chrome and
    /// Firefox keep a transient activation for 5 s.
    public static let activationWindow: TimeInterval = 5
    /// How long an allowed load may go on before a navigation is no longer taken for its server
    /// redirect: a load WebKit never reports the end of (a jump within the page) must not leave
    /// the door open.
    public static let loadWindow: TimeInterval = 30
    /// How many sites the chain keeps since the user's last action.
    public static let chainLimit = 8

    /// Why a navigation goes ahead.
    public enum Reason: String, Equatable, Sendable {
        /// Within the activation window of the user's click or the browser's own load.
        case userAction
        /// A server redirect, or the next step, of a main-frame load already allowed.
        case continuesLoad
        /// Back, Forward or Reload.
        case history
        /// Nothing is on screen yet: the tab's first page.
        case noPage
        /// The same site (registrable domain) as the page on screen.
        case sameSite
        /// Not a web address: other rules decide (`NavigationPolicy`, the app links).
        case notWeb
        /// A form the page posted, the way sign-in and payment flows hand back.
        case postedForm
        /// Back to a site the user came through since their last action: a sign-in's return.
        case backToChain
        /// From a search engine's bounce page the user clicked a result into, to that result.
        case searchBounce
        /// Blocking is not on for the page's site.
        case notBlocking
    }

    public enum Verdict: Equatable, Sendable {
        case allow(Reason)
        /// Stopped: `target` is where the page wanted to go.
        case block(target: URL)
    }

    private var activation: Date?
    private var loadStarted: Date?
    private var chain: [String] = []
    /// The page on screen is a search engine's bounce page that a load the user started committed.
    private var onClickedBounce = false

    public init() {}

    /// The browser clicked into the page, or loaded an address itself (typed, a bookmark, a
    /// phone's link). `page` is the page on screen: the chain starts again from its site.
    public mutating func userActed(at now: Date, on page: URL?) {
        activation = now
        chain = Self.site(of: page).map { [$0] } ?? []
    }

    /// Whether the user's last action is recent enough to count for a navigation now: what an
    /// app's link needs before it opens another app.
    public func isUserActivated(at now: Date) -> Bool {
        guard let activation else { return false }
        return Self.within(now, since: activation, Self.activationWindow)
    }

    /// A main-frame load committed `url`: the activation ends with the document it was given to,
    /// and the page's site joins the chain.
    public mutating func committed(_ url: URL?) {
        // A bounce page counts only when the user's load brought it: a page's own timer that steps
        // onto its engine's bounce page (same site, allowed) gets no pass for the next hop.
        onClickedBounce = loadStarted != nil && url.map(Self.isSearchBounce) == true
        activation = nil
        loadStarted = nil
        if let site = Self.site(of: url), chain.last != site {
            chain.append(site)
            if chain.count > Self.chainLimit { chain.removeFirst(chain.count - Self.chainLimit) }
        }
    }

    /// A main-frame load failed or was cancelled before it committed.
    public mutating func loadEnded() {
        loadStarted = nil
    }

    /// The decision for a main-frame navigation from `page` (the page on screen) to `target`.
    /// `blocking` is the page's site's Automatic Redirects. A navigation the user started that
    /// loads a new document is remembered, so its server redirects are let through.
    public mutating func decide(
        to target: URL, from page: URL?, kind: NavigationKind, method: String?, blocking: Bool, now: Date
    ) -> Verdict {
        let verdict = verdict(to: target, from: page, kind: kind, method: method, blocking: blocking, now: now)
        // Only a load the user started passes its server redirects on; a load the page started
        // (within its site, a posted form) has each of its hops judged again, or a page could
        // step onto its own site and let the server send it on to an ad host.
        switch verdict {
        case .allow(.userAction), .allow(.history), .allow(.noPage), .allow(.searchBounce):
            if !Self.isSameDocument(target, page) { loadStarted = now }
        case .allow(.continuesLoad):
            break
        case .allow, .block:
            loadStarted = nil
        }
        return verdict
    }

    private func verdict(
        to target: URL, from page: URL?, kind: NavigationKind, method: String?, blocking: Bool, now: Date
    ) -> Verdict {
        switch kind {
        case .backForward, .reload, .formResubmitted: return .allow(.history)
        case .linkActivated, .formSubmitted, .other: break
        }
        guard let targetSite = Self.site(of: target) else { return .allow(.notWeb) }
        if let activation, Self.within(now, since: activation, Self.activationWindow) { return .allow(.userAction) }
        if let loadStarted, Self.within(now, since: loadStarted, Self.loadWindow) { return .allow(.continuesLoad) }
        guard let pageSite = Self.site(of: page) else { return .allow(.noPage) }
        if pageSite == targetSite { return .allow(.sameSite) }
        if kind == .formSubmitted, method?.uppercased() == "POST" { return .allow(.postedForm) }
        if chain.contains(targetSite) { return .allow(.backToChain) }
        if onClickedBounce, let page, Self.isSearchBounce(page) { return .allow(.searchBounce) }
        guard blocking else { return .allow(.notBlocking) }
        return .block(target: target)
    }

    private static func within(_ now: Date, since start: Date, _ window: TimeInterval) -> Bool {
        let elapsed = now.timeIntervalSince(start)
        return elapsed >= 0 && elapsed <= window
    }

    /// The registrable domain of a web address (`MediaRequest.site(of:)`), nil for anything else.
    static func site(of url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(percentEncoded: false), !host.isEmpty
        else { return nil }
        return MediaRequest.site(of: host)
    }

    /// A search engine's page that only forwards a clicked result to its site: Bing's `/ck/a`,
    /// Brave Search's `/go/`, DuckDuckGo's `/l/`. Google's `/url` never reaches the guard: link
    /// cleaning unwraps it on the click, as it does DuckDuckGo's when the link carries the target.
    /// X's `t.co` counts too: every outside link on X goes through it, and it answers a browser with
    /// a script that sends the tab on, not with a server redirect.
    static func isSearchBounce(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
            let host = url.host(percentEncoded: false)?.lowercased()
        else { return false }
        let path = url.path(percentEncoded: true)
        switch host {
        case "www.bing.com", "bing.com": return path == "/ck/a" || path.hasPrefix("/ck/a/")
        case "search.brave.com": return path.hasPrefix("/go/")
        case "duckduckgo.com": return path.hasPrefix("/l/")
        case "t.co": return path.count > 1
        default: return host.hasSuffix(".duckduckgo.com") && path.hasPrefix("/l/")
        }
    }

    /// A jump within the page (only the fragment differs) loads no document.
    private static func isSameDocument(_ target: URL, _ page: URL?) -> Bool {
        guard let page, target.fragment != nil else { return false }
        return withoutFragment(target) == withoutFragment(page)
    }

    private static func withoutFragment(_ url: URL) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = nil
        return parts?.string ?? url.absoluteString
    }
}
