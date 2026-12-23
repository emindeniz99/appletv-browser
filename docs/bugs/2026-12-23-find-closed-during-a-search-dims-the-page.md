# Find on Page closed during a search leaves the page dimmed

Status: fixed (39f530a7)

Found by the review of 2026-12-23 (its L5), by reading. Older than 0.9.0.

Search a large page, a JSON answer of some MB say, and press Menu before the
count comes. The find bar goes, and a moment later the page turns dark with
the matches left clear: WebKit's find overlay, with no bar to take it off. It
stayed until the next search or the next page.

## Cause

Closing the bar takes the overlay off at once. The search still ran in the
page, and `startFind` put the overlay on when it answered, without asking
whether the bar was still open. `stepFind` did ask, but only whether the open
bar was over the same tab: a bar closed and opened again over the same page
passed for the one that had asked.

The phone's Back had the same result without any race. It closes a panel from
outside, and only the bar's own Done and Menu took the overlay off.

## Fix

- Each opening of the bar is a `PageFindBar` of its own, with its tab, its
  words and its place. Every script Find runs in the page goes through
  `BrowserViewController.ask`, which gives no answer once that opening is
  over.
- A bar that is no longer on screen ends its search, however it was closed
  (`followCoveringScreen`, which looks at every frame).

The PDF reader's Find was read for the same fault and has none: its script
counts its searches, and an older one stops at the next page.

## Tests

`FindOnPageTests`: `testABarClosedDuringASearchLeavesThePageAsItWas`, over
the test page `/find-busy`, whose main thread is kept busy while the bar
closes, and `testThePhonesBackTakesTheOverlayOff`.
