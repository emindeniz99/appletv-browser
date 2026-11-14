# Design stage 3: start page, error screen and Top Shelf

The third stage of the redesign ([`DESIGN.md`](../../../DESIGN.md), the plan
in [`2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md)),
built on 2026-11-14 on `feat/design-stage3`. Described in
[`engine.md`](../../engine.md).

- **The start page** is shelves on a solid backdrop: Continue Watching
  (410 × 231 cards with the progress bar), Favorites (6 columns, 2 rows),
  Frequently Visited (one row that scrolls) and Recently Closed (3 columns
  of text cells). Empty shelves are not drawn. The wordmark, greeting,
  clock, Browse row and glow are gone. One search field stays at the top
  until stage 6, and Play/Pause still opens the menu. A private tab shows
  Favorites only, under "Private Browsing".
- **Site tiles** are one cell for the start page and Bookmarks: the icon at
  132 points with its title and host under it, flat monogram colours, a
  black or white letter by contrast, a globe for hosts without a name. The
  system's lift applies to the icon, and the title sits 34 points below it
  (28 under a Continue Watching card) so a lifted picture stays clear of it.
- **An error screen** replaces the blank page and the old "stopped working"
  label: a symbol, the reason, the address, Reload and Edit Address. It
  covers the page the way the start page does (`PageFailure` in
  BrowserCore classifies the failure).
- **Top Shelf tiles** are flat, on the manifest or monogram colour, with the
  icon at its own size; an icon under 64 pixels gives way to the monogram.
  Their fixed font sizes left the lint's allow list.
- **Launch** needed no change: the app already opens on the last tab.

Bent from `DESIGN.md`, for stage 4: focus starts on the search field, not
the first shelf item, and a new tab still opens the search screen first;
start page tiles still enlarge small icons onto the white plate.

Not checked: the TV, Light, a phone-remote end-to-end run, the Home
Screen's Top Shelf itself, and the error titles for offline, DNS, timeout
and TLS failures on screen.

Commits: `385e334`, `4913927`, `e54d208`, `60ae878` and `3087885`, merged
in `0ae31fa`, and the docs commit that adds this file.
