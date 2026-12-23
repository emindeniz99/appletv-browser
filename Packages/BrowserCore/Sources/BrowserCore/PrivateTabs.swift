//
//  PrivateTabs.swift
//  BrowserCore
//
//  What a private tab may leave behind: nothing. The saved session, written so tabs come back
//  after a relaunch, skips private tabs entirely.
//

import Foundation

public enum PrivateTabs {
    /// The part of the tab list that may be written to disk: the normal tabs, in order, and the
    /// tab to select after a relaunch. When the selected tab is private, the selection moves to
    /// the nearest normal tab before it, or after it when there is none before.
    public static func savedSession(tabs: [(id: UUID, isPrivate: Bool)], selected: UUID?) -> (
        ids: [UUID], selected: UUID?
    ) {
        let ids = tabs.filter { !$0.isPrivate }.map(\.id)
        guard let selected, let index = tabs.firstIndex(where: { $0.id == selected }) else {
            return (ids, ids.first)
        }
        if !tabs[index].isPrivate { return (ids, selected) }
        let before = tabs[..<index].last { !$0.isPrivate }
        let after = tabs[tabs.index(after: index)...].first { !$0.isPrivate }
        return (ids, (before ?? after)?.id)
    }

    /// What would tell the phone remote about a private tab, for its screen list to leave out
    /// (`RemoteScreen.listing`): the title, address, host, shown host and site of its page, and of
    /// every page in its history, which Tab History lists with the browser's own rows. A page with
    /// no site (`TabAddress.unnamed`) still has a title, which its opener may have written. A tab
    /// still on the start page has no page to hide ("Start Page" would hide the start page's own
    /// labels).
    public static func revealingTexts(title: String, address: TabAddress, history: NavigationTree) -> [String] {
        guard address != .startPage else { return [] }
        let pages = [(title, address.url)] + history.nodes.map { ($0.title, $0.url) }
        return pages.flatMap { title, url in
            [title]
                + [
                    url?.absoluteString, url?.host(), url.map { URLResolver.displayHost($0) },
                    BlockingOffSites.site(of: url),
                ].compactMap { $0 }
        }
    }
}
