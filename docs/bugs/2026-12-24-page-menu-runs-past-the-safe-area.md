# The page menu touches the bottom of the screen on a page with a feed

Status: fixed (e4ba4e49, ea7b5e52)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md) ("With a feed
row, the page menu's bottom edge touches the edge of the screen"), each time.

![The page menu with a feed's row](../research/2026-12-23-walkthrough-0.9.0/zoom-button-focus.jpg)

## Cause

The menu's twelve rows end 10 points above the safe area. Latest from This
Site and its divider add 75, and the menu ends past the screen's 1080 points.
Every row the page offers does the same, and two of them put Website Settings
off the screen. Read Aloud, in Reader, adds a row too. Only at the
accessibility text sizes did the rows scroll.

## Fix

The rows scroll at every text size, and the menu ends at the safe area. An
edge with rows past it fades and shows a small chevron: with one row too many,
what fades is the gap over Website Settings, which alone told nothing.

## Tests

`PageMenuUITests.testTheMenuEndsInsideTheSafeArea`, in English and Turkish:
the menu ends above the safe area's foot, and Down reaches Website Settings
there.
