# Focus reliability and the menu redesign

Focus reliability and the menu redesign (2026-11-07;
details in [`engine.md`](../../engine.md#focus), tests in
[`testing.md`](../../testing.md#focus-tests-in-the-simulator)):
- Why focus was lost after Home in the menu: it never was. It stayed on
  the browsing surface, under the start page that was fading in from
  alpha 0, so the "nothing focused" guard never fired. Closing the search
  screen of a new tab did the same, since UIKit gives focus back to the
  item focused before a presentation. The surface now refuses focus while
  covered, and the guard checks where focus is, not whether there is any,
  and hands it back after 0.4 s.
- `BrowserUITests/FocusTransitions`: 16 simulator tests over every screen
  change and the new menu. With the fade-in request, the covered surface
  fix and the guard turned off, 5 fail (Home, background on the start
  page, and three that close a search screen over a new tab's start
  page); with the guard alone, all 16 pass.
- The menu: four rows of at most eight buttons with text labels, no
  sideways scrolling, switches drawn in the accent colour while on,
  a fixed context slot (Play Video, Send Enter), tab thumbnails, glass
  behind. This Site (from main, merged in) sits in the header. Phone Remote opens the phone remote
  (`BrowserAction.phoneRemote`, merged from `feat/phone-remote`).
- Not checked on the TV yet.
