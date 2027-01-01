import Testing

@testable import BrowserCore

/// The start page's shelves: Continue Watching first (owner, 2026-11-14), an empty shelf is not
/// drawn, and a private tab shows Favorites and Suggested Sites only, since the others name pages
/// the person opened.
@Suite struct StartPageShelvesTests {
    private func shelves(
        isPrivate: Bool = false, watching: Int = 0, favorites: Int = 0, suggested: Int = 0, frequent: Int = 0,
        saved: Int = 0, closed: Int = 0, hidden: Set<StartPageShelf> = []
    ) -> [StartPageShelf] {
        StartPageShelf.shelves(
            isPrivate: isPrivate, continueWatching: watching, favorites: favorites, suggestedSites: suggested,
            frequentlyVisited: frequent, savedForLater: saved, recentlyClosed: closed, hidden: hidden)
    }

    @Test(
        "Continue Watching comes first, then Favorites, Suggested Sites, Frequently Visited, Save for Later and Recently Closed"
    )
    func order() {
        // Save for Later sits where Safari's start page puts its Reading List: after Frequently
        // Visited, before Recently Closed. Suggested Sites follow Favorites, so with none they
        // stand where Favorites would and a new tab's focus starts on them.
        #expect(
            shelves(watching: 1, favorites: 1, suggested: 1, frequent: 1, saved: 1, closed: 1)
                == [
                    .continueWatching, .favorites, .suggestedSites, .frequentlyVisited, .savedForLater, .recentlyClosed,
                ])
        #expect(shelves(suggested: 5, frequent: 2).first == .suggestedSites)
    }

    @Test("A shelf with nothing in it is not drawn; with none the page is empty")
    func emptyShelvesAreSkipped() {
        #expect(shelves(favorites: 3, closed: 2) == [.favorites, .recentlyClosed])
        #expect(shelves().isEmpty)
    }

    @Test("A shelf turned off is not drawn, whatever it holds, and the others keep their order")
    func hiddenShelves() {
        // On a family TV these name what was watched and visited.
        #expect(
            shelves(
                watching: 2, favorites: 1, suggested: 1, frequent: 3, saved: 1, closed: 2,
                hidden: [.continueWatching, .frequentlyVisited, .recentlyClosed])
                == [.favorites, .suggestedSites, .savedForLater])
        #expect(shelves(watching: 2, favorites: 1, hidden: [.continueWatching, .favorites]).isEmpty)
        // A switch counts in a private tab too, and brings no shelf there.
        #expect(
            shelves(isPrivate: true, favorites: 2, suggested: 3, frequent: 4, hidden: [.favorites]) == [.suggestedSites]
        )
    }

    @Test("A private tab shows Favorites and Suggested Sites only, whatever else is known")
    func privateShowsFavoritesAndSuggestionsOnly() {
        #expect(shelves(isPrivate: true, watching: 4, favorites: 3, frequent: 5, saved: 2, closed: 2) == [.favorites])
        #expect(shelves(isPrivate: true, watching: 4, frequent: 5, closed: 2).isEmpty)
        // Guest's tabs are private and it keeps no favourites: without the suggestions its start
        // page would stay empty for good.
        #expect(shelves(isPrivate: true, suggested: 13, frequent: 5) == [.suggestedSites])
        #expect(shelves(isPrivate: true, favorites: 2, suggested: 3) == [.favorites, .suggestedSites])
    }

    @Test("Each shelf draws what its cells allow: two rows of six, two of three, one scrolling row")
    func limits() {
        #expect(StartPageShelf.favorites.limit == 12)
        #expect(StartPageShelf.suggestedSites.limit == 18)
        #expect(StartPageShelf.recentlyClosed.limit == 6)
        #expect(StartPageShelf.savedForLater.limit == 6)
        #expect(StartPageShelf.continueWatching.limit == ShelfWatching.maxItems)
    }

    // The phone listed every favourite while the TV's shelf shows two rows of them, so a long list
    // showed tiles on the phone that the start page did not.
    @Test("The phone's favourites are the ones the shelf shows, in the shelf's order")
    func phoneFavoritesAreTheShelfs() {
        let all = Array(1...20)
        #expect(StartPageShelf.shownFavorites(all) == Array(1...12))
        #expect(StartPageShelf.favorites.limit == 12, "two rows of six tiles")
        #expect(StartPageShelf.shownFavorites([3, 1, 2]) == [3, 1, 2], "the order is the list's, never sorted")
    }
}
