//
//  PopupPolicy.swift
//  BrowserCore
//
//  When a page may open a window: only right after the user clicked into it, as other browsers
//  do. A window the page gets opens in a new tab; there is no limit on how many tabs are open.
//

import Foundation

public enum PopupPolicy {
    /// How long after the browser sends a click into the page that page may open a window. The
    /// page's handler runs a moment after the click; a timer or a page load never gets one.
    public static let userActivationWindow: TimeInterval = 2

    /// Whether a page's request for a window counts as the user's. `lastClick` is when the
    /// browser last clicked into the page, and nil once a window used that click.
    public static func allows(at date: Date, lastClick: Date?) -> Bool {
        guard let lastClick else { return false }
        let elapsed = date.timeIntervalSince(lastClick)
        return elapsed >= 0 && elapsed <= userActivationWindow
    }

    /// The same, with the site's choice in This Site: Block refuses every window, even right
    /// after a click; Allow lets every one through; nil is the rule above.
    public static func allows(at date: Date, lastClick: Date?, site: SitePopups?) -> Bool {
        switch site {
        case .block: return false
        case .allow: return true
        case nil: return allows(at: date, lastClick: lastClick)
        }
    }

    /// A userscript's `GM_openInTab`, which a page in the script's world may call too: never more
    /// than the page's own windows get. Block refuses it; otherwise only right after a click (or a
    /// script command, which counts as one). Allow does not let it through without a click: a
    /// page's windows without one open in the background and load only when shown, and a script's
    /// tab may open in front.
    public static func allowsScriptTab(at date: Date, lastClick: Date?, site: SitePopups?) -> Bool {
        site != .block && allows(at: date, lastClick: lastClick)
    }
}
