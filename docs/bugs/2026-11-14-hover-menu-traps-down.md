# A hover menu opened by the ring traps Down

Status: fixed (38e3069)

Found in the owner's site trial (2026-11-14, tvOS 27.2 simulator, main
`2648f83`). The ring places the hidden pointer on its element so hover
effects show. On one site that opens a CSS `:hover` dropdown in the
navigation bar, a list of 20 items. Down then walks through every item, and
it took eight presses to reach the page under the bar. The same happens on
each of the site's pages.

tvOS menus open on Select, not on focus. Proposal: arrows pass by a menu
that opened only because the ring hovered its trigger; Select on the
trigger opens it, and Down enters it after that.

## Cause

Deliberate, not an accident: with Settings > Siri Remote > Hover on, the
ring hovers its element (`hoverPoint` in `BrowserViewController` returns
the hidden pointer while the ring shows), so that a `:hover` menu opens and
the next arrow can move into it (`docs/engine.md`, Smart focus). The scan
then lists the open menu's items like any other targets.

## Why it was left open

Left open on `fix/smart-focus-trial` on purpose: the rule changes how
every Select works in smart focus, and it needs the owner's choice. The
other four trial defects are fixed on that branch.

## Proposal

**A. Hover on Select (the brief's rule).** The ring stops hovering its
element. Select on an element the mouse is not yet over first moves the
mouse there (WebKit's hover, as now), waits about 0.2 s and scans again.
If new targets appeared round the element (a menu opened), Select stops
there and clicks nothing; the hover then follows the ring while it stays
on the trigger or among the targets that appeared, and the arrows enter
the menu. Leaving them ends the hover, and the menu closes. A second
Select on the trigger clicks it. This is what WebKit on iOS does for a tap
on an element whose hover changes the page.

- Needs: the page to remember which targets appeared after the hover (on
  `window`, as it keeps `__wbLinks`), a flag per item in `LinkTargets`, and
  the hover state in the view controller.
- Cost: every Select in smart focus on an element not yet hovered waits
  for the hover and one scan (about 0.2 to 0.3 s) before it clicks. A page
  that changes on hover for another reason (a preview that plays) would
  take two Selects.
- Risk: it touches the click path every page uses; it needs UI tests for
  a hover menu, a hover preview and a plain link, and a TV check of the
  delay.

**B. No hover in smart focus (a small stopgap).** `hoverPoint` returns nil
in smart focus except for the move just before a click
(`hoverBeforeClick`). Menus never open from arrows, so Down passes the bar
in one press. A menu that opens only on hover is then out of reach without
the pointer (held Select). Two lines and a UI test.

Recommendation: B now, since it removes the trap at no cost to Select;
then A, if the trial shows menus that matter and open only on hover.

Next: the owner picks A or B; then a fixture with a hover dropdown in a
bar above a grid, and a test that Down from the trigger reaches the grid in
one press.

## Fix

The owner chose A (2026-11-15). The ring no longer hovers its element
as it moves: `hoverPoint` returns nothing in smart focus unless Select
has put WebKit's mouse on the ring's element. Select on an element the
mouse is not over scans the page with `hoverBase` (each frame keeps its
targets as what was there, and the ring's element as the trigger), moves
the mouse there, waits `LinkHover.settle` (0.2 s) and scans again;
`PageFunctions.linkHoverMarks` marks every target that was not there. If
a marked target is on screen in the trigger's frame (`LinkHover.opened`),
Select clicks nothing, and the mouse follows the ring on the trigger and
among the marked targets (`followLinkHover`); any other move sends it off
the page and the menu closes. Select where the mouse already is (the
trigger again, an item of the open menu) clicks at once. The click
itself is unchanged.

Measured in the tvOS 27.2 simulator: Select on a plain link now clicks
about 0.23 s later than before (median of 8 Selects in `LinkModeTests`,
229 to 246 ms: the wait 210 ms, the hover call 10 to 28 ms, each scan 1
to 9 ms on the test server's small pages).

Tests (five of the six UI tests failed before the fix, Down landing on
"Menu item 1"; the plain link's, which checks the click still happens,
passed before and after): `LinkModeTests` on `/links?kind=hover-menu`:
`testDownPassesAHoverMenuInOnePress`, `testSelectOpensAHoverMenuAndDownEntersIt`,
`testLeavingAHoverMenuClosesIt`, `testSecondSelectClicksTheTrigger`,
`testPlainLinkClicksOnTheFirstSelect`; on `/links?kind=hover-preview`,
`testHoverPreviewTakesTwoSelectsOnlyWhenATargetAppears`: a card whose
hover shows only a caption clicks on the first Select, one whose hover
shows a preview player takes two. Package: `LinkHoverMarksTests`,
`LinkHoverTests`, `LinkTargetsTests.hoverMarks`. Not checked on the TV
or on the owner's site.
