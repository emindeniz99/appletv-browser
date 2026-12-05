# Suggested sites on the start page

A new profile used to start with ten favourites inherited from Webby
(Hacker News, GitHub, The Verge and others), and Guest's start page showed
the same ten. The owner asked for sites worth opening on a TV, especially
ones with no Apple TV app (2026-12-05), and chose how they reach the start
page (2026-12-06). Research, App Store checks and simulator results:
[`2026-12-05-start-page-suggested-sites.md`](../../research/2026-12-05-start-page-suggested-sites.md).

- **Starters.** A new profile gets eight favourites: YouTube, Google,
  Wikipedia (in the app's language), the Internet Archive's films, Radio
  Garden, Windy, Flightradar24 and Lichess TV. Once, into an empty library,
  never in Guest. Existing profiles keep what they have.
- **Suggested Sites**, a shelf after Favorites: Google Photos, TikTok,
  Google Arts & Culture, Reddit and Khan Academy, less any site that is a
  favourite. Guest keeps no favourites, so its shelf is the whole list.
  Existing profiles see it too, until hidden.
- Under its title, outside Guest: "To add a favorite, open a site and
  choose Share > Add to Favorites."
- Select opens a site. Held Select offers Add to Favorites (dimmed in
  Guest) and Hide Suggested Sites; both are the tile's accessibility
  actions too, so VoiceOver and the phone's screen list have them.
  Settings > Search > Suggested Sites on Start Page brings the shelf back;
  the phone's Settings has the same switch (`SettingID.showSuggestedSites`).
- Real icons from the start, as favourites have them (owner: a friendly
  first page over fewer requests). Private tabs, Guest's included, fetch
  none.
- Four new strings, in all twelve languages.

A second Apple TV that seeds a profile and then gets iCloud's copy of the
same profile keeps one of each starter: iCloud's first contact is a
restore's Merge, which skips an address the profile has. A backup's Merge
does the same.

## Checked

- `SuggestedSitesTests` (5) in BrowserCore: the list and its order, https
  and one host each, Wikipedia per app language, the seeding rule
  (once, only when empty, never in Guest), the shelf rule (favourites out
  by host, any Wikipedia language, Google apart from Google Photos,
  hidden), and a Merge of the same starters adding none.
- `StartPageShelvesTests` (4): the shelf's place, and a private tab
  showing Favorites and Suggested Sites only.
- In the tvOS 27.2 simulator with `wb`: a new profile shows the eight
  favourites with their icons and the five suggestions under the hint;
  Guest shows all thirteen as suggestions under "Private Browsing", with
  Hide as their only action; Add to Favorites moved Google Photos into
  Favorites and out of the shelf; Hide removed the shelf, and it stayed
  hidden after a relaunch.
- `SettingsCatalogTests`, with the switch in Search's order.
- `mise run lint`, a Debug `build:sim` and `mise run e2e:quick`.

Not checked: the UI test classes that read the start page
(`RearrangeTests` now names the eight starters; `ReadmeScreenshots` and
`LostFavouritesTests` turn the shelf off), the Settings switch on screen,
the phone's screen list, and an iCloud sync between two Apple TVs.

Commits:

- `7d8fb809` feat(start-page): suggest TV-friendly sites and seed eight of them
