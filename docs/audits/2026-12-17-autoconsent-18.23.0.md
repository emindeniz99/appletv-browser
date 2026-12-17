# Audit: autoconsent 18.22.0 to 18.23.0, 2026-12-17

Read before moving Answer Cookie Banners from `@duckduckgo/autoconsent`
18.22.0 to 18.23.0. The questions are those of the
[18.13.0 audit](2026-12-04-autoconsent-18.13.0.md): does the new code reach
the network, run strings as code, store or send anything; does anything now
click "accept" or a button that only acknowledges a notice; and does the
local change still keep every style element out of the page. The
dependency note of the day
([late section](../research/2026-12-08-dependencies.md#2026-12-17-late-updates-taken))
lists it with the other updates.

| What | Revision | Read | Verdict |
| --- | --- | --- | --- |
| `dist/autoconsent.playwright.js` | 18.23.0 | the whole diff from 18.22.0 (2 lines added) | Pass |
| `lib/heuristic-patterns.ts`, `lib/heuristic-literals.ts` | 18.23.0 | the whole diff (the same 2 lines) | Pass |
| `rules/compact-rules.json` | 18.23.0 | compared with 18.22.0 by script (1 rule added, none removed or changed); every generic prehide selector parsed in WebKit | Pass |

## The version

18.23.0, published 2026-12-11 13:41:40 UTC. The owner chose a six-day wait
for this round, which it passed on 2026-12-17 at 13:41 UTC; the usual
seven days end on 2026-12-18 at 13:41 UTC. The 19.x line (from
2026-12-14) is a major version and stays out.

- The tarball matched the registry's `dist.integrity`, recomputed with
  `openssl dgst -sha512`:
  `sha512-GtUIQG72FQ1Pv6COFvrNOFIUXglkwRwdj+VSpsQj3rlN3PGqqkE6Otf9A4OT41s7dDDr/VqzCpLDIGBslQxthQ==`.
- SHA-256 as published: `autoconsent.playwright.js`
  `fb17c323efca156d83d6542b5711e14f86b1ca41463d850a1df2de1a36e28e52`,
  `compact-rules.json`
  `9c3599f97773c326ce57537190abd7de17895a6cda084bae62cbfba6b3eec7a0`. The
  licence (MPL-2.0) is byte for byte the same; the package still has no
  dependencies and no install scripts.
- **Not done: the bundle rebuilt from its sources.** This Mac still has no
  esbuild, and the rule is to install nothing from the package. The bundle
  diff is the two lines the source diff adds, and nothing else.

## What changed in the code

One heuristic pattern: "cookies and similar tools" now counts as cookie
notice text (`/\bcookies and similar tools\b/gi` in the bundle's pattern
list, and the same words in its literal list). It is a plain phrase with
word boundaries, so it cannot backtrack. It only helps the heuristic find
a notice; what the heuristic clicks is unchanged, and in our "reject" mode
it still clicks only a button it reads as a rejection.

No snippet was added or removed (102), and nothing touches the six places
of the local change, so it applied again as a patch with no fuzz.

## The rules

1,877 rules become 1,878. One frame rule is added, for a sports site's
video-privacy consent page in a frame: it detects the banner by its
secondary button, and its opt-out clicks that secondary button while its
opt-in clicks the primary one. It hides nothing, has no prehide selector
and calls no snippet. The changelog also names a crawl update for a game
site; it changed that site's test file only, not a rule.

- The compact set says what `rules/rules.json` says (`rules.py`).
- No new rule answers a notice with its only button, so
  `CookieBannerNotices.swift` keeps the same 229 names (77 generic); only
  its version and the rule file's SHA-256 change.
- The generic rules did not change. WebKit parses all 920 of their
  prehide selectors (`prehide-selectors.swift`), and the probe element is
  hidden under `:is()`.

## What ran

`rules.py` and `prehide-selectors.swift` as above; `autoconsent_notices.py`
over the new package; `test:only -- CookieBanner` after the move (22
tests in five suites, `CookieBannerMessageTests`, `CookieBannerRulesTests`
and `CookieBannerNoticesTests` among them), all passed. No UI test and no
Apple TV step.
