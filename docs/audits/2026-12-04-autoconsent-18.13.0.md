# Audit: autoconsent 17.2.0 to 18.13.0, 2026-12-04

Read before moving Answer Cookie Banners to DuckDuckGo's autoconsent 18.x.
The app ships two files of the npm package `@duckduckgo/autoconsent`:
`dist/autoconsent.playwright.js` (the content script, with the local change
in [its README](../../Browser/Resources/Autoconsent/README.md)) and
`rules/compact-rules.json`. The questions: does the new code reach the
network, run strings as code, store or send anything; does anything now
click "accept" or a button that only acknowledges a notice, which the app
never does on its own; and does the local change still keep every style
element out of the page.

| What | Revision | Licence | Read | Verdict |
| --- | --- | --- | --- | --- |
| `dist/autoconsent.playwright.js` | 18.13.0 | MPL-2.0 | the whole diff from 17.2.0 (+1,050 −208 lines), in its TypeScript sources (`lib/`, 16 files, +509 −183, and the four new heuristic files, 721 lines) | Pass |
| `rules/compact-rules.json` | 18.13.0 | MPL-2.0 | decoded and compared rule by rule with 17.2.0: 614 added, 363 removed, 75 changed; every opt-out step and eval snippet checked by script, the suspicious ones by hand; every prehide and hide selector parsed in WebKit | Pass after a second local change (finding 1); one finding for the owner (finding 2) |
| The 17.2.0 to 18.13.0 changelog, GitHub's security advisories | | | all of it; no advisory exists | Pass |

## The version

18.13.0, published 2026-11-27 00:15 UTC, the newest release at least seven
days old on 2026-12-04 (18.14.0 came out on 2026-11-28; 18.18.0 today).

- The tarball (`npm pack`, which runs nothing) matched the registry's
  `dist.integrity`, recomputed with `openssl dgst -sha512`:
  `sha512-G0WYiB7OYB5nMZgJTM3X7sm1NuE4nzxr86ELkYyoKtugvdfS80LxkVE/9YQvVXvFSwld2AhWdtt7ZWiGvSu1qg==`.
  The registry carries an SLSA provenance attestation for it, published by
  GitHub Actions from commit `8a60ac49`.
- **The bundle is what its sources say.** The package ships `lib/`,
  `playwright/content.ts` and `build.sh`. The bundle imports no third-party
  module, so esbuild alone builds it. An esbuild 0.28.1 already on the Mac
  (the package asks for `^0.28.0`; nothing installed from the package, no
  install script run) with `build.sh`'s flags
  (`--bundle --format=iife --target=es2021 playwright/content.ts`) gave
  `dist/autoconsent.playwright.js` byte for byte, but for the 28 comments
  that name each source file's path. The same check reproduces 17.2.0.
- **The rule set was not rebuilt**: `rules/build.ts` is the package's own
  code. Instead [`rules.py`](2026-12-04-autoconsent-18.13.0/rules.py) decodes
  the compact set and compares it with `rules/rules.json`: the same 1,606
  rules with the same steps and prehide selectors (the compact form drops
  `comment` keys). `rules.json` in turn equals the 1,608 rule files under
  `rules/autoconsent` and `rules/generated`, except four generated rules the
  build merged into two.

## What changed in the code

- **Heuristic detection** (18.0.0, 18.2.0, 18.3.0, 18.11.0): many more
  detect patterns, in more languages (Turkish and Greek new); the bare
  "accept all" and "reject all" detect patterns are gone, so a page's own
  bulk-action buttons no longer make it look like a consent pop-up. New
  "context negatives" drop a match in an age gate, a licence or terms
  agreement, or an investor-eligibility gate, whose decline button must not
  be clicked as a cookie rejection; in 17.2.0 only age gates were excluded.
  A required-literal prefilter (`heuristic-prefilter.ts`, with a generated
  table of plain strings in `heuristic-literals.ts`) skips patterns that
  cannot match. It builds regular expressions with `new RegExp` from those
  constant strings, which is not `eval`.
- **What the heuristic clicks did not change.** `AutoConsentHeuristicCMP`
  (`lib/cmps/base.ts`) is the same file: in "reject" mode only a pop-up
  classified `reject` is acted on, and only a button classified `reject` is
  clicked. Button classification still tries the reject patterns first. The
  new reject patterns read as refusals ("disallow", "do not allow", "no
  cookies", "rather not", Dutch "ik accepteer geen cookies", Greek
  "απόρριψη", Turkish "reddet" and "kabul etmiyorum", necessary-only
  wordings), read one by one. The new accept and acknowledge
  patterns matter only to the `tier1` and `tier2` modes, which the app does
  not use.
