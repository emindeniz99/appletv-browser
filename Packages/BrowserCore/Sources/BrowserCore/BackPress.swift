//
//  BackPress.swift
//  BrowserCore
//
//  What the Siri Remote's Back does once nothing on the page claims it (DESIGN.md, The remote;
//  design stage 6a). The page's own layers come first and stay in the app (the element picker,
//  page full screen, an enlarged video, an error screen over an older page, Scroll and Drag mode);
//  this decides the rest: the sidebar, the toolbar, the tab's history, the tab that opened this
//  one, and when tvOS gets the press and leaves the app.
//
//  Which tab opened which (`TabOpeners`) is kept in memory only and is not restored after a
//  relaunch (owner, 2026-11-12 and 2026-11-13).
//

import Foundation

public enum BackPress: Equatable, Sendable {
    /// The sidebar closes; the toolbar stays.
    case closeSidebar
    /// The toolbar that Play/Pause or Up raised goes; focus back to the page.
    case collapseToolbar
    /// Back a page in this tab.
    case goBack
    /// This tab closes and the tab that opened it shows.
    case returnToOpener
    /// The toolbar comes up; a Back right after it leaves the app.
    case raiseToolbar
    /// This empty tab closes and the previous one shows.
    case closeTab
    /// tvOS gets the press: the app goes to the Home Screen, as Back does at the top of any tvOS app.
    case leaveApp

    /// - Parameters:
    ///   - toolbar: the toolbar's state, and what raised it.
    ///   - isEmptyTab: the tab shows the start page (it has no page).
    ///   - canGoBack: the tab has a page to go back to.
    ///   - hasOpener: another open tab opened this one (`TabOpeners`).
    ///   - hasOtherTabs: this is not the only tab.
    public static func action(
        toolbar: ToolbarState, raisedBy: ToolbarRaise?, isEmptyTab: Bool, canGoBack: Bool, hasOpener: Bool,
        hasOtherTabs: Bool
    ) -> BackPress {
        if toolbar == .expandedWithSidebar { return .closeSidebar }
        if isEmptyTab {
            // The start page, where the toolbar always shows (owner, 2026-11-14).
            if hasOpener { return .returnToOpener }
            return hasOtherTabs ? .closeTab : .leaveApp
        }
        if toolbar.isExpanded {
            // A second Back right after the one that raised it: the top level of the app.
            return raisedBy == .back ? .leaveApp : .collapseToolbar
        }
        if canGoBack { return .goBack }
        return hasOpener ? .returnToOpener : .raiseToolbar
    }
}

/// Which tab opened which, for Back on a tab's first page. A link in a new tab and `window.open`
/// keep their opener while the tab stays on its first page; a New Tab counts as opened by the tab
/// you were on only until it loads a page. A page's window also keeps its opener's web view while
/// it is open (`hasOpenWindow`, `IdleTabs`).
public struct TabOpeners<ID: Hashable & Sendable>: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A link opened in a new tab (the user's, or a `target=_blank` link or form), or a
        /// userscript's tab.
        case link
        /// A window the page's script opened (`window.open`).
        case window
        /// New Tab, from the toolbar or the menu.
        case newTab
    }

    private struct Entry: Equatable, Sendable {
        var opener: ID
        var kind: Kind
    }

    private var openers: [ID: Entry] = [:]

    public init() {}

    public mutating func opened(_ tab: ID, by opener: ID, as kind: Kind) {
        guard tab != opener else { return }
        openers[tab] = Entry(opener: opener, kind: kind)
    }

    /// The tab that opened `tab`, if it is still open.
    public func opener(of tab: ID) -> ID? { openers[tab]?.opener }

    /// Whether a window `tab`'s page opened is still open.
    public func hasOpenWindow(_ tab: ID) -> Bool {
        openers.values.contains { $0.opener == tab && $0.kind == .window }
    }

    /// `tab` loaded a page: a New Tab is no longer the opener's.
    public mutating func loadedPage(_ tab: ID) {
        if openers[tab]?.kind == .newTab { openers[tab] = nil }
    }

    /// `tab` closed: it opens nothing any more, and nothing remembers it as its opener.
    public mutating func closed(_ tab: ID) {
        openers[tab] = nil
        openers = openers.filter { $0.value.opener != tab }
    }
}
