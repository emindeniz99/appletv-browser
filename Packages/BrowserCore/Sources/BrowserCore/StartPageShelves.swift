//
//  StartPageShelves.swift
//  BrowserCore
//
//  Which shelves the start page draws and how much of each (DESIGN.md, The start page). The order
//  is fixed: Continue Watching first (owner, 2026-11-14), then Favorites, Suggested Sites (the app's
//  own list, `SuggestedSites`; owner, 2026-12-06), Frequently Visited, Save for Later (its unread
//  pages, where Safari's start page puts its Reading List) and Recently Closed. A shelf with nothing
//  in it is not drawn, and a private tab shows Favorites and Suggested Sites only: the others name
//  pages the person opened or kept to read, and the suggestions name none. Each shelf has a switch in
//  Settings > Search; a shelf that is off is not drawn, and keeps what it holds.
//

import Foundation

public enum StartPageShelf: Equatable, Sendable, CaseIterable {
    case continueWatching, favorites, suggestedSites, frequentlyVisited, savedForLater, recentlyClosed

    /// Site tiles are six to a row (DESIGN.md, Layout); Favorites take up to two rows.
    public static let siteTileColumns = 6
    /// Page cards are four to a row; Continue Watching is one scrolling row.
    public static let pageCardColumns = 4
    /// Text cells are three to a row; Recently Closed takes up to two rows.
    public static let textCellColumns = 3

    /// The favourites the shelf shows, in the list's order: the first `limit`. The phone remote's
    /// Type tab lists these same ones (docs/remote.md, The panel).
    public static func shownFavorites<Item>(_ favorites: [Item]) -> [Item] {
        Array(favorites.prefix(Self.favorites.limit))
    }

    /// The most items the shelf draws.
    public var limit: Int {
        switch self {
        case .continueWatching: 10
        case .favorites: 2 * Self.siteTileColumns
        // Guest's shelf is the whole list (`SuggestedSites`), which fits three rows.
        case .suggestedSites: 3 * Self.siteTileColumns
        case .frequentlyVisited: 12  // one row that scrolls; the history keeps this many
        case .savedForLater, .recentlyClosed: 2 * Self.textCellColumns
        }
    }

    /// The shelves to draw, in order, for the counts of what each could show, less the `hidden` ones.
    public static func shelves(
        isPrivate: Bool, continueWatching: Int, favorites: Int, suggestedSites: Int = 0, frequentlyVisited: Int,
        savedForLater: Int = 0, recentlyClosed: Int, hidden: Set<StartPageShelf> = []
    ) -> [StartPageShelf] {
        if isPrivate {
            return [(StartPageShelf.favorites, favorites), (.suggestedSites, suggestedSites)].filter {
                $0.1 > 0 && !hidden.contains($0.0)
            }.map(\.0)
        }
        let counts: [StartPageShelf: Int] = [
            .continueWatching: continueWatching, .favorites: favorites, .suggestedSites: suggestedSites,
            .frequentlyVisited: frequentlyVisited, .savedForLater: savedForLater, .recentlyClosed: recentlyClosed,
        ]
        return allCases.filter { counts[$0, default: 0] > 0 && !hidden.contains($0) }
    }
}

/// The three cells of the grid (DESIGN.md, Layout) and how many go to a row. At the accessibility
/// text sizes a row drops a column, so a title has room to stay readable (DESIGN.md, Accessibility:
/// site tiles 6 to 4, page cards 4 to 3, text cells 3 to 2), and each cell takes the width of the
/// columns it now has. The shelves' limits keep counting the default columns.
public enum GridCell: Sendable, CaseIterable {
    case siteTile, pageCard, textCell

    public func columns(accessibilitySize: Bool) -> Int {
        switch self {
        case .siteTile: accessibilitySize ? 4 : StartPageShelf.siteTileColumns
        case .pageCard: accessibilitySize ? 3 : StartPageShelf.pageCardColumns
        case .textCell: accessibilitySize ? 2 : StartPageShelf.textCellColumns
        }
    }

    /// The cell's width, points: the column width of the row's column count (`col-N`).
    public func width(accessibilitySize: Bool) -> Double {
        let token: SpacingToken =
            switch self {
            case .siteTile: accessibilitySize ? .col4 : .col6
            case .pageCard: accessibilitySize ? .col3 : .col4
            case .textCell: accessibilitySize ? .col2 : .col3
            }
        return token.value
    }
}
