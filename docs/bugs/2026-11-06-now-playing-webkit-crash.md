# WebKit stopped the app while updating Now Playing

Status: fixed (ff23977, f575647)

Found in the TV's crash reports: at 22:27:36 on 11-06 a WebCore assertion in
`Style::Resolver::~Resolver` stopped the app. The stack runs from WebKit's
own Now Playing timer (`MediaSessionManagerCocoa::updateNowPlayingInfo`)
through `HTMLMediaElement::isNowPlayingEligible` into `Page::~Page`: a page
was destroyed while its media session was still being listed, so the last
reference to it went inside that loop. That points at a web view released
while its page still had media. Not reproduced. Open: close a tab, or let
a page process end, while its video or audio plays, and read the crash
reports afterwards; if it repeats, pause the page's media before the web
view goes.

Tried on 2026-11-08 (simulator `WebBrowser-Testbed-BG`, branch
`fix/open-bugs`, Debug with Address Sanitizer), with `/audio?autoplay=1`
playing each time: Close Tab from the menu four times (the menu suspends
the page's media first, since `7abc25a`, after this crash), a tab closed
from the phone remote's tab list four times with nothing in between (the
log shows the audio playing until the close), and the page's web content
process killed (`kill -9`) three times. No crash, no crash report, no
sanitizer report; the app played the next tab or the reloaded page each
time. Address Sanitizer instruments the app, not WebKit, whose own
assertion this was, and the simulator's WebKit is a release build, so a
miss here says little. Still open; nothing changed for it.

## Cause: the UIWebView engine, gone since 2026-11-07

Read again on 2026-11-14 (`Browser-2026-11-06-222736.ips`, kept in
`~/Library/Caches/appletv-browser/crashes`): the crash did not come from
WKWebView. Its main thread is the app's own (`UIApplicationMain`, `main`),
and beside it run WebKitLegacy's `WebThread`, in `-[WebHTMLRepresentation
dealloc]` and `-[WebDataSource dealloc]`, and its `LocalStorage` thread.
WebKitLegacy is the UIWebView engine, which runs pages, their
`HTMLMediaElement`s and WebCore's Now Playing timer inside the app. So a page
was torn down on the WebThread while the main thread's Now Playing timer
walked its media sessions: two threads in one WebCore page. The build is
unknown, but the newest commit on main before 22:27 was `a359a87`, when
the engine was still `WBWebView` over UIWebView. WKWebView replaced it in
`ff23977` (00:22 on 11-07) and `f575647` deleted it.

With WKWebView a page, its media elements and that timer live in the web
content process; the app process holds no WebCore page, so this stack cannot
recur in it. Checked in the simulator (`WB-Pool-tv4`, branch
`fix/open-bugs-1114` at `6c73c3f`, Debug, on a live page): `sample` of the
app lists no `WebThread` and no `LocalStorage` thread. WebKitLegacy is
mapped (WKWebView links it) but never starts. The tries of 2026-11-08
above exercised WKWebView, which is why they found nothing.

Not done: building a pre-`ff23977` app to reproduce the race. The code is
gone and the race needs a page torn down while the timer runs, so it
could take many tries to show anything.

What would have caught it: `crash_report.py` (`crashes.sh`) now adds
`engine: WebKitLegacy, pages in the app process (a WebThread runs), not
WKWebView` to a report like this one, and for a build it cannot name, `main
before the crash: <hash> <date> <subject>`, so a report from before the
engine change says so (`scripts/device/test_crash_report.py`).
