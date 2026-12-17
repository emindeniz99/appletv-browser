//
//  PopupGuard.swift
//  BrowserCore
//
//  Which window a click lets a page open, and the tab-under guard after it (docs/engine.md,
//  Pop-ups and tab-unders). `PopupPolicy` alone let a page open one window within 2 s of any
//  click, wherever it landed, and ad sites rode on that: a press on a video thumbnail (a link)
//  let the page's click handler open an ad on top (a pop-under), or open the real page in the new
//  tab and send the user's own tab to an ad (a tab-under). The owner's rule (2026-12-05):
//
//  - A click on a link (an `a` or `area` with an address, the element clicked or an ancestor)
//    lets the page open a window only to that link's own address. A window to any other address
//    is refused and the link opens as it would; when the page's handler also cancelled the
//    link's own navigation, the browser opens the link itself.
//  - A click on anything else keeps `PopupPolicy`'s rule: one window within 2 s. Sign-in and
//    share buttons open their windows as before.
//  - Right after a page opened a window, or had one refused by the link rule, a navigation of
//    its own tab to another site that the user did not start is refused for
//    `tabUnderWindow` seconds.
//  - This Site > Pop-ups Allow and Block are unchanged. Allow also turns the tab-under guard off:
//    the user trusts that site's windows. Block refuses every window, so nothing is opened and
//    nothing arms the guard.
//
//  Where the click landed is read by the click script in the browser's own content world before
//  the click's events go out (`PageFunctions.clickedLink`), so the page learns nothing of it.
//  Idea after sofa-tv-browser `63e7fff` and the Nebula fork's `d4b63bc` and `70b407a`
//  (docs/SOURCES.md); no code from either.
//

import Foundation

public struct PopupGuard: Equatable, Sendable {
    /// How long after a page opened a window a navigation of its own tab to another site is
    /// refused, unless the user started it. Chrome's tab-under experiment had no timer: it held
    /// from the window until the user's next gesture in the tab, and only while the tab was in
    /// the background. A tab-under fires in the same click handler or a moment later, while a
    /// person who finishes a sign-in or a payment in the new tab takes longer than this, so the
    /// opener's own move after such a flow is not caught.
    public static let tabUnderWindow: TimeInterval = 10
    /// How long a load the guard let through may go on before a navigation is no longer taken
    /// for its server redirect (`RedirectGuard.loadWindow`).
    public static let loadWindow: TimeInterval = RedirectGuard.loadWindow

    /// What becomes of a page's request for a window.
    public enum WindowVerdict: Equatable, Sendable {
        /// A new tab; in the background when no click asked for it (This Site > Pop-ups > Allow).
        case open(inBackground: Bool)
        /// Refused. `notice`: say so ("Blocked a pop-up"); the rest of a burst after an honoured
        /// window is dropped quietly. `openLink`: the browser opens the clicked link in the tab
        /// itself, because the page cancelled the link's own navigation.
        case refuse(notice: Bool, openLink: URL?)
    }

    /// The last click into the page; nil once a window used it.
    private var click: Date?
    /// The click whose window the page already used, for the quiet rest of a burst.
    private var usedClick: Date?
    /// The link the last click landed on, nil when it landed on anything else.
    private var link: URL?
    /// Whether the page cancelled the link's own navigation; nil until the click's events have
    /// gone out, or when the browser cannot tell (a WebKit click nothing saw).
    private var cancelled: Bool?
    /// A window to another address than the link's was refused for this click.
    private var refusedForLink = false
    /// The browser already opened the link for this click.
    private var linkOpened = false
    /// When the tab-under guard was armed; nil when it is off.
    private var armed: Date?
    /// Addresses the opener may still go to while armed: the clicked link, the browser's own loads.
    private var allowed: [String] = []
    /// A load the guard let through as the user's (the link, the browser's own, history): its
    /// server redirects go through, and its commit ends the guard.
    private var userLoad: Date?

    public init() {}

    // MARK: The click

    /// The browser clicked into the page (or the user ran a script's command, which counts as a
    /// click on nothing in particular). A new user action in the tab ends the tab-under guard.
    public mutating func clicked(at now: Date) {
        click = now
        link = nil
        cancelled = nil
        refusedForLink = false
        linkOpened = false
        disarm()
    }

    /// The click script found what the click lands on, before sending its events: `link` is the
    /// link's address, nil for anything that is not a link (`ClickedLink`).
    public mutating func clickFound(link: URL?) {
        self.link = link
    }

    /// The click's events went out. `cancelled`: the page's handler cancelled the click's
    /// default action (`dispatchEvent` returned false), nil when the browser cannot tell. Returns
    /// the link for the browser to open in the tab when a window to another address was already
    /// refused for this click and the page cancelled the link, so nothing would have opened.
    public mutating func clickLanded(cancelled: Bool?) -> URL? {
        self.cancelled = cancelled
        return linkToOpen()
    }

    /// What a page's request for a window to `url` gets at `now`. `site` is This Site > Pop-ups
    /// for the page on screen (`strictest`).
    public mutating func window(to url: URL, at now: Date, site: SitePopups?) -> WindowVerdict {
        let clicked = PopupPolicy.allows(at: now, lastClick: click)
        switch site {
        case .block:
            return .refuse(notice: !PopupPolicy.allows(at: now, lastClick: usedClick), openLink: nil)
        case .allow:
            if clicked { useClick() }
            return .open(inBackground: !clicked)
        case nil:
            break
        }
        guard clicked else {
            return .refuse(notice: !PopupPolicy.allows(at: now, lastClick: usedClick), openLink: nil)
        }
        if let link, !Self.sameAddress(url, link) {
            refusedForLink = true
            arm(at: now)
            return .refuse(notice: true, openLink: linkToOpen())
        }
        useClick()
        arm(at: now)
        return .open(inBackground: false)
    }

