# kur.doviz.com's page process ends every minute or two

Status: open

The diagnostics log shows `Web content process ended on
https://kur.doviz.com/serbest-piyasa/amerikan-dolari; reloading` three
times between 16:03 and 16:06 UTC, while the owner was on the page; the app
reloaded it each time. That was G's build at `03da5f5`.

Traced in the simulator (`WebBrowser-Testbed-BG`, main `7d3a4b5`, Debug,
blocking on, 2026-11-08): the page's web content process grew without
pause, 945 MB after 30 s, 1.7 GB after 2 min, 2.8 GB after 6 min, and the
page navigated its own main frame again after about 2 min without giving
any of it back (WebKit's log: 2.1 GB "after the page load"). The
simulator's processes have no memory limit (RunningBoard: "not jetsam
managed"), so it never ended there in 7 minutes. An Apple TV gives a web
content process far less, so the TV's endings every minute or two fit
WebKit killing it at its memory limit, over and over, as the page grows
again after each reload. That is the page's own memory, not the app's.

The app's part: the log could not say why a process ended. WebKit says
it only through a private delegate call
(`_webView:webContentProcessDidTerminateWithReason:`), which it calls
instead of the public one when both exist (a `kill -9` of the process in
the simulator reached only the private one, as reason 3, a crash). The tab
now gets the reason and the line reads `Web content process ended on …
(memory limit); reloading` (or `crash`, `CPU limit`). The reload keeps the
place: scrolled to 2,000 points on `/readability`, the process killed, the
page came back at 2,000. Open until a TV log names the reason for this
page; if it is the memory limit, the page needs blocking of whatever grows
(its chart and ads were not separated here), not a change to the reload.
