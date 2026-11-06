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
}
