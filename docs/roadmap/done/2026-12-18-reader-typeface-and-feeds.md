# Reader's serif face, and the site's feed in Reader

The rest of candidate C49
([`c49-reader-knobs.md`](../candidates/c49-reader-knobs.md)), rank 24 of
the [2026-12-17 ranking](../../research/2026-12-17-candidate-ranking.md).
Reader itself landed on 2026-11-15. The candidate file compares three
scopes for the feed.

- **Serif.** Theme's choices in Reader list System and Serif under the
  looks, each drawn in its own letters. Serif sets the article, its title
  and headings in `ui-serif` (New York on Apple's WebKit), then Georgia,
  ending in the generic `serif`; code stays monospaced. Per profile, like
  the theme and the text size; backups carry it, the phone does not.
- **Latest from This Site.** A page that advertises an RSS, Atom or
  RSS 1.0 feed on its own site gets this row with what the page offers,
  above Zoom, the feed's title under it. It shows the feed's items in
  Reader: each title as a link, its date and about three lines of its
  summary. Back leaves the list as it leaves an article. Over an article
  in Reader, the feed takes its place.
- **The fetch.** The app fetches the feed, not the page: an ephemeral
  session with no cookies or cache, at most 2 MB, every redirect on the
  page's site, https only under HTTPS-Only. `XMLParser` reads it, with no
  external entities, and refuses a document that declares entities at
  all. At most 50 items; a link other than http or https is dropped, and
  every text goes in escaped.
- Five new strings on the TV, in all twelve languages.

## Checked

- `FeedsTests` (13) in BrowserCore: which feed is offered and which never
  is (another site, http under HTTPS-Only, other schemes); RSS 2.0, Atom
  and RSS 1.0 with their dates, a namespaced title that is not the
  item's, relative links; no feed, no item, HTML; entity declarations
  refused; script links dropped; 50 items and the summary's cut; markup
  in a feed escaped. `ReaderTests.typeface` and the showFeed script in
  `scriptsCompile`; `MenuActionsTests` for the typeface rows. With the
  full package run (`mise run test`).
- In the tvOS 27.2 simulator, `ReaderTests`:
  `testSerifChangesTheArticlesFace`,
  `testLatestFromThisSiteShowsTheFeedInReader` (smart focus walks the
  items, the script item has no link, Select opens the first one) and
  `testOnlyTheSitesOwnFeedIsOffered` (Atom offered; another site's feed
  and none, not), on test page `/feed-site` (13p).
- `mise run lint` and a Debug `build:sim`.

Not checked: the serif face and a real blog's feed on the TV (device
checklist 112).

Commits:

- `d051e840` feat(reader): add a serif face and the site's feed in Reader
