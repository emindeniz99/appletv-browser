# kur.doviz.com's page process ends every minute or two

Status: closed

The page's own memory grows until tvOS ends its process, every 7 to 10 minutes,
and the browser brings it back at once
([2027-01-02](#three-long-visits-on-the-tv-2027-01-02)).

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

## Measured again, 2026-11-14: the page grows in Safari too

Simulator, branch `fix/open-bugs-1114` at `6c73c3f`, Debug; the page
process's footprint (`footprint -p`) every 30 s, with nothing pressed:

| Where | Start | After about 5 min | Rate |
| --- | ---: | ---: | ---: |
| The app on tvOS 27.2, block lists on | 506 MB | 861 MB | about 70 MB a minute |
| The app, `-settings.blockAds NO` | 477 MB | 1,418 MB (6.5 min) | about 145 MB a minute |
| Safari on an iPad simulator (iOS 27.2), no blocking | 491 MB | 924 MB (7.4 min; it fell back by up to 270 MB at some reloads) | about 60 MB a minute |
| Safari on an iPhone simulator (the mobile site) | 375 MB | 490 MB, flat after 2 min | none |

The iPad gets the same desktop page as the TV, and Safari grows on it at
about the rate the app does with its lists. So the growth is the page's
and WebKit's, not something the app adds. The footprint rises both at the
page's own main-frame reloads (about every 2 min) and between them; the
app's log shows no ending and no reload of its own. The samples were taken
at load averages of 10 to 750 (other agents' builds), which slows both
sides alike. Turning blocking off
doubles the rate, so the ads the lists block are part of it.

What the lists miss: with blocking on, the page still loads an ad-recovery
network (a loader script on a CDN host, then about 140 requests a load to
random subdomains of a domain it rotates) and two ad networks of its own.
Blocking those hosts in My Filters made the network switch to another
domain at once; blocking that one and the loader too made the page show a
`confirm()`, "Please allow ads on this site", again after every Cancel,
with the page's content gone. So blocking by host cannot make this page
lighter without breaking it.

Still open: the TV's own log line with the reason (`memory limit` or
`crash`) for this page. If it is the memory limit, nothing in the app's
reload causes it, and the remaining choices are the owner's: leave the
page as it is (it reloads where it was), or block the page's ads with a
site rule and accept the dialog.

## The reload budget, 2026-11-15

The tab on screen now reloads twice per burst of endings (endings less
than a minute apart) and at most five times in ten minutes
(`CrashRecovery.Budget`, [`engine.md`](../engine.md#browserwebview)).
Before, it reloaded once per 30 s, so this page, ending every one to two
minutes, reloaded every time. Now:

- Endings less than a minute apart: two reloads, then "This Page Stopped
  Working" at the third.
- Endings one to two minutes apart: five reloads, then stopped at the
  sixth ending, five to ten minutes in. Burst re-arming alone would have
  reloaded it for good.
- Endings two minutes apart or more: it goes on reloading where it was,
  as before, at most once every two minutes on average.

Nothing else about this bug changed: the TV's log line with the reason is
still what it waits for, and the owner's choices above stand. If the owner
wants the page stopped sooner, the numbers to change are
`CrashRecovery.maxReloadsInWindow` and `longWindow`.

## Not seen on the TV, 2026-12-22

On the Apple TV (tvOS 27.2.1, main `70ccaf23` plus the mute flag), the same
page stayed on screen for eight minutes in a private tab in Guest, with block
lists on and nothing pressed. Its process never ended, no line in the log
says `Web content process ended`, and the page's own reload (19:42:42 UTC in
the log, when its video unloaded and started again) came as before. The page
was still on screen at the end. In November it ended three times in three
minutes on the owner's TV, in a normal tab.

So the reason is still not in a log. Leave this open until an ending is
caught, or close it if the page holds through a longer visit in a normal
tab.

## A page that tvOS ends for memory says "crash", 2027-01-01

On the Apple TV (tvOS 27.3.1) a test page took more memory until its process
ended, eight times. tvOS's own reports (`JetsamEvent`, reason
`highwater`) say that it ended the page's process for memory, at 1,041 to
1,290 MB. WebKit told the app reason 3 each time, and the log line reads
`Web content process ended on … (crash)`. So the line this bug waited for,
with `memory limit`, may never come: `crash` is what an ending at tvOS's limit
looks like, and the report beside it
(`xcrun devicectl device info files --domain-type systemCrashLogs`) tells it
from a real crash. tvOS writes a report for some endings only.

The reload now draws the page with one pixel a point, which needs less memory
([measured](../research/2027-01-01-fewer-pixels.md)). Whether that is enough
for this page, which goes on growing, was not tried.

## Three long visits on the TV, 2027-01-02

Apple TV 4K (2nd generation), tvOS 27.3.1, a normal tab in a test profile,
muted, scrolled by script, build `81b21c6f` for the first two visits and `94eff752`
for the last. The memory is the kernel's footprint (Instruments), the endings are
the app's log and tvOS's `JetsamEvent` reports.

| Visit | Endings, after | The page process's memory |
| --- | --- | --- |
| Block lists on, 12 min (stopped) | 8 min 15 s | ended at 844 MB |
| Block lists on, 37 min | 9 min 36 s, then 7 min 24 s, then none in the last 20 min | 425 MB after half a minute, 635 after 7 min, ended at 850 MB; in the last stretch 482, 772, 830, then 275 MB once the page had reloaded itself |
| Block lists off, 15 min | 7 min, then 6 min 47 s | 390, 561, 762 MB, ended at 841 MB |

- **The reason is memory.** All three reports say `highwater` for the page's
  process, at 841 to 850 MB; two of the five endings left no report. The app's
  line says `crash`, as it does for every ending at tvOS's limit.
- **The page comes back each time,** where it was, and was there at the end of both
  whole visits. Endings 7 minutes apart never use up the reload budget. The
  endings every minute or two of November did not come in an hour of visits.
- **Fewer pixels do not help this page.** Drawn at one pixel a point after an
  ending, it lived 7 min 24 s against 9 min 36 s before, and 6 min 47 s against
  7 min. Its memory is not its picture.
- **What grows** is what WebKit allocates for the page (`WebKit Malloc` in the
  simulator: 443 of 511 MB, later 734 of 847 MB), while the page itself has 24
  to 33 elements behind its ad wall, and about 2,700 without it, which do not
  grow. WebKit's own low memory signal gave back 270 of 816 MB there; the rest
  is in use. A reload by the page itself gave most of it back on the TV.

**What we could do, and why not:** end or reload the page ourselves before tvOS
does. That is the same reload, a little earlier, and it would hit pages that
would have gone on. Safari on an iPad grows at the same rate (2026-11-14).

The first visit ran while a leftover of Instruments held 1.9 GB of the TV's
memory ([how to see it](../testing.md#the-memory-of-a-page-on-the-tv)); its
ending came at the same size as the others. An earlier try was stopped
because somebody touched the remote, and is not counted.

**With blocking on, the page is hidden.** Half a minute after it opens it shows
"Please allow ads on this site" in place of its content, and with blocking off
it does not, so it notices the blocking. uBlock's list has a rule for it,
`doviz.com##+js(trusted-replace-argument, Element.prototype.setAttribute, …)`, which is skipped here
because AdGuard's library has no such scriptlet
([known limits](../ROADMAP.md#known-limits)). Whether that rule would be enough was
not tried. Until then, turning blocking off for the site shows the page.

Scripts: `long-visit.mts`, `footprints.py`, `endings.py`
([scripts](../research/2027-01-02-open-bugs-on-the-tv/)).
