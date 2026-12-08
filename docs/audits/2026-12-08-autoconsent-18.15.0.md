# Audit: autoconsent 18.13.0 to 18.15.0, 2026-12-08

Read before moving Answer Cookie Banners from `@duckduckgo/autoconsent`
18.13.0 to 18.15.0. The questions are those of the
[18.13.0 audit](2026-12-04-autoconsent-18.13.0.md): does the new code reach
the network, run strings as code, store or send anything; does anything now
click "accept" or a button that only acknowledges a notice; and does the
local change still keep every style element out of the page. The read
itself is in the dependency note
([`2026-12-08-dependencies.md`](../research/2026-12-08-dependencies.md#autoconsent-18130-to-18150));
this file adds the checks made when the files went in.

| What | Revision | Read | Verdict |
| --- | --- | --- | --- |
| `dist/autoconsent.playwright.js` | 18.15.0 | the whole diff from 18.13.0 (40 lines); the bundle rebuilt from the package's sources | Pass |
| `rules/compact-rules.json` | 18.15.0 | compared with 18.13.0 by script (196 rules added, 54 removed, 30 changed); every generic prehide selector parsed in WebKit | Pass |

## The version

18.15.0, published 2026-12-01 00:18 UTC, seven days old at 00:18 UTC on
2026-12-08. 18.16.0 passes the seven-day rule on 2026-12-09 and was not
read.

- The tarball, fetched again on 2026-12-08, matched the registry's
  `dist.integrity`, recomputed with `openssl dgst -sha512`:
  `sha512-13gqaYWIblM65fgtipCLCOpbEJW9sUUnSwSInYwJs5WkGV0KYd/zybd+rTG0ukMQYtZTGQHGQJRQzH7aQhecpQ==`.
  It is byte for byte the tarball the dependency check read that morning.
- **The bundle is what its sources say.** esbuild 0.28.1, already on the
  Mac (the package asks for `^0.28.0`; nothing installed from the package),
  with `build.sh`'s flags gave `dist/autoconsent.playwright.js` byte for
  byte but for the 28 comments that name each source file's path.
- Its SHA-256 as published is
  `e23ec066213c499f340a764885636e7d247039b9ca60e9a65f69b298f844442f`, and
  `compact-rules.json`'s is
  `9eb6cf62e4a1422021b5c380a90552280e197148e26d621c63445f0245a625fe`: the
  files the dependency check read. The licence did not change.

## What changed in the code

- One page-world snippet removed (a news site's check) and one added (a
  travel site's, which parses its consent cookie and catches its own
  errors). Still 96 snippets; none makes a request.
- Heuristic detect patterns for Chinese, and a wider Danish one
  (`(?:\S+ ){0,2}?\S*cookies`, bounded).
- A Chinese "got it" pattern in `ACKNOWLEDGE_PATTERNS`. A pop-up whose
  buttons only acknowledge is classified `tier1`, which "reject" mode does
  not act on, so the heuristic still never presses such a button.
- One consent platform's `detectPopup` asks for the page API once more
  when its box is visible before the API is ready.

No `fetch`, `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `eval`,
`new Function` or script element in the bundle. Nothing in the diff
touches the six places of the local change.

## The rules

[`rules.py`](2026-12-04-autoconsent-18.13.0/rules.py): 1,748 rules, the
compact set equal to `rules/rules.json`; 816 generic and 16 frame rules,
none of the frame rules hides; the same 27 eval snippets in opt-out steps.
Rules whose opt-out clicks what their opt-in clicks: 167 in this script's
count, 22 of them new. `scripts/vendor/autoconsent_notices.py`, which also
follows `if` branches, counts 192 (65 generic), up from 168 (54); Reject,
the default, disables all of them.

[`prehide-selectors.swift`](2026-12-04-autoconsent-18.13.0/prehide-selectors.swift):
WebKit parses all 819 generic prehide selectors. The plain list now keeps
its rule too, so the `:is()` of the local change no longer rescues
anything today; it stays for the next selector WebKit cannot parse.

## The local change

Made again from the diff of the 18.13.0 copy against its published file;
it applied to the same six places, and the diff of the new copy against
18.15.0 as published has the same lines. SHA-256 with the change:
`d0031159c5335c7db710a6fa4750a46ffe621c20ec93a650f67a5ec70b4fa118`.
`getStyleElement` keeps only its definition; the other style element the
bundle can make is the highlight of its `visualTest` option, which
defaults to off and which the app never sets, as in 18.13.0.

## Tests

`CookieBannerRulesTests`, `CookieBannerNoticesTests`,
`CookieBannerMessageTests` and `CookieBannerSheetsTests` (BrowserCore), and
the cookie tests of `PageIsolationTests` and `CookieBannerTests` (UI); the
commit names the runs.