- **Consent managers in code**: Admiral scrolls its text to the end when
  its Reject all stays disabled until then; Evidon knows a newer banner and
  a reject link; TrustArc's top frame clicks the preference centre's
  "decline all" when it now opens in the page instead of a frame;
  Uniconsent reaches into the shadow root newer versions use and prefers
  its own Reject all; TikTok's rule now runs on any site that embeds its
  banner element (it clicks the first button, its decline); Conversant's
  rule is gone. Each clicks a reject, decline or save-choices control.
- **Snippets** (`lib/eval-snippets.ts`, run in the page's world when a
  rule asks): 16 added, 13 removed, 96 in all. The added ones read the
  consent manager's stored choice (`localStorage` reads, Shopify's and
  Tealium's APIs), call its opt-out (`OneTrust.RejectAll()`,
  `tC.privacy.clickBanner('optout')`, `_gdpr_confirm(false)`), dispatch a
  synthetic `mouseup` where a banner's handler ignores `click()`, or, for
  Mercado Libre's consent frame, `window.postMessage` to that frame itself
  after the rule has switched its toggles off. Two call an opt-in
  (`OneTrust.AllowAll()` for the NFL rule, `clickBanner('optin')`); no
  rule's opt-out names either, and the compact rule set has no opt-in at
  all.
- `window.autoconsentHeuristics` is new: the playwright build exposes its
  popup and button finders to other scripts of its world. The app runs the
  bundle in WebKit's client world, which the page cannot reach.

## Nothing found

No `fetch`, `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `EventSource`,
`import()`, `eval`, `new Function` or string timers; no URL in the bundle;
no `localStorage` or `sessionStorage` write and no `document.cookie` write.
The only `postMessage` is the snippet above. The rule steps use the same
vocabulary as 17.2.0 (`lib/rules.ts`, `dom-actions.ts`, `encoding.ts`,
`messages.ts`, `types.ts` and `utils.ts` are unchanged), so a rule can do
nothing it could not do before. The compact format is unchanged, so
`CookieBannerRules`' port of `filterCompactRules` still applies.

## The local change

The six places of the README's table are where they were and are patched
the same way, now with `:is()` around the hide and prehide selectors
(finding 1); TrustArc's `optOut` now also waits for the in-page preference
centre between the hide and the timed `wbUnhideAll`. `getStyleElement` is
called nowhere but its definition, so neither `style#autoconsent-prehide`
nor `style#autoconsent-css-rules` can reach the page. The only other style
element the bundle can make is `highlightNode`'s, used only with
`visualTest`, which the app never sets.

## Findings

1. **One selector took the whole prehide away (fixed here).** The prehide
   is one CSS rule: the selectors of every rule that applies, joined with
   commas (`prehideElements`, unchanged). 18.8.0 changed the generic
   `t-cookie-bar` rule's prehide selector to
   `div:has(> div:has(> a[aria-label="learn more about cookies"]) + div.t-cookie-bar)`,
   a `:has()` inside a `:has()`, which WebKit does not parse. One bad
   selector drops a selector list whole, so with 18.13.0 as published no
   banner is prehidden on any page: the sheet goes in with no rule.
   `PageIsolationTests.testThePageCannotSeeTheCookieBannerPrehide` caught
   it: the banner read opacity 1 when Reject all was pressed. The same
   happens to autoconsent's own style element, so it is an upstream bug in
   every WebKit host. [`prehide-selectors.swift`](2026-12-04-autoconsent-18.13.0/prehide-selectors.swift)
   parses the selectors in macOS's WebKit: it is the only one of the 1,267
   prehide and 234 hide selectors in the set that fails, 17.2.0 has none,
   and a sheet keeps 0 rules from the plain list and 1 from the list in
   `:is()`, which hides the elements it names. **Fixed** by wrapping the
   selector in `:is()` where the local change already builds the CSS
   (`DomActions.prehide` and `DomActions.hide`): `:is()` takes a forgiving
   list, so a selector WebKit cannot parse drops only itself, now and in
   later updates. `CookieBannerMessageTests` fails without it.
