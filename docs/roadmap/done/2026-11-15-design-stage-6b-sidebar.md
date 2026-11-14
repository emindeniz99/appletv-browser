# Design stage 6, second branch: the sidebar beside the toolbar

The second of stage 6's four branches in the redesign
([`DESIGN.md`](../../../DESIGN.md), the plan in
[`2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md)),
built on 2026-11-14 and 2026-11-15 on `feat/design-stage6b` in two parts.
Described in [`engine.md`](../../engine.md) and
[`remote-controls.md`](../../remote-controls.md).

- **Part A** (merged in `6c73c3f`): the sidebar's rows, widths and Move
  rules in BrowserCore; the "N Tabs | Private N" switch on one capsule
  track; the tab rows drawn as the system's own list rows under one lifted
  copy, so a held row does not show twice; chrome glass tinted over a web
  page and left untinted over the app's own backdrops.
- **Part B** (merged in `48b9c2c`): the sidebar is a child hosting
  controller beside the toolbar, not a screen over everything, so page
  media plays on. The toolbar moves to x 700, 1140 points wide, with a
  616 point address field; the sidebar's first row sits on the toolbar's
  centre line. Bookmarks, History and Settings close back to the sidebar.
- **Play/Pause** cycles page, toolbar, sidebar, page. Back from the
  sidebar goes to the toolbar, then to the page. A tab or New Tab chosen in
  the sidebar closes it.
- **Left at the leading edge** opens the sidebar when nothing lies further
  left and the press began with the page at its leading edge; a Left that
  moved on the way stops there, the rule Up at the top follows.
- **Share** hangs from the toolbar: Add Bookmark, Add to Favorites, Send to
  Phone, QR Code. Hanging menus take no scrim, as a system menu does
  (DESIGN.md).
- **Open state:** the Sidebar, page menu and Share buttons show the
  selected look while their screen is open; the Sidebar button keeps it
  while a menu opens beside the sidebar.
- **Up from a new tab's first shelf** lands on the address field.
- **Back stays a stop** on a first page another tab opened, and returns to
  that tab.
- **Turkish:** a private tab is "Özel", as in Apple's Safari.
- **Focus held on the page's surface:** after some screens close, the
  window kept focus on the page's surface, which cannot take it under the
  raised toolbar; the browser now lets go of it
  ([`bugs/2026-11-15-toolbar-focus-held-on-surface.md`](../../bugs/2026-11-15-toolbar-focus-held-on-surface.md)).

Checked: the merge gate with the phone remote's quick tier (60/60, 59/59),
the package tests, SidebarTests and the FocusTransitions toolbar and All
Tabs tests in the simulator, and a design check of the screenshots against
tvOS's own apps. Not checked: the TV, the narrow sidebar beside the
toolbar, the phone pressing Share's rows, Light.

Commits: part A `d4d625f`, `7e29aad`, `377a006`, `ac3fd41`, `215c691`,
`ab89f0f` and `07742c0`; part B `419fa3f`, `c1c4623`, `67aed43`,
`e9b027e`, `8302971`, `61111be`, `f5c9973`, `a89703b`, `5a3a5a4` and
`e54f8bd`, merged in `48b9c2c`, and the docs commit that adds this file.
