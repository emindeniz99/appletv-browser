# Design stage 4: tabs, Bookmarks, History and the search screen

The fourth stage of the redesign ([`DESIGN.md`](../../../DESIGN.md), the plan
in [`2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md)),
built on 2026-11-14 on `feat/design-stage4`. Described in
[`engine.md`](../../engine.md).

- **All Tabs** on stage 2's panel: a header with the "N Tabs | Private N"
  switch, New Tab and More; four 410 × 231 cards; focus on the current tab;
  held Select offers Close Tab first; Play/Pause returns to the page; no
  swipe-up close; the one-time hint "Hold Select to close a tab". The switch
  is buttons, not the system's segmented picker, which selects as focus
  passes over it. Close All closes the side on screen and asks first
  ("Close All 2 Tabs", "Close All Private Tabs").
- **One tab order** in BrowserCore (`TabOrder`), which the sidebar will
  share; private tabs are ordered without being saved.
- **The phone presses held menus:** a control's held-menu items are also
  accessibility actions, which the phone lists as rows.
- **The search screen:** Favorites and the last pages visited before
  anything is typed (searches are not stored); while typing, the row that
  does exactly what was typed first, then the top hit, Bookmarks and
  History, suggestions and Find on This Page.
- **New Tab opens the start page,** focus on the first shelf item.
- **Tab History:** tokens, Play/Pause back to the page, held Select opens a
  new tab, the hint bar inside the safe area.
- **Bookmarks** use the start page's site tile; **History** is a list in the
  1160 point column with uppercase grey group headers, its empty state
  centred on the screen. Small favicons are no longer enlarged: a site
  tile's plate fills the tile, and under 64 pixels the monogram shows.

Not checked: the TV, Light, a held menu opened by a real hold (the
simulator cannot hold Select; the phone's path was tested through the
actions), Find on This Page's count on a real page.

Commits: `104f3dd`, `28776bd`, `3f19bcc`, `1a3e028`, `52fdc51`, `22a6a4a`,
`a1dfeb9`, `a819af6`, `5a45c19`, `0a1cee1`, `9fd9531`, `a60badc`,
`f942b8e`, `ae0453a` and `4ab9156`, merged in `8989162`, and the docs commit
that adds this file.
