# WebKit stopped the app while updating Now Playing

Status: open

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
