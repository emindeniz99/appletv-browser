# A page comes back softer after the app was away

Status: fixed (6cf05896)

Found on 2027-01-02 in the [review of what was merged](../audits/2027-01-02-review-since-1223.md)
(L2), and seen in the simulator: a page whose process ended while another app was
in front came back with one pixel a point, as a page that ran out of memory does,
and its site stayed soft in that tab.

**Cause.** WebKit calls every such ending a crash, and the app took each for the
page's own memory.

**Fix.** Only an ending of the page on screen counts, with the app in front for
three seconds or more (`PagePixels.ended`). tvOS's reports of a page ended at its
own limit (`highwater`) are of a test page that was
[on screen and growing](2026-11-07-page-process-keeps-ending.md). Out of sight,
tvOS ends pages to make room for something else. The three seconds are there
because a suspended app hears of the ending only as it returns; the number is a
choice and was not measured on the TV.

**When the guess is wrong.** A page taken for short of memory that was not: its
text stays softer until the tab opens another site or the app starts again. A page
that did run out of sight, or within the three seconds: it comes back sharp and
may end once more on screen. That costs one more reload, and it comes back light
then.

How often tvOS ends a page's process and keeps the app is not known.

`PagePixelsTests` has the rule;
`PagePixelsUITests/testAPageThatEndedWhileTheAppWasAwayComesBackSharp` ends the
page while the app is away.
