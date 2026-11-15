# Design stage 6, last branch: the old menu removed

The last of stage 6's branches in the redesign
([`DESIGN.md`](../../../DESIGN.md), the plan in
[`2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md)),
built on 2026-11-15 on `feat/design-stage6d`. Described in
[`engine.md`](../../engine.md#the-old-menu-and-where-its-buttons-went) and
[`remote-controls.md`](../../remote-controls.md).

- **The old Play/Pause menu is gone:** `BrowserMenuView`, the toolbar's
  temporary More, `MenuRows`, `RecentTabs`, the menu's THIS SITE steps
  (`SiteSwitches` keeps Request Desktop Website and Pointer Mode), Mobile's
  switch, the menu-only `BrowserAction` cases, and `ChromeButton`, which
  only the menu drew. `MenuFocusMemory` is the page menu's alone, and a
  test holds every adjustment to a page menu button. Every button has a
  home, listed in `engine.md`; Home and Scroll Mode are gone by the
  owner's decisions of 2026-11-13.
- **Phone Remote's code** had no other way in: Settings > Phone Remote >
  Pair a Phone turns the remote on and shows it over Settings, and Share >
  Send to Phone with no phone connected opens the same screen instead of
  a toast (Guest, which pairs no phone, keeps the toast).
- **The Remote Controls Guide** says what the remote does today: smart
  focus, held Select, the Play/Pause cycle (built from `ToolbarMachine`),
  held Play/Pause, Back, Up at the top and Left at the edge. It opens from
  Settings > Siri Remote only; its button says Done.
- **"Press Play/Pause for the toolbar"** shows once per profile, as a 6 s
  toast, when the first web page finishes loading (`FirstPageHint`,
  `TeachingHint.playPauseForToolbar`), in English and Turkish.
- **Tab History** opens from the toolbar's Back or Forward held; choosing a
  page or pressing Play/Pause there now goes to the page, as Bookmarks
  and History do, not back to the toolbar's Back.
- **A toolbar bug the move found:** after Tab History opened from Back
  held, the next press of the toolbar's Back or Forward did nothing
  ([`bugs/2026-11-15-toolbar-press-lost-after-held-back.md`](../../bugs/2026-11-15-toolbar-press-lost-after-held-back.md)).
- **The tests and tools** go through the toolbar, the sidebar, the page
  menu, Share and Settings: the UI tests (`ToolbarPath` reads a page's
  title from the sidebar's tab row), the phone's e2e (a private tab opens
  and closes through New Tab's and All Tabs' held items, listed as rows on
  the phone; this fixed
  [`bugs/2026-11-15-e2e-private-tab-path-after-sidebar.md`](../../bugs/2026-11-15-e2e-private-tab-path-after-sidebar.md)),
  e2e-secure's pairing screen, `menu-flash.py` (the toolbar only) and the
  phone panel's words ("the TV's toolbar", "Share menu"). The Link mode
  tests no longer leave the page when an arrow raises the toolbar or opens
  the sidebar
  ([`bugs/2026-11-15-link-mode-select-lost-after-up.md`](../../bugs/2026-11-15-link-mode-select-lost-after-up.md)).

Checked in the tvOS 27.2 simulator: `mise run lint`; every package test
(1,427, 261, 92 and 33 in their runs); FocusTransitions (61, of which
two failed on the first run and passed after their expectations were
fixed), SidebarTests (9), TabHistoryTests (8) and LinkModeTests (15);
the phone's quick tier twice in a row after the last merge of main (62/62
and 61/61 both times);
before and after screenshots of the first page, the guide, the toolbar
and the sidebar in English and Turkish.

Not checked: the TV (device checklist row 65), Light (stage 7), the
phone pressing Pair a Phone's screen on a real iPhone.

Commits: `4bdf029`, `48903eb`, `5a0bcd3`, `309fdd8`, `c925b69` (docs) and
`aec2415`, with merges of main `c52ef97`, `e7fd895` and `6d72232`, and the
commit that brings this record up to date.
