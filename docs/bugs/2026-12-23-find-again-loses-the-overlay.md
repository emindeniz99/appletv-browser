# A second search in the find bar lost the overlay

Status: fixed (a7aa5bcf)

Find on Page dims the page and leaves each match clear. Searching a second
time while the bar was open, with the same words, left the page undimmed
and the matches unmarked: only the ring on the current one stayed. A third
search showed them again. Found on 2026-12-23 in the tvOS 27.2 simulator,
on plain text and in the JSON viewer, while Find was built for its folded
rows.

**Cause.** `BrowserWebView.markFindMatches` called `_hideFindUI` before
every `_countStringMatches:options:maxCount:`. WebKit's `hideFindUI` fades
its overlay out, and until the fade ends the overlay still exists. The count
that follows finds it, keeps it and makes no new one; then the fade ends and
the overlay goes (`FindController.cpp`, `hideFindUI` and
`updateFindPageOverlay`, read on 2026-12-23).

**Fix.** `_hideFindUI` runs only to take the overlay off. A new count draws
the existing overlay again, and the marks of the words before are gone, as
screenshots of two searches with different words show.

`TextViewerTests/testFindOpensTheFoldedRowItLandsOn` searches twice and
reads the page's brightness from the screen.
