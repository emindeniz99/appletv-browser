//
//  TabTitle.swift
//  BrowserCore
//
//  What a tab calls its page: the sidebar's row, All Tabs, History, a bookmark, Save for Later and
//  Send to Phone. WebKit gives a page's title once the page has said it, and says nothing for a page
//  that has none (JSON, a text file, a page without a `<title>`). The tab took only titles, so such a
//  page went by the name of the page before it, in History too
//  (docs/bugs/2026-12-23-untitled-page-keeps-the-last-pages-title.md).
//
//  A title belongs to the document that said it. It goes when another document commits, and already
//  when the tab names an address that is not on screen yet. A page without a title has none, and is
//  shown by its host (`BrowserTab.displayTitle`).
//

import Foundation

public struct TabTitle: Equatable, Sendable {
    public private(set) var text: String

    /// `saved` is a restored tab's title, which stands until its page has loaded again.
    public init(saved: String = "") { text = saved }

    /// The tab is on another address. `isOnScreen`: the page on screen went there itself
    /// (`pushState`, a fragment) and keeps its title; else the page is on its way
    /// (`TabAddress.names`), and the title is the one before it's.
    public mutating func addressChanged(isOnScreen: Bool) {
        if !isOnScreen { text = "" }
    }

    /// A document committed at `new`, where `old` was on screen before: nil for the tab's first page,
    /// which takes over a restored tab's title. A window's first page does not: that title is what
    /// its opener wrote. The same page loaded again keeps its name until it says it anew.
    public mutating func committed(from old: URL?, to new: URL?, isWindow: Bool) {
        guard let old else {
            if isWindow { text = "" }
            return
        }
        if old.normalizedForComparison != new?.normalizedForComparison { text = "" }
    }

    /// WebKit's title for the page on screen; `isOnScreen` as in `addressChanged`. It is nil or empty
    /// before the page has said its title and when it has none.
    public mutating func said(_ title: String?, isOnScreen: Bool) {
        if isOnScreen, let title, !title.isEmpty { text = title }
    }

    /// The page has loaded, and `title` is all WebKit has: a page that has no title now loses the name
    /// that waited for it. One it sets later still comes (`said`).
    public mutating func finished(_ title: String?) {
        if title?.isEmpty != false { text = "" }
    }
}
