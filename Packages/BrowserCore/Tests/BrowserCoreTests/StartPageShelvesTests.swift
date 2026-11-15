import Testing

@testable import BrowserCore

/// The start page's shelves: Continue Watching first (owner, 2026-11-14), an empty shelf is not
/// drawn, and a private tab shows Favorites only, since the others name pages the person opened.
@Suite struct StartPageShelvesTests {
    private func shelves(
        isPrivate: Bool = false, watching: Int = 0, favorites: Int = 0, frequent: Int = 0, saved: Int = 0,
        closed: Int = 0
    ) -> [StartPageShelf] {
        StartPageShelf.shelves(
            isPrivate: isPrivate, continueWatching: watching, favorites: favorites, frequentlyVisited: frequent,
            savedForLater: saved, recentlyClosed: closed)
    }

    @Test("Continue Watching comes first, then Favorites, Frequently Visited, Save for Later and Recently Closed")
    func order() {
        // Save for Later sits where Safari's start page puts its Reading List: after Frequently
        // Visited, before Recently Closed.
        #expect(
            shelves(watching: 1, favorites: 1, frequent: 1, saved: 1, closed: 1)
                == [.continueWatching, .favorites, .frequentlyVisited, .savedForLater, .recentlyClosed])
    }

    @Test("A shelf with nothing in it is not drawn; with none the page is empty")
    func emptyShelvesAreSkipped() {
        #expect(shelves(favorites: 3, closed: 2) == [.favorites, .recentlyClosed])
        #expect(shelves().isEmpty)
    }

    @Test("A private tab shows Favorites only, whatever else is known")
    func privateShowsFavoritesOnly() {
        #expect(shelves(isPrivate: true, watching: 4, favorites: 3, frequent: 5, saved: 2, closed: 2) == [.favorites])
        #expect(shelves(isPrivate: true, watching: 4, frequent: 5, closed: 2).isEmpty)
    }

    @Test("Each shelf draws what its cells allow: two rows of six, two of three, one scrolling row")
    func limits() {
        #expect(StartPageShelf.favorites.limit == 12)
        #expect(StartPageShelf.recentlyClosed.limit == 6)
        #expect(StartPageShelf.savedForLater.limit == 6)
        #expect(StartPageShelf.continueWatching.limit == ShelfWatching.maxItems)
    }
}
