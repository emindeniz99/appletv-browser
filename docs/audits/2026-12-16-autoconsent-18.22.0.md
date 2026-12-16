# Audit: autoconsent 18.19.0 to 18.22.0, 2026-12-16

Read before moving Answer Cookie Banners from `@duckduckgo/autoconsent`
18.19.0 to 18.22.0. The questions are those of the
[18.13.0 audit](2026-12-04-autoconsent-18.13.0.md): does the new code reach
the network, run strings as code, store or send anything; does anything now
click "accept" or a button that only acknowledges a notice; and does the
local change still keep every style element out of the page. The
dependency note of the day
([`2026-12-16` section](../research/2026-12-08-dependencies.md#2026-12-16-updates-taken))
lists it with the other updates.

| What | Revision | Read | Verdict |
| --- | --- | --- | --- |
| `dist/autoconsent.playwright.js` | 18.22.0 | the whole diff from 18.19.0 (31 lines, +24/−7) | Pass |
| `rules/compact-rules.json` | 18.22.0 | compared with 18.19.0 by script (6 rules added, 26 removed, 10 changed); every generic prehide selector parsed in WebKit | Pass |

## The version

18.22.0, published 2026-12-09 11:32 UTC, seven days old on 2026-12-16 at
11:32 UTC. 18.23.0 (2026-12-11) and the 19.x line (from 2026-12-14) do not
pass yet; 18.23.0 passes on 2026-12-18 13:41 UTC.

- The tarball matched the registry's `dist.integrity`, recomputed with
  `openssl dgst -sha512`:
  `sha512-jcXiNZJwA38VLwr374hAdWb0/93qKsCXa1trQXGyjUQ7uBZTWxmhj2DGYVlDdCpS4zuI3iBjOw1JotKBuUaVTg==`.
- SHA-256 as published: `autoconsent.playwright.js`
  `433bef865c2dae569386da614c8d05e3f62fe751a3cd659b0e6b3aef4cfd562e`,
  `compact-rules.json`
  `ec8932dba2db6f7521c3a7c5a889affc2ac6d450ea0a75115eeb5a82e05d54bf`. The
  licence (MPL-2.0) is byte for byte the same; the package still has no
  dependencies and no install scripts.
- **Not done: the bundle rebuilt from its sources.** This Mac still has no
  esbuild, and the rule is to install nothing from the package. The diff is
  small enough to read whole.

## What changed in the code

- **Page-world snippets: three added, one removed** (100 to 102). Removed:
  one rail operator's test, which called its tag manager's API.
  Added:
  - `EVAL_CLARIP_TEST` reads the Clarip consent manager's own cookie
    through its `getCookie` method and compares it with its "always
    active" (necessary only) value.
  - `EVAL_CLARIP_OPT_OUT` calls that manager's own
    `saveCookiePreferences("banner", <always active value>)`, which its
    comment says is what its dismiss, deny and GPC handlers do. It
    records the necessary-only choice through the manager's code, as
    pressing its Reject button would. It returns false when the manager
    or the value is missing.
  - `EVAL_WBD_LTP_REMOVE_INERT` removes the `inert` attribute from every
    child of `body` that has one, after a rule closes a dialog that left
    the page inert. It changes the page's DOM, as the existing
    `EVAL_WBD_LTP_CLOSE` does, and makes no request.
- **Detection patterns.** "non-essentials" now counts in the English
  reject pattern and the popup text pattern; "rejeito" and "recuso" in the
  Brazilian Portuguese reject patterns; a new popup pattern
  `\bi use cookies to\b`; "user agreement" joins the terms-without-consent
  exclusion. All are bounded or plain alternations.
- **TikTok's consent manager** waits up to one second for its banner
  element before `detectPopup` looks into its shadow root.

Still no `fetch`, `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `eval`,
`new Function`, script element or URL in the bundle. Nothing in the diff
touches `prehide`, `undoPrehide`, `hide`, `stylesheet`, TrustArcTop or
Evidon, and no new code creates a style element (the only other
`createElement("style")` is the debug highlighter, unchanged and unused by
the app).

## The rules

[`rules.py`](2026-12-04-autoconsent-18.13.0/rules.py): 1,877 rules, the
compact set equal to `rules/rules.json`; 912 generic and 16 frame rules,
none of the frame rules hides. Six rules added (Clarip, a HubSpot GPC
rule, a jQuery cookie plug-in, a flip-book host, two single sites), 26
removed (mostly site rules generated for single sites, and the rail
operator's). Opt-out eval snippets go from 29 to 31 (`EVAL_CLARIP_OPT_OUT`,
`EVAL_WBD_LTP_REMOVE_INERT`). Rules whose opt-out clicks what their opt-in
clicks: 189, one of them new (a ticketing platform's close button).
`scripts/vendor/autoconsent_notices.py` counts 229 (77 generic): one added,
one removed. Reject, the default, disables all of them.

[`prehide-selectors.swift`](2026-12-04-autoconsent-18.13.0/prehide-selectors.swift):
WebKit parses all 920 generic prehide selectors (915 in 18.19.0).

The format is unchanged: `v: 1`, eleven fields per rule, the same index
keys, so `CookieBannerRules` needs nothing new.

## The local change

Made again with the diff of the 18.19.0 copy against its published file;
its four hunks applied to the same places in 18.22.0 with no offset
complaints. SHA-256 with the change:
`2b5970cf391a12d3b5cb4979eb239e64bf3c917c441c31322bf87709b19b2b20`.
`getStyleElement` keeps only its definition.

## Tests

`CookieBanner` in BrowserCore (`CookieBannerRulesTests`,
`CookieBannerNoticesTests`, `CookieBannerMessageTests`,
`CookieBannerSheetsTests`); the dependency note records the result with
the rest of the day's updates.
