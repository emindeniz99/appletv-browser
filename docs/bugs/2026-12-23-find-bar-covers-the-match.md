# The find bar covered half of a match below the screen

Status: fixed (ffff470b)

A step of Find on Page to a match further down the page stopped with the
match half behind the find bar. Found on 2026-12-23 in the tvOS 27.2
simulator, on a screenshot of `TextViewerTests`.

**Cause.** The browser scrolls a match just inside smart focus's middle band
(`LinkNavigation.safeArea`), which ends at 864 of 1,080 points. The bar's
top edge is at about 835. The test for Find on Page looked at a match at the
very end of a page, where the bar moves to the top.

**Fix.** The bar reports its top edge, and the band ends 24 points above it
(`PageFind.area`). `PageFindTests.aMatchFromBelowStopsAboveTheBar` and
`TextViewerTests/testFindOpensTheFoldedRowItLandsOn` hold it.