    /// `GM_openInTab` and the like (`PopupPolicy.allowsScriptTab`), unchanged by the link rule:
    /// one tab right after a click, none where Pop-ups is Block. A tab it opens uses the click.
    public mutating func scriptTab(at now: Date, site: SitePopups?) -> Bool {
        guard PopupPolicy.allowsScriptTab(at: now, lastClick: click, site: site) else { return false }
        useClick()
        return true
    }

    // MARK: The opener's own navigations

    /// Whether a main-frame navigation of this tab from `page` (the page on screen) to `target`
    /// goes ahead. While the guard is armed, one to another site is refused unless the user
    /// started it: the clicked link, the browser's own load, Back, Forward or Reload, or a server
    /// redirect of one of those.
    public mutating func allowsNavigation(to target: URL, from page: URL?, kind: NavigationKind, at now: Date) -> Bool {
        guard let armed, Self.within(now, since: armed, Self.tabUnderWindow) else {
            disarm()
            return true
        }
        switch kind {
        case .backForward, .reload, .formResubmitted:
            userLoad = now
            return true
        case .linkActivated, .formSubmitted, .other:
            break
        }
        if allowed.contains(Self.withoutFragment(target)) {
            userLoad = now
            return true
        }
        if let userLoad, Self.within(now, since: userLoad, Self.loadWindow) { return true }
        guard let targetSite = RedirectGuard.site(of: target), let pageSite = RedirectGuard.site(of: page) else {
            return true
        }
        return targetSite == pageSite
    }

    /// The browser loads `url` itself (typed, a bookmark, the clicked link it opens for the
    /// user): the guard lets it through and ends when it commits.
    public mutating func browserLoads(_ url: URL) {
        guard armed != nil else { return }
        allowed.append(Self.withoutFragment(url))
    }

    /// A main-frame load committed. One the guard let through as the user's ends the guard: the
    /// user got where they asked to go.
    public mutating func committed() {
        if userLoad != nil { disarm() }
        userLoad = nil
    }

    /// A main-frame load failed or was cancelled before it committed.
    public mutating func loadEnded() {
        userLoad = nil
    }

    /// Whether the tab-under guard is on at `now`.
    public func isArmed(at now: Date) -> Bool {
        guard let armed else { return false }
        return Self.within(now, since: armed, Self.tabUnderWindow)
    }

    // MARK: Helpers

    /// The choice that holds for the page on screen and the load waiting to replace it
    /// (`ShownPage`), given each one's: Block when any says Block, Allow only when all say Allow,
    /// else the default rule. A page cannot borrow Allow from a site it started loading.
    public static func strictest(_ choices: [SitePopups?]) -> SitePopups? {
        if choices.contains(.block) { return .block }
        if !choices.isEmpty, choices.allSatisfy({ $0 == .allow }) { return .allow }
        return nil
    }

    /// Whether `a` and `b` name the same address, the fragment aside: a page that shows the link
    /// already (a script moved it there) needs no load of it.
    public static func sameAddress(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b else { return false }
        return withoutFragment(a) == withoutFragment(b)
    }

    private mutating func useClick() {
        usedClick = click
        click = nil
    }

    private mutating func arm(at now: Date) {
        if !isArmed(at: now) { allowed = [] }
        armed = now
        if let link { allowed.append(Self.withoutFragment(link)) }
    }

    private mutating func disarm() {
        armed = nil
        allowed = []
        userLoad = nil
    }

    private mutating func linkToOpen() -> URL? {
        guard refusedForLink, cancelled == true, !linkOpened, let link else { return nil }
        linkOpened = true
        return link
    }

    private static func within(_ now: Date, since start: Date, _ window: TimeInterval) -> Bool {
        let elapsed = now.timeIntervalSince(start)
        return elapsed >= 0 && elapsed <= window
    }

    static func withoutFragment(_ url: URL) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = nil
        return parts?.string ?? url.absoluteString
    }
}

/// The link a browser click lands on, from the click script's answer (`PageScripts.click`): the
/// `href` of the nearest `a` or `area` with one, from the element clicked up through shadow
/// hosts and slots, read in the browser's own world. Only a web address that leaves the
/// document counts: `href="#"` and `javascript:` links are buttons in all but name, and sign-in
/// buttons are often written that way.
public enum ClickedLink {
    /// The link in a click script's answer (`link`, and `doc`, the clicked document's address),
    /// or nil when the click landed on anything else.
    public static func address(inClickResult json: String?) -> URL? {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return address(href: object["link"] as? String, document: object["doc"] as? String)
    }

    /// Whether a click script's answer says the page cancelled the click (`cancelled`), nil when
    /// it does not say (a run that sent no events).
    public static func cancelled(inClickResult json: String?) -> Bool? {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object["cancelled"] as? Bool
    }

    /// Whether the page cancelled a click WebKit sent (Trusted Clicks), from
    /// `PageScripts.clickCancelled`: nil when no click event was seen, as when WebKit's click
    /// landed somewhere the click script did not watch.
    public static func cancelled(inWatchAnswer answer: String?) -> Bool? {
        switch answer {
        case "true": true
        case "false": false
        default: nil
        }
    }

    public static func address(href: String?, document: String?) -> URL? {
        guard let href, let url = URL(string: href), let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https", url.host(percentEncoded: false)?.isEmpty == false
        else { return nil }
        if let document, let page = URL(string: document), PopupGuard.sameAddress(url, page) { return nil }
        return url
    }
}
