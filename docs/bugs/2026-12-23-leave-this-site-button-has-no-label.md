# Leave This Site in Tab History is a square with no words

Status: open

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2
simulator, Debug build of main `3bf48350`. Two of two tries in a tab whose
history has a branch; none of two in a tab without one.

## What happened

After the first Back on a single-page site, a toast says: "To leave this
site at once, hold Select on Back in the toolbar, then Leave This Site".
Tab History opens, and nothing on it says Leave This Site. At the top right
is a small square with a bent arrow out of its middle, and no name shows
when it has focus. Pressed, it does leave the site.

![Tab History with the button in focus](../research/2026-12-23-walkthrough-0.9.0/leave-this-site.jpg)

Seen on test page `/spa` with "24 pages · 2 branches" and with
"9 pages · 1 branch" beside it, in English. With only "6 pages" beside it
(in Turkish and German) the label shows, on two lines.

## Cause (read in the code)

`TabHistoryView.header` puts the summary (`fixedSize`), a search field
460 points wide and the button in one row beside the screen's title. The
button is the only part that can give way, so its label is squeezed until
the words are gone. `TabHistoryTests.testLeaveThisSite` finds the button by
its identifier and does not see this.
