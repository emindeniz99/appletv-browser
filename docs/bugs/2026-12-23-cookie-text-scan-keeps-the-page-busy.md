# A scan of the page's text for cookie banners keeps a new page busy

Status: fixed (49d4beac)

Found on 2026-12-23 while looking for what makes large pages slow in the app
([research note](../research/2026-12-23-large-page-cost.md)). With Answer
Cookie Banners on, the default, a page that has just loaded answered later
than it had to, and the more elements it had, the later.

## Cause

The app switched on autoconsent's `enableHeuristicDetection`. With it,
autoconsent reads the whole page's `innerText` after every attempt to find a
banner, up to 21 times, the first of them right after the load. The result
goes into two fields of its `report` message, and the app drops that message.
Nothing read it.

What answers a pop-up no rule knows is another setting, `heuristicMode`.

## Fix

`enableHeuristicDetection` is off. The vendored bundle is unchanged.

## Measured

tvOS simulator, Release, quiet Mac, a page built like a site's, median of nine
loads: ms from the page's elements being there until its main thread runs the
next thing it was asked to, having drawn or not.

| | 1,000 elements | 5,000 elements |
|---|---|---|
| setting off | 14 | 76 |
| before | 90 | 348 |
| after | 72 | 239 |

These are not the times until a viewer sees the page. The first measurements
were taken for that; the research note says why they are not.

## Tried and dropped

Starting autoconsent's search after a drawn frame. On top of the fix it
brought 3 ms.

## Tests

- `CookieBannersTests.noTextScan`: the scan is off, the app still drops the
  `report` message, and the vendored bundle uses the setting and its result
  nowhere else.
- `CookieBannerTests.testBannersAreRejectedByARuleAndByTheHeuristic`: a banner
  a rule knows but does not hide in advance, and one only the heuristic finds,
  are answered with Reject.

Not measured on the Apple TV.
