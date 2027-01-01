# Audit: autoconsent 19.1.0 to 19.6.0, 2027-01-01

Read before moving Answer Cookie Banners from `@duckduckgo/autoconsent`
19.1.0 to 19.6.0. The questions are those of the
[18.13.0 audit](2026-12-04-autoconsent-18.13.0.md): does the new code reach
the network, run strings as code, store or send anything; does anything now
click "accept" or a button that only acknowledges a notice; and does the
local change still keep every style element out of the page. The dependency
note of the day
([section](../research/2026-12-08-dependencies.md#2027-01-01-updates-taken))
lists it with the other updates.

| What | Read | Verdict |
| --- | --- | --- |
| `dist/autoconsent.playwright.js` | the whole diff from 19.1.0 (209 lines) | Pass, with one setting to turn on |
| `lib/` (eleven files changed) | the whole diff | Pass |
| `rules/compact-rules.json` | compared with 19.1.0 by script (105 rules added, 21 removed, 85 changed); the opt-out steps of every new or changed rule; every generic prehide selector parsed in WebKit | Pass |

## The version

19.6.0, published 2026-12-23 15:26 UTC, is the newest release and passed
seven days on 2026-12-30.

- The tarball matched the registry's `dist.integrity`, recomputed:
  `sha512-ekdHBORxcy5V8/9V0LklIjlESlMNgDzowkuEvBaMuINwJ+MpjMgdMUiu/8PJVKv8VaB41O7TskCP2169qAbxZQ==`.
- SHA-256 as published: `autoconsent.playwright.js`
  `9d2bda16f86c521945cda76f7725314aa65bf9b027677e871021a6dc522bf987`,
  `compact-rules.json`
  `9b5f3005342c05f7abc42ffd4ccf6a793c2d78154dad30f344893c7fe0e42e08`. The
  licence (MPL-2.0) is byte for byte the same.
- **Not done: the bundle rebuilt from its sources.** This Mac has no
  esbuild, and the rule is to install nothing from the package.

## The setting: Google's second dialog

Some sites show their own banner and, after the answer, Google's Funding
Choices dialog. The rules of 19 such sites used to answer both. 19.4.0
took the second step out of them and put it in the library, behind a new
setting, `detectMultipleCmps`, which is **off** unless the app turns it on.
A plain update would have left that dialog on screen on those sites.

`CookieBanners.swift` now turns it on. After an opt-out that worked, in the
top document only, the library looks for the dialog every half second for
5 s and runs its own `funding-choices` rule on it, which presses Do not
consent. It sends the app no message about it, so the diagnostics log
names only the first banner. Every site gains it, not only those 19.

`CookieBannersTests` checks that the setting is sent, and
`testGooglesDialogAfterTheSitesOwnBannerIsRejectedToo` checks both answers
on the test page `/cookie-banner?known=1&then=google`.

## What changed in the code

- **Nine page-world snippets more** (113). They call a consent manager's
  own reject method, read its state, or press its button. None writes
  storage or makes a request.
- **Heuristic text** in Finnish, Polish, German and French. The new reject
  patterns are anchored at both ends, and none matches a plain "accept".
- **Less work at a time:** the generic rules are checked in batches with a
  pause between them, and text is read with `textContent` instead of
  `innerText`, which makes WebKit lay the page out.
- consentmanager's, Evidon's, TrustArc's and Admiral's own code got fixes.
- `fetch`, `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `EventSource`,
  `eval`, `new Function` and `import(` appear nowhere, as before, and
  `postMessage` still once.

The local change applied as a patch with no fuzz; its lines are the same
as in 19.1.0. Nothing calls `getStyleElement`.

## The rules

2,020 rules become 2,104. The format is the same: `v: 1`, eleven fields,
the same step names and minimum versions.

- The compact set says what `rules/rules.json` says (`rules.py`).
- **32 more rules answer a notice that offers no choice with its only
  button**; `autoconsent_notices.py` finds 278 (99 generic) where it found
  246 (84 generic). Answer Cookie Banners' Reject leaves them alone.
- The other new and changed rules press reject, "only necessary" or close,
  or untick boxes and save. None picks a lone accept, with the exception
  below.
- **Two rules the list misses:** `cnnbrasil` (there before) and
  `librettidopera.it` (new) press a notice's only button under Reject.
  `autoconsent_notices.py` compares what opt-out and opt-in click, and
  these two opt-ins have an optional second click that the opt-out lacks.
  Left as it is: two sites, and a looser comparison would take in rules
  that do reject.
- 24 new rules are cosmetic: they hide a notice and answer nothing.
- There are 22 frame rules (21 before); none hides anything.
- WebKit parses all 1,032 generic prehide selectors
  (`prehide-selectors.swift`).

## What ran

`rules.py`, `prehide-selectors.swift` and `autoconsent_notices.py` as
above. The tests are in the dependency note. No real site was opened and
nothing ran on an Apple TV.
