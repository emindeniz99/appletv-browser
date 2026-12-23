# Resetting the zoom in the page menu leaves the focus on another row

Status: fixed (e4ba4e49)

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
gave the focus to the menu's first row. On a page without a feed that is
Smaller.

Every button of the menu that dims after its own press did the same: Larger
at the largest zoom, Smaller at the smallest, the same three in Reader, and
Hide Reader on a page with no article (the feed opened from this menu). A
menu opened again within five minutes starts on the button used last, and
could start on one that was dimmed.

The second line took the `secondary` colour of the menu's dark glass and
kept it on the white platter.

## Fix

- A button that has the focus stays, dimmed, until the focus is moved off it,
  and Select on it does nothing (`PageMenuView.takesFocus`, `press`).
- The menu opens on a button that has something to do
  (`PageMenu.startFocus`).
- The second line follows the platter (`onFocusPlatter`), as the rows of
  History do. It was the only text in the menu that did not.

## Tests

- `PageMenuUITests`: the reset, in English and Turkish, both ends of the
  zoom, and Hide Reader over a feed.
- `MenuActionsTests.startFocus` (BrowserCore).
