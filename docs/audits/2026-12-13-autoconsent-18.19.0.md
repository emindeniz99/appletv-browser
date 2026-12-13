# Audit: autoconsent 18.15.0 to 18.19.0, 2026-12-13

Read before moving Answer Cookie Banners from `@duckduckgo/autoconsent`
18.15.0 to 18.19.0. The questions are those of the
[18.13.0 audit](2026-12-04-autoconsent-18.13.0.md): does the new code reach
the network, run strings as code, store or send anything; does anything now
click "accept" or a button that only acknowledges a notice; and does the
local change still keep every style element out of the page. The
dependency note of the day
([`2026-12-13` section](../research/2026-12-08-dependencies.md#2026-12-13-updates-taken))
lists it with the other updates.

| What | Revision | Read | Verdict |
| --- | --- | --- | --- |
| `dist/autoconsent.playwright.js` | 18.19.0 | the whole diff from 18.15.0 (198 lines, +58/−19), traced to its sources | Pass |
| `rules/compact-rules.json` | 18.19.0 | compared with 18.15.0 by script (201 rules added, 52 removed, 30 changed); every generic prehide selector parsed in WebKit | Pass |

## The version

18.19.0, published 2026-12-05 00:16 UTC, eight days old on 2026-12-13.
18.20.0 (2026-12-08) and later do not pass the seven-day rule yet; 18.23.0
passes on 2026-12-18.

- The tarball matched the registry's `dist.integrity`, recomputed with
  `openssl dgst -sha512`:
  `sha512-YWBCj4stsCmVPyPMw14NpOOvoX4dJRNI7qFht2EzULQ2hmLorRRcIA+EQAyXb55MkVqSRzdLJ5rLCzBQQasnZg==`.
- SHA-256 as published: `autoconsent.playwright.js`
  `cd8a81ca9317b5088601585e34b1b08def9c5ac9f371c879396de3accb4b9969`,
  `compact-rules.json`
  `06746414d72e7d8b24d4525b949acc12a6c3761730fb80e189b44d73a6ad4a32`. The
  licence (MPL-2.0) did not change; the package still has no dependencies
  and no install scripts.
- **Not done: the bundle rebuilt from its sources.** This Mac has no
  esbuild today, and the rule is to install nothing from the package. A
  reviewer matched every line of the bundle diff to the source diffs of
  `lib/eval-snippets.ts`, `lib/cmps/base.ts`, `lib/heuristic-patterns.ts`
  and the generated `heuristic-literals.ts`; `lib/encoding.ts` and
  `playwright/content.ts` did not change.

## What changed in the code

- **Four page-world snippets added, none removed** (96 to 100). One reads a
  consent manager's `localStorage` key for a car maker's site and writes
  nothing. Three serve the Transcend consent manager: one asks its API
  whether its view is open, one calls its `hideConsentManager()`, and one,
  used by a single rule for a government student-aid site, calls the same
  method while a child of `body` is `inert`. That last one leaves a
  `MutationObserver` on `document.body` for the life of the page, the first
  snippet to leave an observer running (an 18.15.0 snippet already leaves a
  `pagehide` listener). It calls only the consent manager's own method.
- **The generic Transcend rule now runs snippets.** Before, it set an inline
  style from the client world. Now `detectPopup` asks the API, and `optOut`
  tries the hide snippet first and falls back to the style. The snippet's
  comment says hiding records no choice; Transcend's documentation was not
  checked.
- **Detection patterns.** New English patterns for popup text, a wider
  Polish one, Chinese `(?:使用|利用)`, a CCPA reject pattern
  `do\s+not\s+share\s*(or\s+|and\s+)?sell`, and an anchored Chinese reject
  pattern. Every quantifier is bounded or linear.
- **`AutoConsentCMP`:** `optOut`, `optIn` and `openCmp` return false for an
  empty step list. The app uses `autoAction: "optOut"`, and no rule has an
  empty `optOut`.

Still no `fetch`, `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `eval`,
`new Function`, script element or URL in the bundle. Nothing in the diff
touches `prehide`, `undoPrehide`, `hide`, `stylesheet`, TrustArcTop or
Evidon.

## The rules

[`rules.py`](2026-12-04-autoconsent-18.13.0/rules.py): 1,897 rules, the
compact set equal to `rules/rules.json`; 908 generic and 16 frame rules,
none of the frame rules hides. Opt-out eval snippets go from 27 to 29 (the
two Transcend hide snippets). Rules whose opt-out clicks what their opt-in
clicks: 189 in this script's count, 23 of them new.
`scripts/vendor/autoconsent_notices.py` counts 229 (76 generic), up from
192 (65): 38 added, one removed. Reject, the default, disables all of them.

[`prehide-selectors.swift`](2026-12-04-autoconsent-18.13.0/prehide-selectors.swift):
WebKit parses all 915 generic prehide selectors (819 in 18.15.0).

The format is unchanged: `v: 1`, eleven fields per rule, the same five
index keys and the same step keys, so `CookieBannerRules` needs nothing new.

## The local change

Made again with the diff of the 18.15.0 copy against its published file;
its four hunks applied to the same places in 18.19.0. SHA-256 with the
change: `3e4791e87f456bd082f603ebbe446f1b853a5e1d168519045a743904946c9328`.
`getStyleElement` keeps only its definition.

## Tests

`CookieBannerRulesTests`, `CookieBannerNoticesTests`,
`CookieBannerMessageTests` and `CookieBannerSheetsTests` (BrowserCore): 22
tests in 5 suites passed. The cookie tests of `PageIsolationTests` and
`CookieBannerTests` (UI) ran in a pool simulator with the rest of the
day's updates; the dependency note records the result.
