# A new web view's first page was parsed at 100% under the default 175% zoom

Status: fixed (f0d3c8d7)

Found on 2026-12-18 while chasing a missed click in `MagnifierUITests`. The
missed click turned out to be the test's own timing; the zoom bug sits
underneath it. Both are below.

## What happened

Page zoom reflows the page through WebKit's view scale
([`engine.md`](../engine.md#page-zoom)). The tab set the scale at each
main-frame commit. A new web view starts at scale 1, so the first page of
every new web view (the page opened at launch, a new tab, a restored tab, a
tab whose engine was dropped and made again) got its zoom only after WebKit
had started on the document:

- The page's own scripts read the unzoomed viewport while it loaded:
  `innerWidth` was 1920 at the 175% default, where it should be 1097. A
  site that picks its layout once at start (from `innerWidth` or a media
  query read in a script) kept the layout for a 1,920-pixel screen.
- On the first launch after an install, the first frames showed the page
  at a scale of 1.96 (a 980-pixel layout on the 1,920-point screen), and
  270 ms later it reflowed to 175%.
  The scroll view's scale went 1.0, then 1.96 141 ms after the commit,
  then 1.75 409 ms after it.

`/small-targets` (row 53 of [`test-pages.md`](../test-pages.md)) now
reports the width its script reads as it is parsed. In the tvOS 27.2
simulator, six launches in alternation: 1920 three times with the scale set
at the commit, 1097 three times with it set before the load. A restored
tab read 1920 too.

## Cause and fix

`BrowserTab.webViewDidCommitLoad` set `viewScale` on the commit callback,
which reaches the app after the web process has begun the document. The
tab now also sets it when it makes the web view (`BrowserTab.makeView`),
from the zoom of the address it is about to load (the site's zoom or
Default Page Zoom), so WebKit has the scale before the first request.

Other ways compared:

- WebKit's public `pageZoom`: it does not reflow the page (engine.md's
  table, row a), so it is no use for this.
- Setting the scale when the main frame's response arrives, before the
  commit: the page on screen would reflow to the next page's zoom for a
  moment. Only a navigation between sites with different zooms needs it,
  and nothing measured shows that case wrong yet.
- Holding clicks until the page is drawn: it leaves the page's scripts on
  the wrong width, and the click finding below shows nothing to fix there.

Not covered here: a navigation in an existing web view to a site whose zoom
differs from the page on screen. It was measured and fixed in
[`2026-12-18-cross-site-navigation-parsed-at-old-zoom.md`](2026-12-18-cross-site-navigation-parsed-at-old-zoom.md).

`FirstPageZoomTests` opens `/small-targets` at launch and again from a
restored session, at the default zoom, and expects 1097 both times. It
failed on both with the scale set only at the commit (1920, 1920) and
passes with the fix. Device check: item 117 in
[`device-checklist.md`](../device-checklist.md).

## The missed click: the test, not the app

`MagnifierUITests` launched with `-settings.defaultZoom 1` because at 175%
its first Select hit no button (the click reached the page at 960, 540)
whenever another test had run first in the same install. The setting hid
the cause.

The test pressed Select as soon as the page's script reported, and that
script runs while the page is parsed, before WebKit draws anything. Until
the first frame the web view's scroll view has no content (content size
0 by 0) and the empty view's scale, 1. The pointer's page coordinates are
the screen point divided by that scale (`PageGeometry.pagePoint`), so the
click went to 960, 540 where the page, once drawn, has the middle button at
548, 309. Logged in the failing run: commit, click 594 ms later with the
content size 0 by 0 and scale 1, page drawn 1,216 ms after the commit. The
gap ran 150 to 300 ms on a quiet launch and up to 1.2 s on a launch after
another test, while the app converted block lists. Without the
workaround, and with the fix above in place, the pool simulator missed in
three runs of four. The one pass ran that test alone, first in a fresh
install.

WebKit sets the scroll view's scale and shows the page's first frame in the
same step, so a viewer never sees the page while the scale is stale. A
Select in the gap lands on a page nobody can see yet, as it would at 100%.
The app keeps that behaviour.

The test now waits until the page is on screen (the red of the button two
to the right of the pointer, sized in screen points, so the same place at
any zoom) and runs at the default 175%. It passes. No other UI test sets
Default Page Zoom for this reason: `FocusTransitions` sets 100% for Fit to
Width, whose automatic fit does nothing at 100%, and 200% to test reflow.
