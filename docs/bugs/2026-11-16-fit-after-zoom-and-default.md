# Zoom In then Default right after a load can leave the page at 150%

Status: fixed (61349450)

The phone remote's quick tier failed once with "the zoom level resets to
Default (175%)": after Zoom In and Default from the phone, the page was at
150%. Reruns passed. The check opens its test page, waits for the title
`ready`, and sends Zoom In and Default about 0.3 s apart.

The cause is in the app's automatic fit (`BrowserTab.fitAfterLoad`). Half a
second after a load it measures the page and fits it to the width, unless
the site has a zoom of its own or "the owner zoomed since it loaded". That
last test compared levels: the zoom now against the zoom at the load. Zoom
In then Default puts the level back where it was, and Default also forgets
the site's zoom, so the fit saw a page nobody had zoomed. Its measurement
came while the view was going back from 200% to 175%: the viewport was still
960 CSS pixels wide (1,920 / 2) and the page already laid out 1,097 wide
(1,920 / 1.75). That reads as a page too wide for the screen, and
`FitToWidth.wideZoom` gives 1.75 x 960 x 0.98 / 1,097 = 1.50. That is the
exact level the check saw.

The owner can do the same on the TV: Zoom In and Default (or a Website
Settings reset) within about half a second of a page finishing its load.

Fix: the tab counts the zooms the owner chooses (`applyZoom`), and the fit
leaves the load alone once that count moved since the load, whatever the
level is now (`FitToWidth.afterLoad`'s `ownerZoomed`). The package test
`AutomaticFitTests.ownerZoomedAndBackToDefault` feeds it the mixed layout:
150% without the owner's zoom, nothing with it.

Checked on 2026-11-16 in a tvOS 27.2 simulator (Release): `e2e:quick` passed
5 times in a row (62 and 71 checks), then the full `e2e` (104) and
`e2e-secure` (205).
