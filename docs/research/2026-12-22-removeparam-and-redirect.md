# `$removeparam`, `$redirect=` and `! Diff-Path:` (2026-12-22)

Three kinds of block-list line the app dropped, left open by the comparison
of 2026-11-21 ([ready-made blockers](2026-11-21-ready-made-blockers.md#what-to-take)).
Measured on our 17 default lists as fetched on 2026-12-22.

| Line | Decision | Why |
|---|---|---|
| `$removeparam` | **Built**, for page loads | 231 of the 271 rules can apply to a page, and 166 of them take out what ClearURLs' rules leave in |
| `$redirect=` | **Not built** | 61% are blocked already; what is left was written as a redirect because a plain block breaks something |
| `$redirect-rule=` | Never a block | it only names a stand-in for a request another rule blocks |
| `! Diff-Path:` | **Not built** | saves about 4 MB every 5 days, for 266 small requests in place of 6 |

The scripts are in
[`2026-12-22-removeparam-and-redirect/`](2026-12-22-removeparam-and-redirect/).
uBlock Origin and AdGuard are GPL-3.0: their documentation and behaviour
were read, no text or code was taken. The lists stay downloads.

## How the others treat them

| | `$removeparam` | `$redirect=` | `$redirect-rule=` |
|---|---|---|---|
| uBlock Origin (Firefox, MV2) | every request; regular expressions, exceptions | a block and a stand-in | a stand-in, if another rule blocks |
| uBlock Origin Lite (master, 2026-12-22) | plain names, by declarativeNetRequest; regular expressions refused | a DNR redirect to a file in the extension | dropped |
| AdGuard for iOS, AdGuard Mini | not supported | not supported | not supported |
| wBlock main (read 2026-11-21) | DNR, and `history.replaceState` in the top frame | compiled as a block, the stand-in a DNR redirect | dropped |
| wBlock 3.2.3 | dropped (AdGuard's converter) | dropped | dropped |
| This app, before | dropped | dropped | dropped |

Every one that applies a `$redirect=` rule also serves the stand-in. None
reads it as a plain block alone. On tvOS there is no way to serve one: the
content rule lists' `redirect` action works only in WebKit's own extension
host, which tvOS lacks ([`engine.md`](../engine.md#extensions)).

## `$removeparam`

The lists hold 271 distinct rules: 231 that can apply to a page (8 of them
exceptions) and 40 that name only requests a page makes (`$xhr`, `$script`,
`$3p`). None has an option we refuse. WebKit gives an app no way to change the
address of a request a page makes, so only the first kind can be used.
ClearURLs' rules already strip 57 of the parameters those name; the others
include `ttclid`, `gbraid`, `wbraid`, `gad_source`, `ysclid`, `igsh` and
the campaign names of eBay and several mail senders.

**Where to apply them.** (a) In the step that already cleans an address
before it loads. (b) In the page, with `history.replaceState`, as wBlock
does in the top frame: the server has the parameter by then. (c) A user
script that rewrites links: the page sees it. Chosen: (a). Runner-up: none
needed.

**How to carry them.** (a) As lines of the group's advanced rules, which are
defined as what WebKit's rules cannot express. They then follow each
profile's lists, refreshes, lists added by address and My Filters. (b) A
third file per group, with a digest in the manifest, the index and the
plans. Chosen: (a). Its cost: a changed `$removeparam` rule rebuilds the
advanced-rule engine, 2.3 to 3.5 s on the TV in the background, at a refresh
that converts the group anyway.

### A list must not hang the app

The value may be a regular expression, and the list a download anybody may
have written. `regex-engines.swift` ran eight patterns on a Mac, the time of
one test each:

| Pattern, text | ICU with a 5 ms deadline | ICU | Swift Regex | JavaScriptCore |
|---|---|---|---|---|
| `(a+)+$`, 41 characters | stopped at 5.3 ms | over 2 s | over 2 s | over 2 s |
| `^(a\|a)*$`, 41 | stopped at 5.3 ms | over 2 s | over 2 s | over 2 s |
| `a*a*a*a*a*b`, 2,000 | stopped at 5.1 ms | over 2 s | over 2 s | over 2 s |
| `^(?:(?:a*)*)*b`, 2,000 | stopped at 5.4 ms | over 2 s | over 2 s | over 2 s |
| `^(a*)*\1b`, 40 | stopped at 5.5 ms | over 2 s | over 2 s | over 2 s |
| `^((?!formats\|profile).)*$` (a list's own), 2,000 | 0.3 ms | 9 ms (first use) | 38 ms | 26 ms |
| `^(cookie\|ga_\|u_)`, 2,011 | 0.05 ms | 0.02 ms | 1.1 ms | 11 ms |

No engine on the platform is safe by itself. `NSRegularExpression` is the
only one that can be told to stop: with `.reportProgress` ICU calls back
every few thousand steps. The alternatives were an engine with no
backtracking (RE2 in C++, or one of our own) for the three expressions that
reach pages today, or refusing regular expressions. Chosen: ICU with a
limit of 10 ms of processor time a test and 50 ms an address
(`BoundedRegex`). Runner-up: refusing them, which would lose three rules
now and any that come.

## `$redirect=` rules

`measure_redirects.py` made one sample request for each rule, from its
address, sites and resource types, and read the JSON our converter makes of
the other rules as WebKit does (blocks, then the exceptions after them, for
each group). 978 distinct rules; 465 more are `$redirect-rule`.

| Stand-in | Rules | Blocked already | Blocked, but a list excepts it | Not covered | of those, naming no site |
|---|---|---|---|---|---|
| Empty script (`noopjs`) | 378 | 282 | 20 | 76 | 42 |
| Google IMA, the video ads SDK | 215 | 124 | 91 | 0 | 0 |
| Empty video or audio | 125 | 19 | 0 | 106 | 25 |
| Empty picture | 83 | 53 | 1 | 29 | 15 |
| Empty text, CSS, JSON | 60 | 40 | 1 | 19 | 13 |
| Google and Amazon ads, analytics | 32 | 29 | 1 | 2 | 1 |
| Other surrogates (Fingerprint, FuckAdBlock…) | 42 | 25 | 2 | 15 | 13 |
| Empty frame | 24 | 14 | 0 | 10 | 8 |
| Empty ad playlist (VAST, VMAP) | 5 | 3 | 0 | 2 | 2 |
| Empty | 4 | 3 | 0 | 1 | 0 |
| No sample (a regular expression) | 10 | | | | |
| **All** | **978** | **592 (61%)** | **116 (12%)** | **260 (27%)** | **119** |

What a plain block would do with the 260:

- **Video and audio (106, and 2 playlists): it can stop the film.** Many are
  as broad as `*.mp4$media` or `*expire$media` on a broadcaster's site.
  They work in a desktop browser because the film there comes through
  scripts and only the ad is a media request. This browser asks sites for
  the player Safari gets, where the film itself is often a media request.
- **Surrogates (17): the page calls into the stand-in** and waits for its
  answer. Left out, as the roadmap asked.
- **Empty scripts (76):** 34 name sites, 6 of those for an anti-adblock
  loader, where a script that fails is the sign of a blocker (not tried
  here). uBlock Unbreak's are there because the block broke the page. 42
  name no site.
- **Pictures (29) and text (19):** mostly 1-pixel images and answers that an
  adblock check looks for. A failed load is what it looks for.
- **Frames (10):** a blocked frame and an empty one look alike. Mostly small
  sites.

The 116 excepted ones are requests a list lets through on purpose, 91 of
them the IMA SDK on sites whose player does not start without it. A block
beside that exception would do nothing.

**Recommendation: leave them out.** The most that could be added safely is
50 rules (42 scripts, 8 frames) to 435,926, and each was written as a
redirect by an author who had a plain block to choose. **Runner-up:** those
50, read as blocks by `ConverterInput`, if the owner wants them; try a few
of their sites first.

Not checked: the sites themselves. The sample is one address for each rule,
so a rule for a whole host counts as covered when one of its addresses is.

## `! Diff-Path:`

Six of the 17 lists, AdGuard's, name a patch to their next version.
`diff_path.py` followed the patches from the versions of 2026-12-17 to those
of 2026-12-22, as a TV refreshing after their 5 days would: 266 patches of
265 KB in all, against 4,411 KB for the six lists whole. (A 304 does not
help here: after 5 days every one of them had changed.) So it saves about
4 MB every 5 days, on a home network, in the background lane. The group is
converted and compiled again either way, which is the part that takes time
on the TV. In return it needs a patch format, a checksum, and a way back to
the whole list when the chain is broken. Not surprising enough to build.

## Rule counts and time

The same text converted before (main) and after this change, on a Mac:

| Group | WebKit rules, before and after | Advanced rules before | After | Not convertible before | After |
|---|---|---|---|---|---|
| ads | 119,261 | 22,747 | 22,763 | 2,070 | 2,054 |
| privacy | 63,000 | 796 | 1,013 | 966 | 749 |
| privacy-2 | 126,394 | 979 | 981 | 417 | 415 |
| badware | 72,177 | 439 | 441 | 707 | 705 |
| annoyances | 19,567 | 3,977 | 3,979 | 392 | 390 |
| hosts | 35,527 | 401 | 403 | 410 | 408 |

WebKit's rules are the same set, rule for rule, in every group, so nothing
moves towards the 150,000 limit and there is nothing more to compile. (The
second fetch, 14 minutes later, had 4 new rules in `ads` from a list's own
update.) uBlock Unbreak's two rules for pages sit in every group, as that list
does; the app keeps one copy.

In a pool simulator on 2026-12-23 (tvOS 27.2, Debug), one build of this
branch with each set of lists, a fresh install each time, two rounds in
turn. "Before" is the lists as main converts them; main's own build was not
timed.

| | Before | After |
|---|---|---|
| Six groups compiled, added up | 17.8 s, 17.4 s | 18.0 s, 17.9 s |
| of that, `ads` | 5.8 s, 5.6 s | 5.9 s, 5.6 s |
| of that, `privacy-2` | 4.3 s, 4.3 s | 4.6 s, 4.6 s |
| Advanced-rule engine built | 3.51 s, 3.44 s | 3.82 s, 3.38 s |
| Next launch: engine loaded | 0.03 s, 0.02 s | 0.17 s, 0.02 s |
| `$removeparam` rules in use | 0 | 223 |

The compile has the same rules to read, so the difference of up to 0.5 s is
the Mac's (other builds ran beside it), not the change's. Once Unbreak's
copies are counted once, 223 rules and 8 exceptions are in use. The Apple TV
itself has not been measured (device checklist 124).
