# Resetting the zoom in the page menu leaves the focus on another row

Status: fixed (e4ba4e49, ea7b5e52)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2
simulator, Debug build of main `3bf48350`. Two of two tries, on two
Wikipedia articles.

## What happened

On a site with a zoom of its own, the page menu's middle zoom button reads
"200%" over "This Site", and Select on it goes back to the default. The
button then has nothing left to do, and the focus jumps up to Latest from
This Site, the first row on a page with a feed. A second Select opens the
site's feed in Reader in place of the page. That happened on the first try.

While that button has focus, its second line ("This Site") is nearly white
on white and cannot be read.

![The zoom button in focus](../research/2026-12-23-walkthrough-0.9.0/zoom-button-focus.jpg)

A page without a feed was not tried.

## Cause

At Default the level has nothing to reset, so it is drawn as a label and not
as a button. Select on it made it one while it had the focus, and tvOS then
gave the focus to the menu's first row.

A button that its own press only dims keeps the focus: Larger at the largest
zoom, Smaller at the smallest and Hide Reader on a page with no article were
tried on the old app. But they had the same end by another way. A menu opened
again within five minutes starts on the button used last, and when that was
dimmed, at the largest or the smallest zoom, the focus went to the first row
as well.

The level's second line took the `secondary` colour of the menu's dark glass
and kept it on the white platter.

## Fix

- The level stays a button while it has the focus, and Select on it then does
  nothing (`PageMenuView.levelIsButton`).
- The menu opens on a button that has something to do
  (`PageMenu.startFocus`).
- The second line follows the platter (`onFocusPlatter`), as the rows of
  History do. It was the only text in the menu that did not. A focused button
  that is dimmed keeps its full platter and dims only what is on it, so the
  focus can be seen.

## Tests

- `PageMenuUITests`: the reset, in English and Turkish, and both ends of the
  zoom with the menu opened again; both failed on the old app. Hide Reader
  over a feed passed there too, and holds it.
- `MenuActionsTests.startFocus` (BrowserCore).
