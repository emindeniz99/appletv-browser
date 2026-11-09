# Hover

Hover (2026-11-09, branch `feat/pointer-hover`): the page sees the pointer
as a mouse ([research](../../research/2026-11-09-pointer-hover.md)).

- Settings > Siri Remote > Hover, per profile, on by default, shown only on
  tvOS 27. WebKit moves its own mouse to the pointer
  (`-[WKWebView _performInteraction:completionHandler:]` with the hover
  action, private API), so CSS `:hover` menus, `mouseenter` menus, tooltips
  and players that show their controls on `mousemove` open under the
  pointer, with trusted events, in frames from another origin too
  ([`engine.md`](../../engine.md#hover)).
- The moves are paced (`HoverPacer`): one call at a time, at most 20 a
  second, none while the pointer rests. When the pointer goes (Scroll mode,
  the start page, the setting off) the mouse leaves the page; a click is
  preceded by a move to its point.
- In link mode the ring hovers its element, so a navigation link's menu
  opens and the ring can move into it.
- `/hover` on the test server, and `mise run wb -- hover-check`, which
  walks the pointer over it and checks each menu opens and closes.
- No synthetic fallback: the real route covered everything. tvOS 26 has no
  hover action, so pages there get none, as before.

Checked in the tvOS 27.2 simulator: `PointerHoverTests` (10), `mise run wb
-- hover-check` (every step ok, and failing with Hover off), 358 hover calls
in a stress run with no error or crash, a click on an item in an open
menu, and link mode on the navigation link. Not seen on the Apple TV
([`device-checklist.md`](../../device-checklist.md), item 22a).

Commits: `d547cec` (the test page and `hover-check`), `ffb42b1` (Hover),
and the docs commit that adds this file.
