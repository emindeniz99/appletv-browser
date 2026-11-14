# Design stage 6, first branch: the toolbar and the reading pill

The first of stage 6's four branches in the redesign
([`DESIGN.md`](../../../DESIGN.md), the plan in
[`2026-11-12-safari-for-tvos.md`](../../design/2026-11-12-safari-for-tvos.md)),
built on 2026-11-14 on `feat/design-stage6a`. Described in
[`engine.md`](../../engine.md), The toolbar, and in
[`remote-controls.md`](../../remote-controls.md).

- **The toolbar:** one glass capsule over the page with Back, Forward, the
  address field (page menu, address, the page's offer, Reload), New Tab and
  All Tabs, the focused control named under it. It lives in a child
  hosting controller, so page media keeps playing under it. Play/Pause
  raises it on the address. Up raises it only when the page, and whatever
  scrolls under the pointer, is already at its top; in smart focus, also
  only when nothing lies above the ring and no move happened earlier in the
  same press. Down, Back or the next Play/Pause return to the page. It has
  no idle timer (owner: no 10 second collapse).
- **Back:** on a tab's first page it returns to the tab that opened it
  (kept in memory, `TabOpeners`), else raises the toolbar; a second Back
  leaves the app. Back used to close the tab.
- **The reading pill** replaces the status capsule: inside the safe area,
  grey with the word Private in a private tab (in `primary`), with the
  load's progress line, never over a playing video. Smart focus is named
  nowhere; VoiceOver still hears Pointer, Scroll or Drag when a page uses
  one.
- **The start page** loses its search field to the toolbar's address and
  takes focus without the 350 ms retry. Screens reached through More on
  the start page close back to the shelves.
- **The state machine** (`ToolbarMachine`), the Back rule (`BackPress`) and
  the toolbar's order (`ToolbarLayout`, held to DESIGN.md's 1244 points)
  live in BrowserCore with tests.
- The old menu stays behind a temporary More button until the stage's last
  branch removes it.

Checked: the merge gate with the phone remote's quick tier (60/60, 59/59),
the package tests, FocusTransitions (66), TabHistoryTests, LinkModeTests
and SidebarTests in the simulator. Not checked: the TV, the full e2e and
e2e-secure tiers, Light.

Commits: `ea0895c`, `dcaef47`, `a142f6e`, `7f58e6e`, `ab33ee1`, `825d67c`,
`f3e040f`, `e101326`, `73b298c`, `20e4f2f` and `007abc9`, merged in
`fa9d7bd`, and the docs commit that adds this file.
