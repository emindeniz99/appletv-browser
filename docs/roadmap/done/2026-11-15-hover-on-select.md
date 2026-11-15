# Smart focus: hover on Select

The owner chose rule A for the hover menu that trapped Down
([bug](../../bugs/2026-11-14-hover-menu-traps-down.md)), on 2026-11-15.
Branch `fix/hover-on-select`. The rule is in
[`engine.md`](../../engine.md), Smart focus (Hover on Select), and the
design point in [`DESIGN.md`](../../../DESIGN.md), "Smart focus and the
pointer".

- **The ring hovers nothing as it moves.** A navigation link's `:hover`
  menu stays shut under the passing ring, and Down from it reaches the
  page below in one press.
- **Select hovers first.** On an element WebKit's mouse is not over,
  Select scans, moves the mouse there, waits 0.2 s and scans again. If
  targets appeared on screen in that element's frame, a menu opened:
  Select clicks nothing, and the mouse follows the ring on the trigger and
  among the new targets, so the arrows walk the menu. Leaving them sends
  the mouse off the page and the menu closes. Select where the mouse
  already is clicks at once: a second Select on the trigger, or an item of
  the open menu.
- **Cost:** Select on a plain link clicks about 0.23 s later
  (median of 8 Selects, 229 to 246 ms, tvOS 27.2 simulator; most of it
  the 0.2 s wait). A hover that brings out a target for another reason (a
  preview player on a card) takes two Selects; one that changes only what
  is not a target takes one.
- **Settings > Siri Remote > Hover off** turns all of it off: Select
  clicks at once, as before.

Code: `selectStopsAtHover`, `followLinkHover`, `hoverPoint` in
`BrowserViewController`; `PageFunctions.linkHoverMarks` and
`LinkTargets.Item.appeared`/`LinkTargets.trigger` in BrowserCore;
`LinkHover` (the wait and the "a menu opened" rule).

Tests: `LinkModeTests` `testDownPassesAHoverMenuInOnePress`,
`testSelectOpensAHoverMenuAndDownEntersIt`, `testLeavingAHoverMenuClosesIt`,
`testSecondSelectClicksTheTrigger`, `testPlainLinkClicksOnTheFirstSelect`,
`testHoverPreviewTakesTwoSelectsOnlyWhenATargetAppears` on the test
server's `/links?kind=hover-menu` and `?kind=hover-preview`; package
`LinkHoverMarksTests`, `LinkHoverTests`, `LinkTargetsTests.hoverMarks`.
Not yet tried on the TV or on the owner's sites.

Commits: `38e3069` (the fix and its tests), and the docs commit after it.