2. **Rules that answer a notice with its only button (for the owner).** A
   rule whose opt-out is its opt-in answers a notice that offers no choice:
   it clicks the close button, OK, or a button labelled accept that is the
   only one. That is acknowledging, which the app's own heuristic refuses
   to do (ntv.com.tr in [`engine.md`](../engine.md#cookie-banners)). The
   class is not new: 17.2.0 has 74 such rules (23 generic), shipped since
   the first version. 18.13.0 has 148 (49 generic), among them Bing's
   notice, Kaggle's "Got it", Blogger's and Samsung's account notices.
   `rules.py` lists them. The app can stop all of them without touching the
   vendored files: their names, taken from `rules.json` (which has the
   opt-in) at each update, in the `disabledCmps` of the `init` answer. Such
   a notice would then stay on screen unless the EasyList Cookie List hides
   it, as it does NTV's. This changes what happens on sites answered today,
   so it is the owner's call; the update does not depend on it.
   **Done 2026-12-04:** Answer Cookie Banners is now Off, Reject
   (the default) or Reject or Dismiss. Reject passes the notice rules in
   `disabledCmps`; Reject or Dismiss runs them as before.
   `scripts/vendor/autoconsent_notices.py` writes their names from
   `rules.json` into `CookieBannerNotices.swift` at each update, with a wider
   count than `rules.py`'s: 168 rules (54 generic), the 148 above and 20
   whose opt-out also waits for the notice to go or is one branch of the
   opt-in, `cookie-disclaimer-close` (finding 3) among them
   ([`2026-12-04-cookie-notice-rules.md`](../research/2026-12-04-cookie-notice-rules.md)).
3. **Rules that click a button named "accept" in their opt-out** do it
   after unticking every category, where the button saves the selection
   ("untick, then save"); 17.2.0 has the same pattern. Of the rules whose
   opt-out and opt-in share a click, the 16 new or changed ones with
   "accept", "allow" or a save button in it were read by hand: each unticks
   first, or calls the consent manager's opt-out after the click, or is a
   notice of finding 1. One is closer to accepting: the generic
   `cookie-disclaimer-close` (new) clicks a banner's close button that
   carries the same `accept-cookie` class as its accept button, so on such
   a banner closing may store an acceptance. It belongs with finding 2 and
   `disabledCmps` would stop it the same way; it is on that list now.
4. **Frame rules fell from 34 to 16**: the generated per-site frame rules
   were swept or merged into named rules. None hides (0 of 16), 5 have
   prehide selectors, as before. `CookieBannerRulesTests` asked for more
   than 20 frame rules to be sure its check is not empty; it now asks for
   more than 10.
5. **Cost per page.** Generic rules went from 493 to 734. A main frame's
   `init` answer carries them all: about 297 KB of JSON instead of 192 KB,
   and the prehide selectors from 15.6 KB to 23.2 KB, both once per page
   load. The whole set grew from 479 KB to 599 KB, read once at launch.
   Not measured on the TV.
6. **Age gates.** 17.2.0 excluded any pop-up with age wording; 18.13.0
   excludes it unless it also offers a cookie choice ("reject all", "manage
   cookies", purposes or vendors) and has no leave button. A combined age
   and cookie dialog can now be answered with its reject button; an age
   gate's own "Leave" or "I am under 18" still keeps it out.

## Tests

In a tvOS 27.2 simulator from the pool, Debug builds, 2026-12-04:

- BrowserCore `mise run test:only -- CookieBanner`: 19 tests in 4 suites
  pass. `CookieBannerRulesTests`' floor of frame rules went from 20 to 10
  (finding 4).
- `PageIsolationTests`, all 22: with the bundle as first patched (the six
  places only), 21 passed and `testThePageCannotSeeTheCookieBannerPrehide`
  failed (finding 1); with `:is()`, 22 of 22 pass, the four cookie-banner
  tests among them.
- The test server's pages, opened with `-WBOpenURL`, blocking off, on the
  branch build and on a build of the same checkout with the 17.2.0 files
  put back:

  | Page | 17.2.0 | 18.13.0 |
  | --- | --- | --- |
  | `/cookie-banner` (Accept all, Reject all; no rule knows it) | HEURISTIC-REJECT, 1 click | HEURISTIC-REJECT, 1 click; the page's beacon said `consent=reject` |
  | `/readability` (a cookie dialog with Accept all and Reject all, and a privacy notice with only OK) | HEURISTIC-REJECT, 1 click | the same (one click; the OK-only notice is not a pop-up reject mode acts on, not seen on screen) |
  | `/click-catcher?kind=banner` (the dialog under a transparent cover) | HEURISTIC-REJECT, 1 click | the same |
  | `/click-catcher?kind=dialog` ("Sign up? No thanks", no cookie wording) | nothing | nothing |
  | `/cookie-prehide` (OneTrust's rule), three runs | Onetrust rejected; hidden from the first frame, prehide in at 79 to 110 ms | the same; prehide in at 117 to 161 ms |
  | `/cookie-prehide?kind=cosmetic` (cc_banner) | hidden (the bug file's measurement, 2026-11-22) | hidden, `display: none` at 142 ms (UI test) |

  The new heuristic answered no banner the old one left, and clicked
  "accept" nowhere. The prehide came about 40 ms later, which fits the
  larger `init` answer (finding 5); in the UI test's own run, on a fresh
  install, the banner showed one frame before it.

Not done: the Apple TV (not used), real sites, the e2e (the phone remote's
settings path is not touched), and a check of the heuristic's new
languages on pages in them.
