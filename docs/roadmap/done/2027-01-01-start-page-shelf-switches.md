# A switch for each start page shelf

Settings > Search has a switch for Continue Watching, Favorites, Frequently
Visited, Save for Later and Recently Closed, beside the one Suggested Sites
had. On a family TV three of them tell the room what you watched and visited,
and they could not be hidden. The phone remote's Settings has the same
switches. The owner chose this on 2027-01-01 from the
[plan](../../design/2026-12-23-next-features.md#b3-choose-the-start-pages-shelves),
as switches only: the order stays fixed.

Off hides the shelf and deletes nothing. The switches change the start page
only, as [`engine.md`](../../engine.md#the-start-page-launch-and-the-error-screen) says.

Tests: `StartPageShelvesTests`, `SettingsCatalogTests` and
`LostFavouritesTests/testAHiddenFavoritesShelfComesBackWithItsFavourites`. Not
seen on an Apple TV yet; no native speaker has read the new translations.
