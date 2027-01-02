# Quick Ups on the start page end on Sidebar instead of the address

Status: fixed (80262e9e)

Found on 2027-01-02. `FocusTransitions.testStartPageRows` failed once in a run
of every UI test: after six Ups, focus was on the toolbar's Sidebar button. Up
from the first shelf leads to the address (DESIGN.md, Focus).

## Cause

A strip between the toolbar and the shelves (`shelvesToAddress`) takes an Up
from the first shelf and hands focus to the address. The strip stays at its
place while the page scrolls. With Continue Watching, the page is about two
screens high, and its first tile, 410 points wide, lies under the Sidebar button.
An Up pressed while the page still scrolls back to its top finds that tile beside
the strip instead of under it. UIKit then takes the control straight above the
tile, which is Sidebar.

It took quick presses: in the simulator 2 of 12 trips down and up again ended
there. With the shelf of Favorites first, the tiles are narrow and the first one
has no button above it.

## Fix

When focus comes up from the shelves into the toolbar, by the strip or past it,
the browser asks the toolbar for the address
(`BrowserViewController.didUpdateFocus`).

Turned down: a strip as high as the toolbar. It would lie over the buttons, and
which of the two UIKit takes from a tile between them is not documented.

## Test

`StartPageShelvesUITests/testQuickUpsFromTheLastShelfReachTheAddress` goes down
and quickly up again twelve times, with six different pauses between the presses.
It failed before the fix.
