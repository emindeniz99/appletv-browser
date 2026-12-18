//
//  SavedSession.swift
//  BrowserCore
//
//  The tabs written so they come back after a relaunch. The whole session lives in the app's
//  store in Caches, which tvOS may empty; a few tabs of it are also kept in UserDefaults, which
//  tvOS keeps (`FallbackSession`), so a purge does not lose the tab the user was on.
//

import Foundation

/// The normal tabs in tab order and the one selected.
public struct SavedSession: Equatable, Sendable {
    public struct Tab: Equatable, Sendable {
        public var id: UUID
        /// Nil for a tab on the start page.
        public var url: URL?
        public var title: String
        /// The tab's place in the order tabs were opened, higher for newer. Missing from
        /// sessions saved before tabs had it.
        public var opened: Int?
        /// Back and Forward (and session storage) as WebKit last had them; nil when unknown. Only
        /// the store keeps it, never the fallback in UserDefaults.
        public var history: TabHistory?
        /// Tab History's tree (`NavigationTree`), encoded; nil when unknown. Only the store keeps it.
        public var tree: Data?
        /// The bookmark whose app the tab holds (C32, `WebApp`), so the app comes back to its tab
        /// after a relaunch. Only the store keeps it: after a purge of Caches the tab comes back
        /// from the fallback as a plain tab, and the app opens a new one.
        public var app: UUID?

        public init(
            id: UUID, url: URL?, title: String, opened: Int?, history: TabHistory? = nil, tree: Data? = nil,
            app: UUID? = nil
        ) {
            self.id = id
            self.url = url
            self.title = title
            self.opened = opened
            self.history = history
            self.tree = tree
            self.app = app
        }
    }

    public var tabs: [Tab]
    public var selected: UUID?

    public init(tabs: [Tab], selected: UUID?) {
        self.tabs = tabs
        self.selected = selected
    }
}

/// The tabs kept in UserDefaults in case tvOS empties Caches: the selected tab and the 20 tabs
/// opened most recently, in tab order, with their address and title only. Kept to
/// `DefaultsBudget.fallbackSession`.
public struct FallbackSession: Codable, Equatable, Sendable {
    public struct Tab: Codable, Equatable, Sendable {
        public var url: URL?
        public var title: String

        public init(url: URL?, title: String) {
            self.url = url
            self.title = title
        }
    }

    public var tabs: [Tab]
    /// Index in `tabs`.
    public var selected: Int?

    public init(tabs: [Tab], selected: Int?) {
        self.tabs = tabs
        self.selected = selected
    }

    /// The part of `session` that fits `share`: the selected tab first, then the others from the
    /// one opened most recently (`DefaultsBudget.trimmedSession`).
    public init(_ session: SavedSession, share: DefaultsBudget.Share = DefaultsBudget.fallbackSession) {
        let measured = session.tabs.enumerated().map { index, tab in
            Measured(tab: Tab(url: tab.url, title: tab.title), id: tab.id, opened: tab.opened ?? index)
        }
        let kept = DefaultsBudget.trimmedSession(
            measured, selected: measured.firstIndex { $0.id == session.selected }, opened: \.opened, to: share)
        tabs = kept.map(\.tab)
        selected = kept.firstIndex { $0.id == session.selected }
    }

    /// The session to restore: new tab ids, opened in tab order.
    public var session: SavedSession {
        let restored = tabs.enumerated().map { index, tab in
            SavedSession.Tab(id: UUID(), url: tab.url, title: tab.title, opened: index)
        }
        return SavedSession(
            tabs: restored,
            selected: selected.flatMap { restored.indices.contains($0) ? $0 : nil }
                .map { restored[$0].id })
    }

    /// A tab as it is written (address and title), with what choosing it needs.
    private struct Measured: Encodable {
        let tab: Tab
        let id: UUID
        let opened: Int

        func encode(to encoder: any Encoder) throws { try tab.encode(to: encoder) }
    }
}
