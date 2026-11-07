//
//  TabOpening.swift
//  BrowserCore
//
//  Who may open a tab, and what happens at the tab cap. A page opens windows only right after
//  the user clicked into it, as other browsers do; and only the user's own New Tab may close a
//  tab to make room. A page or a link from outside the app that meets the cap gets nothing.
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
}

public enum TabOpening {
    /// Who asked for the tab.
    public enum Requester: Equatable, Sendable {
        /// New Tab in the menu or the tab overview, a reopened tab.
        case user
        /// A page's window or `target=_blank` link.
        case page
        /// A link from outside the app (Top Shelf, `appletvbrowser://open`).
        case outside
    }

    public enum Decision: Equatable, Sendable {
        case open
        /// Close the oldest tab the user is not on, then open.
        case closeOldestFirst
        /// Open nothing.
        case refuse
    }

    /// What opening one more tab does when `openTabs` are open and at most `maxTabs` may be.
    /// Only the user's own request closes a tab; nothing a page or another app asks for does.
    public static func decide(openTabs: Int, maxTabs: Int, requester: Requester) -> Decision {
        if openTabs < maxTabs { return .open }
        return requester == .user ? .closeOldestFirst : .refuse
    }
}
