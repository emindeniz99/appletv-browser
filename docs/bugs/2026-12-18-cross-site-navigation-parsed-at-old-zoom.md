# A page of a site with another zoom was parsed at the previous page's zoom

Status: fixed (1905c2f1)

Found on 2026-12-18, as the case left open by
[`2026-12-18-first-page-parsed-at-100.md`](2026-12-18-first-page-parsed-at-100.md):
that fix gave a new web view its zoom before its first load, and left a
navigation in a web view that already shows a page.

## What happened

The tab set WebKit's view scale at each main-frame commit
([`engine.md`](../engine.md#page-zoom)). The commit reaches the app after
the web process has begun the document, so a page of a site zoomed otherwise
than the page before it ran its first scripts at the old width. A site that
picks its layout once, from `innerWidth` or a media query read in a script,
kept the layout for the old width.

## Measured

tvOS 27.2 simulator, Debug build, `CrossSiteZoomTests`. Two sites on one
test server: `127.0.0.1` has no zoom of its own and opens at Default Page
Zoom, 175% (1,097 CSS pixels wide); `localhost` has This Site at 300% (640
pixels). `/small-targets` reports the width its script reads as it is
parsed, and the width on each `pageshow`, `resize` and `pagehide`
([`test-pages.md`](../test-pages.md), row 53). Each cell is the first width
the arriving page read.

| Navigation | Expected | Scale at the commit (before) | At the answer (the fix) | At the navigation's start |
| --- | --- | --- | --- | --- |
| Link, 175% to 300% | 640 | 1097 | 640 | 640 |
| Typed address, 175% to 300% | 640 | 1097 | 640 | 640 |
| Link answered with a 302 to the other site | 640 | 1097 | 640 | 640 |
| Back to 175%, page from the back-forward cache | 1097 | 1097 | 640, then 1097 at the commit | 640 |
| Forward to 300%, page from the back-forward cache | 640 | 640 | 640 | 1097 |
| Back in a restored tab, 300% to 175% | 1097 | 640 | 1097 | not run |

Before the fix the typed address read 1097 in three runs, the link and the
redirect in two each, and the restored tab's Back 640 in one. That Back loads
the page again: the history lives in a new web view, made at the zoom of the
page it restored.

A plain Back or Forward between the two sites came from WebKit's
back-forward cache every time, so the page was not parsed again. The page
stayed in the cache with `Cache-Control: no-store` (over HTTP) and with an
`unload` listener too, so no other plain Back could be measured.

## Cause

`BrowserTab.webViewDidCommitLoad` set `viewScale` from the committed address.
The previous fix also sets it when the tab makes a web view, which covers the
first load only.

## Fix

The tab now sets the scale when the main frame's answer arrives
(`webView(_:willShowMainFrameAnswer:)`, called from WebKit's
`decidePolicyForNavigationResponse` before the app allows the answer), from
the answer's address: after a redirect, the address it landed on. WebKit
starts on the document only after that decision, so the document is parsed at
the scale. A 204 or 205 answer leaves the scale alone, and a load that ends
before its commit (`didFailLoad`) puts the zoom of the page on screen back.
The commit still sets the scale, for a page that had no answer (one from the
back-forward cache) and for a WebKit that gives the app no answers
(`WebKitRuntime.canReadResponses` false).

## The ways compared

- **At the answer (chosen).** All three first visits read 640. The page being
  left reported no `resize` before its `pagehide`, so it did not reflow on
  screen while the next page loaded. One cost: WebKit keeps a page of another
  site in its own process when it goes into the back-forward cache, and that
  process already got the next site's scale with the answer. Back to it then
  showed the page with `pageshow` reading 640, and the commit set 1097 13 ms
  later (650 ms on a Mac with a load average over 100). A screen recording of
  that Back showed the 300% page until the restored page appeared at 175%:
  no frame showed the restored page at 640. Only a `pageshow` handler that
  reads the width sees the wrong value, and the page's layout was made at its
  own width when it was first parsed.
- **At the navigation's start** (`decidePolicyForNavigationAction`, where the
  tab already sets the user agent per navigation). The first visits read 640
  too, but the page being left reflowed to the next site's width while the
  next page downloaded (its `pagehide` reported 640), and both Back and Forward
  from the back-forward cache read the other site's width. Worse on every
  count.
- **A new web view for a navigation that changes the zoom.** It would parse
  every page right, cached pages included, but each such navigation would
  start a web process and lose WebKit's back-forward cache and the page's
  state (a single-page site's views, a form's input) for Back. The
  `pageshow` window above does not justify that.
- WebKit's public `pageZoom` does not reflow the page
  ([`engine.md`](../engine.md#page-zoom), row a).

No WebKit call reaches only the next page's process: the view scale goes to
the page on screen, and with the answer to the process loading the next page
too.

## Tests

`CrossSiteZoomTests` (UI): a link, a typed address, a redirect and Back in a
restored tab, each to a site with another zoom. All four failed with the
scale set at the commit (1097, 1097, 1097, 640) and pass with the fix.
`testBackAndForwardFromTheCacheEndAtEachSitesZoom` checks that a page from
the back-forward cache ends at its own site's width: it passes before and
after, and fails if the commit stops setting the scale. Device check: item
118 in [`device-checklist.md`](../device-checklist.md).

Not measured: a navigation between two hosts of one site (`a.example` and
`b.a.example` with different zooms), which WebKit keeps in one process. The
scale and the answer's decision go to that process in order, so the page
should be parsed at its zoom; the test server has no second host on the same
site to try it.
