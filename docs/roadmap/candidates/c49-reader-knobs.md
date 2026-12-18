# C49: Reader knobs

Area: Other. Row C49 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-11-15, seen in the simulator: Reader on Mozilla's Readability,
offered on articles, with Automatic, Light, Sepia, Grey and Dark, a text
size, Read Aloud, and Use Reader Automatically per site
([`2026-11-15-reader-view.md`](../done/2026-11-15-reader-view.md)).
The rest done on 2026-12-18: a serif typeface beside the app's, and the
site's feed in Reader as Latest from This Site
([`2026-12-18-reader-typeface-and-feeds.md`](../done/2026-12-18-reader-typeface-and-feeds.md)).

## The typeface (2026-12-18)

Reader offers two faces, System (the app's) and Serif. Safari on iOS lists
its fonts beside its themes in one menu, so Serif and System sit under
Reader's looks in Theme's choices, each drawn in its own letters. A row of
its own in the page menu would have moved every row under it. The choice
is per profile, like the theme and the text size, and private tabs keep
theirs in memory.

## The feed (2026-12-18)

Orbrisa finds RSS and Atom feeds and keeps subscriptions with unread
counts. Three scopes compared:

1. **Latest from This Site.** A page that advertises a feed on its own
   site gets a page menu row that shows the feed's items in Reader:
   titles as links, dates, short summaries. Nothing is kept.
2. **Subscriptions.** Orbrisa's way: a Feeds screen, subscribe from a
   page, unread counts, the app fetching each feed in the background.
3. **A feed opened by its address.** Typing or following a feed's URL
   shows it as a list instead of XML.

Chosen: 1. On a TV you read a site you already opened. Option 1 adds one
row that shows up only when it can work, and reuses Reader's view, look,
text size, Read Aloud and smart focus. Option 2 needs a store with its own
format, background fetching that a TV app gets little time for, the
phone's panel and backups. It also brings an unread count for a reader who
browses three metres from the screen, a lot of surface for a candidate
ranked 24th. Option 3 serves only a visit that lands on a feed's address,
which on a TV means typing it: no feed reader there hands links over, and
the site's own pages reach the feed through option 1.

Limits of option 1: the browser fetches only a feed on the page's own
site, and plain http only with HTTPS-Only off. Another site's feed would
send a request to a site you did not open, and Allowed Websites Only would
have to judge it apart. Most blogs serve their feed from their own domain;
a site whose feed lives with a feed service gets no row. JSON Feed is left
out: `XMLParser` does not read it, and the sites that offer it offer RSS
too. The fetch uses `XMLParser`, which ships with Foundation, so the app
takes no new dependency.
