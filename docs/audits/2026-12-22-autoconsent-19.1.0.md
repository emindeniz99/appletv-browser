# Audit: autoconsent 18.23.0 to 19.1.0, 2026-12-22

Read before moving Answer Cookie Banners from `@duckduckgo/autoconsent`
18.23.0 to 19.1.0. The questions are those of the
[18.13.0 audit](2026-12-04-autoconsent-18.13.0.md): does the new code reach
the network, run strings as code, store or send anything; does anything now
click "accept" or a button that only acknowledges a notice; and does the
local change still keep every style element out of the page. This is also
the first major version since 18, so a fourth question: did the API or the
rule format we use change. The dependency note of the day
([section](../research/2026-12-08-dependencies.md#2026-12-22-updates-taken))
lists it with the other updates.

| What | Revision | Read | Verdict |
| --- | --- | --- | --- |
| `dist/autoconsent.playwright.js` | 19.1.0 | the whole diff from 18.23.0 (47 lines changed) | Pass |
| `lib/` (nine files) | 19.1.0 | the whole diff | Pass |
| `rules/compact-rules.json` | 19.1.0 | compared with 18.23.0 by script (143 rules added, 1 removed, 28 changed); what each new or changed rule clicks, read as a list; every generic prehide selector parsed in WebKit | Pass |

## The version

19.1.0, published 2026-12-15 16:42:02 UTC, is the newest release past seven
days; 19.2.0 passes on 2026-12-23. 19.0.0 came out on 2026-12-14.

- The tarball matched the registry's `dist.integrity`, recomputed:
  `sha512-FhKRNPYtXuYX4SjkPX/sRbfVloFZdykdZjCWIQdcc/+dDp+zXjZqCyIVtnMgDi57dz/Ns5mj7qE64vEbcHs9wg==`.
- SHA-256 as published: `autoconsent.playwright.js`
  `d7bfd19f2d1bf021b5e07193e024aa542d046551dae679eb1b0514ad6195555e`,
  `compact-rules.json`
  `e8f97aaa08d2cfb7c8556d160c7a008288993b2c6e91ca433117b5be9c1ae973`. The
  licence (MPL-2.0) is byte for byte the same; the package still has no
  dependencies and no install scripts, and carries npm provenance.
- **Not done: the bundle rebuilt from its sources.** This Mac still has no
  esbuild, and the rule is to install nothing from the package. Every
  change in the bundle has its counterpart in the source diff.

## Why it is a major version

Upstream removed `openCmp`, a method that opened a consent platform's
settings (#3573). Nothing in this repository calls it. The other 19.0.0
change to the library, an option to encode the rules without their
self-tests, is for DuckDuckGo's own config; the published set still has
them, and nothing in the bundle uses the option.

The rule format is the same: `v: 1`, eleven fields a rule, the same five
index keys, the same step names and the same `minimumRuleStepVersion`
values (2 and 3). One thing about the index is new: the generic range and
the frame range now overlap by one rule, a consent platform's that runs in
the main frame and in frames. `CookieBannerRules` slices the two ranges on
their own and reads the rule's run context, as `filterCompactRules` does,
so it needs nothing.

## What changed in the code

- **Two page-world snippets added** (104 now). One detects an old consent
  plugin by a global function or its script element. One tests a stored
  choice by reading a cookie. Neither writes, posts or requests anything.
- **Heuristic text.** Three notice patterns in English and French, a wider
  Danish one (three words allowed between verb and "cookies", bounded),
  and Arabic for the first time: one notice pattern and two reject-button
  patterns, both anchored at start and end. The reject ones say "reject",
  "reject all", "reject all cookies" and "necessary only", also as
  "accept necessary only". None matches a plain "accept".
- **Waiting for the page.** The library waits for a change under the root
  element before it looks again. It now watches `document` for that, so a
  page that replaces its root element still wakes it.
- `fetch`, `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `EventSource`,
  `eval`, `new Function` and `import(` appear nowhere, as before, and
  `postMessage` still once.

Nothing touches the six places of the local change. It applied as a patch
with no fuzz, and the changed lines are the same as in 18.23.0.
`getStyleElement` and `appendStylesheetRule` stay in the file, unused.

## The rules

1,878 rules become 2,020.

- The compact set says what `rules/rules.json` says (`rules.py`).
- **17 more rules answer a notice that offers no choice with its only
  button**; `autoconsent_notices.py` finds 246 (84 generic) where it found
  229 (77 generic). Answer Cookie Banners' Reject leaves them alone, as
  the others.
- What the other new and changed rules click was read as a list: reject,
  "only necessary" and close buttons, or unticked boxes and then save.
  None clicks a lone accept. A few pick a button by its place in the
  banner, such as the first of two, and rest on upstream's own check of
  that site.
- 17 new rules are cosmetic: they hide a notice and answer nothing. The
  `hide` steps go through the local change to the app's own style sheets.
- Three new frame rules, for sites' consent pages or players in frames.
  Each clicks a reject or "necessary only" button and hides nothing.
- WebKit parses all 991 generic prehide selectors
  (`prehide-selectors.swift`), and the probe element is hidden under
  `:is()`.

## What ran

`rules.py`, `prehide-selectors.swift` and `autoconsent_notices.py` as
above; the `CookieBanner` suites after the move (`CookieBannerMessageTests`,
`CookieBannerRulesTests` and `CookieBannerNoticesTests` among them), all
passed. In a pool simulator: `CookieBannerTests` (3) and the four cookie
tests of `PageIsolationTests`, all passed.
No Apple TV step, and no real site was opened.
