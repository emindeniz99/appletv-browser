# Settings and This Site, round 3d

Settings and This Site, round 3d (2026-11-08, branch
`feat/settings-ux`), from Nebula
([`research/2026-11-07-nebula-settings.md`](../../research/2026-11-07-nebula-settings.md)):
- Set Current Page as Home Page in Settings > Search and on the phone's
  Page tab, dimmed over a private tab's page (`db37879`).
- Clear Cache in Settings > Privacy: WebKit's caches only, so cookies,
  site storage and the Keychain copy stay and sites stay signed in
  (`71cc636`; [`engine.md`](../../engine.md#website-data)).
- An "about this setting" line under the focused row (`25f3d51`).
- Classic, Crimson, Sky and Gold accents; a label on a light accent is
  black (`5e35337`).
- Text Size from 50% (`d46b8fe`).
- This Site regrouped (owner, 2026-11-08: scrolling it was hard): a
  quick row of seven buttons (Block Ads, Dark, Request As, the zoom and
  Fit to Width), then Page, Reading, Privacy & Security (folded) and
  Data: 14 rows instead of 22 (`b4a9f86`). The phone's Page tab follows
  the same order and gained the reading rows (`56f8f6d`)
  ([`engine.md`](../../engine.md#this-site)).
- Larger reading ranges (owner, 2026-11-08: the app must not be the limit):
  Minimum Font Size to 96 px, Text Size to 800%, page zoom 25% to 1000%,
  one list each in BrowserCore (`ReadingScale`, `ZoomSteps.levels`) for
  Settings, This Site, the menu and the phone, which now gets the numbers
  from the TV. Saved values snap to the nearest choice.
- Page zoom reflows (owner, 2026-11-08: at 150 to 300% pages overflowed
  sideways): WebKit's view scale (`_setViewScale:`, private, checked in
  the bridge) lays the page out for the screen over the zoom, so its media
  queries see 960 CSS pixels at 200% and a responsive site takes its
  narrow layout, drawn sharp; CSS zoom stays as the fallback. 120% joined
  the levels (`bf0e2c3`; the measured table of mechanisms is in
  [`engine.md`](../../engine.md#page-zoom)).
- Scrolling what is under the pointer (owner, 2026-11-08: a station list
  in its own scroll box beside a map could not be scrolled): Scroll Mode
  takes the pointer's position as its anchor, marked by a ring, and swipes,
  jumps and the phone's scroll go to the elements that scroll there,
  nearest first, then to the page, frames from another origin included
  (`140c845`; [`engine.md`](../../engine.md#scrolling-what-is-under-the-pointer)).
Not taken from the note: Privacy Mode for every tab (owner: no), arrow
double-press shortcuts and the app icon following the accent (the note
ranks them low).
