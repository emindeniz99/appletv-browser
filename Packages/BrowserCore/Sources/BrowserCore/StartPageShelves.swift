//
//  StartPageShelves.swift
//  BrowserCore
//
//  Which shelves the start page draws and how much of each (DESIGN.md, The start page). The order
//  is fixed: Continue Watching first (owner, 2026-11-14), then Favorites, Frequently Visited and
//  Recently Closed. A shelf with nothing in it is not drawn, and a private tab shows Favorites
//  only: the other three name pages the person opened.
//

import Foundation

public enum StartPageShelf: Equatable, Sendable, CaseIterable {
    case continueWatching, favorites, frequentlyVisited, recentlyClosed

    /// Site tiles are six to a row (DESIGN.md, Layout); Favorites take up to two rows.
    public static let siteTileColumns = 6
    /// Page cards are four to a row; Continue Watching is one scrolling row.
    public static let pageCardColumns = 4
    /// Text cells are three to a row; Recently Closed takes up to two rows.
    public static let textCellColumns = 3

    /// The most items the shelf draws.
    public var limit: Int {
        switch self {
        case .continueWatching: 10
        case .favorites: 2 * Self.siteTileColumns
        case .frequentlyVisited: 12  // one row that scrolls; the history keeps this many
        case .recentlyClosed: 2 * Self.textCellColumns
        }
    }

    /// The shelves to draw, in order, for the counts of what each could show.
    public static func shelves(
        isPrivate: Bool, continueWatching: Int, favorites: Int, frequentlyVisited: Int, recentlyClosed: Int
    ) -> [StartPageShelf] {
        if isPrivate { return favorites > 0 ? [.favorites] : [] }
        let counts: [StartPageShelf: Int] = [
            .continueWatching: continueWatching, .favorites: favorites, .frequentlyVisited: frequentlyVisited,
            .recentlyClosed: recentlyClosed,
        ]
        return allCases.filter { counts[$0, default: 0] > 0 }
    }
}
