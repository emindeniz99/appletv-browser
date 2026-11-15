# Two smart focus UI tests fail on main: Select or Play/Pause goes nowhere

Status: fixed (4bdf029)

Found on `fix/hover-on-select` (2026-11-15, tvOS 27.2 simulator, a pool
Apple TV). Both failed in each of four runs: two with that branch, one
with main's `BrowserViewController`, and one on a clean main `0187620`
with nothing of the branch in the tree.

- `LinkModeTests.testRingStaysInAModalAndReachesItsCloseButton`: the
  ring is on Close, Select is pressed, and the page reports no click
  (`clicked=none`). A log line at the top of `activateLink` never
  printed (a temporary log on the branch): either the press never reached
  `handleSelectTap`, or it returned early there (it does for a covered
  page).
- `LinkModeTests.testArrowsMoveTheRingAcrossAGridAndSelectClicks`: the
  ring walks the grid and reaches r2c2, then three Play/Pause presses do
  not move focus to the toolbar's address (`ToolbarPath.openMenu`), so
  the test cannot read the page's title.

Both tests press Up with nothing above the ring early on, which can
raise the toolbar (design stage 6a); the grid test then presses Down to
go back to the page. The ring keeps moving after that, so the arrows
reach the page; Select and Play/Pause do not. Not yet known whether focus stays on a
toolbar control or the press is dropped. The other 13 `LinkModeTests`
pass on the same build.

Next: find where focus is after Up raised the toolbar and Down came back
on these two pages; compare with
`docs/bugs/2026-11-15-toolbar-focus-held-on-surface.md`.

Cause, found on `feat/design-stage6d` (2026-11-15): the tests' arrows
left the page. A dump of the accessibility tree where Play/Pause raised no
toolbar showed the sidebar open beside the toolbar, with focus in its
list. `press(_:until:)` pressed before it checked, so in the grid test,
with the ring already on Home, its Left was a Left at the page's leading
edge, which opens the sidebar (design stage 6b); the later presses went to
the sidebar and the Play/Pause cycle, not the page. The modal test's walk
(Down, Down, Left, Up, Up, Right) met the same: Up at the top raises the
toolbar (stage 6a) and Left at the edge opens the sidebar. A hand replay's
diagnostics log said so at those presses ("Up at the top: the toolbar",
"Left at the leading edge: the sidebar"). Nothing was wrong in the app.

Fix (`4bdf029`, tests only): `press` returns at once when the ring is
already where it should be, and after each press `stayOnThePage` closes
the sidebar (Back) and lowers the toolbar (Down) if one came up, so a walk
of the arrows stays on the page. `ToolbarPath.raise` now prints the tree
when Play/Pause raises no toolbar.

