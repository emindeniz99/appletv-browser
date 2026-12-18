# C26: block third-party requests per site

Area: Blocking, privacy, stability. Row C26 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18: This Site > Third-Party Requests, off by default, with
Block and Block, Allow Video, and a host list per site
([`2026-12-18-third-party-requests.md`](../done/2026-12-18-third-party-requests.md)).
The comparison and the choice are under [Ways compared](#ways-compared).

## Ways compared

The question: how should one site's pages stop loading from other sites,
with a way back for the hosts a player needs?

**What WebKit can block where.** A content rule list judges every load
of a page: pictures, style sheets, scripts, fonts, fetch and XHR
(`raw`), media, frames (`document` with `load-type: third-party`; a
page's own document is never third party), pings, web sockets and
`popup`. The navigation delegate (`decidePolicyFor`) sees main frames
and frames only, never a subresource, a fetch or a media request.

1. **A decision in the navigation path.** It could refuse a third-party
   frame, and nothing else: an ad script, a tracking pixel and a fetch go
   through. It cannot do C26's job alone. It does fit C36, which judges
   only top-level documents.
2. **One list for every site**, a `block` rule with `if-domain` per site
   and its host exceptions with the same `if-domain`. One list attached
   always, matched by WebKit per page. Every change recompiles all of it,
   with the old list in force until the new one is ready; the list names
   every site that chose it, and a private tab's choice would be written
   into the same file as the profile's.
3. **One small list per choice**, turned on per page: chosen. A choice
   is a list of 1 rule (Block), plus 2 per allowed host, plus 12 for the
   video preset. Its name is a digest of its JSON, so sites with the same
   choice share it and no site name is written. Each main-frame
   navigation turns on only its page's list, the same private WebKit call
   Block Ads on This Site uses. A private tab's list stays apart and goes
   with the private session.

**Measured** in the tvOS 27.2 simulator (`-WBThirdPartyProbe YES`, a
scratch store, three launches on 2026-12-18 with the Mac's load average
at 120 to 135, so single values jump):

| List | Rules | Compile |
| --- | --- | --- |
| One site, Block | 1 | 5, 30 and 72 ms (72 on the first launch, with a new store) |
| One site, Block, Allow Video, 10 hosts | 33 | 8 to 11 ms |
| Way 2, 1 site with 5 hosts | 6 | 4, 6 and 417 ms |
| Way 2, 100 sites | 600 | 31, 44 and 386 ms |
| Way 2, 1,000 sites | 6,000 | 360 to 532 ms |

The outliers come from the loaded Mac, not from the list: a 6-rule list
cannot take 400 ms of WebKit's own work. Way 2 grows with every site
added, and every change pays for all of them; way 3 pays for one site.

**Rule-count limits.** WebKit takes up to 150,000 rules per list. Way 3
lists hold tens of rules. Way 2 would reach the limit only past 25,000
sites with five hosts each, so the limit decides nothing here; the
recompile on every change does.

**What a fourth list costs.** The block lists are up to six groups of up
to 117,000 rules, compiled at the first launch or after a refresh, which
took 1.7 to 3.3 s per group in the simulator on the same night and 0.8
to 7.1 s on the TV. Third-Party Requests adds one list per distinct
choice, not one big one:

- Compile: milliseconds per choice. WebKit compiles one list at a time per
  process, so a choice made while a group compiles waits behind it. A
  navigation to a site with a choice waits for its list at most 2 s
  (`ThirdPartyBlocker.navigationWait`), then loads without it and logs
  "Third-party list not ready"; the list applies from the next load.
- Disk: the store in `Caches/ThirdPartyRuleLists` holds the compiled
  lists of the run, a few KB each, and is emptied at launch.
- Per request: every web view has every compiled list attached, and each
  page turns on only its own. Not measured; a disabled list should cost
  WebKit nothing per request, and the page's own list has a handful of
  rules.
- No site that is not set pays anything: without a choice no list is
  made, and the navigation does not wait.

**The video preset's hosts.** Choosing Block, Allow Video over a page
allows, by registrable domain: the hosts of the streams the page played
and the frames they came from (`StreamCapture`), the page's frames that
cover a fifth of the window or more (one script, at the moment of the
choice), and the stream files its list already blocked. The page's own
site is never added. Whatever it misses shows under Hosts after the
reload, with a switch for each, so one press lets it through.

Checked only in the simulator; the TV's compile times are device
checklist item 104.
