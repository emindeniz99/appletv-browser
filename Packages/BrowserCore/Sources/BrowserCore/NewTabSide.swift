//
//  NewTabSide.swift
//  BrowserCore
//
//  Which side of the "N Tabs | Private N" switch a new tab opens on. A new tab never takes the viewer
//  out of private browsing by itself: New Tab on the toolbar in a private tab opened a normal tab,
//  and the pages opened next went into history
//  (docs/bugs/2026-12-08-new-tab-from-private-opens-normal.md). Safari's + in private browsing
//  opens a private tab too.
//

import Foundation

public enum NewTabSide {
    /// How the tab opens.
    public enum Opener: Equatable, Sendable {
        /// New Tab on the toolbar, in the menu or from the phone: the shown tab's side.
        case newTab
        /// A link or window a page opens in a new tab: its own tab's side.
        case link
        /// A page from outside the browser (Top Shelf, Siri, a deep link, a link the phone shares):
        /// the shown tab's side.
        case outside
        /// The viewer picked the side: New Tab on one side of the sidebar or All Tabs, New Private
        /// Tab, Open in New Private Tab.
        case picked(TabSide)
        /// Reopen Closed Tab: only normal tabs are kept as closed, so it reopens a normal one.
        case reopen
        /// An extension: always normal, since extensions never reach a private tab
        /// (docs/bugs/2026-11-15-extension-reaches-private-tab.md).
        case `extension`
    }

    /// The side for a tab opened by `opener` from a tab on `from` (nil: no tab), before Guest,
    /// where every tab is private.
    public static func side(for opener: Opener, from: TabSide?) -> TabSide {
        switch opener {
        case .newTab, .link, .outside: from ?? .normal
        case .picked(let side): side
        case .reopen, .extension: .normal
        }
    }
}
