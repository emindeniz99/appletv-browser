# DuckDuckGo autoconsent (vendored)

Two files the app uses to answer cookie banners, copied from the npm
registry's tarball of
[`@duckduckgo/autoconsent`](https://github.com/duckduckgo/autoconsent)
19.6.0 (published 2026-12-23; MPL-2.0, the licence sits next to them),
with one local change to `autoconsent.playwright.js` (below). Do not
reformat them: their checksums are how a copy is checked against the
registry. What was read before it came in:
[`docs/audits/2026-12-04-autoconsent-18.13.0.md`](../../../docs/audits/2026-12-04-autoconsent-18.13.0.md),
then the diffs to 18.15.0
([`docs/audits/2026-12-08-autoconsent-18.15.0.md`](../../../docs/audits/2026-12-08-autoconsent-18.15.0.md))
to 18.19.0
([`docs/audits/2026-12-13-autoconsent-18.19.0.md`](../../../docs/audits/2026-12-13-autoconsent-18.19.0.md)),
to 18.22.0
([`docs/audits/2026-12-16-autoconsent-18.22.0.md`](../../../docs/audits/2026-12-16-autoconsent-18.22.0.md))
to 18.23.0
([`docs/audits/2026-12-17-autoconsent-18.23.0.md`](../../../docs/audits/2026-12-17-autoconsent-18.23.0.md))
to 19.1.0
([`docs/audits/2026-12-22-autoconsent-19.1.0.md`](../../../docs/audits/2026-12-22-autoconsent-19.1.0.md))
and to 19.6.0
([`docs/audits/2027-01-01-autoconsent-19.6.0.md`](../../../docs/audits/2027-01-01-autoconsent-19.6.0.md)).

Tarball `dist.integrity` (matched the registry):
`sha512-ekdHBORxcy5V8/9V0LklIjlESlMNgDzowkuEvBaMuINwJ+MpjMgdMUiu/8PJVKv8VaB41O7TskCP2169qAbxZQ==`

| File | From the package | SHA-256 |
| --- | --- | --- |
| `autoconsent.playwright.js` | `dist/autoconsent.playwright.js` | `9d2bda16f86c521945cda76f7725314aa65bf9b027677e871021a6dc522bf987` as published, `d610970ee505dbafb66297b6b0522c358818fbbbb3d647121b988a7d231b9d01` with the local change |
| `compact-rules.json` | `rules/compact-rules.json` | `9b5f3005342c05f7abc42ffd4ccf6a793c2d78154dad30f344893c7fe0e42e08` |
| `LICENSE` | `LICENSE` | `fab3dd6bdab226f1c08630b1dd917e11fcb4ec5e1e020e2c16f83a0a13863e85` |

## Local change

One, which takes the bundle's two style elements out of the page. As
published, autoconsent hides in elements of the page: `prehide` puts
`style#autoconsent-prehide` in it to hide a consent pop-up until it is
answered and `undoPrehide` removes it, and a cosmetic rule's `hide` and
`stylesheet` steps fill `style#autoconsent-css-rules`, which stays. A page
that watches its DOM or `document.styleSheets` then learns that Answer
Cookie Banners is on, and from the second element which consent manager
matched
([`cookie-answerer-prehide-visible`](../../../docs/bugs/2026-11-21-cookie-answerer-prehide-visible.md)).
Here each sends its rule to the app instead, and the app hides with WebKit
user style sheets the page cannot see (`CookieBannerSheets`,
[`engine.md`](../../../docs/engine.md#cookie-banners)):

| Where | As published | Here |
| --- | --- | --- |
| `DomActions.prehide` | the rule into `style#autoconsent-prehide` | `{type: "wbPrehide", css: ":is(<selector>) { <getHidingStyle("opacity")> } "}` |
| `DomActions.undoPrehide` | removes that element | `{type: "wbUndoPrehide"}` |
| `DomActions.hide` | the rule into `style#autoconsent-css-rules` | `{type: "wbHide", css: ":is(<selector>) { <getHidingStyle(method)> } "}` |
| `DomActions.stylesheet` | the rule into that element, once per `stylesheetId` | `{type: "wbStylesheet", css, key: stylesheetId}` (the app keeps it once per key) |
| `TrustArcTop.optOut` | `hideElements(getStyleElement(), …)`, and removes the element 10 s later | `this.hide(…)`, and `{type: "wbUnhideAll"}` 10 s later |
| `Evidon.optOut` | `hideElements(getStyleElement(), …)` | `this.hide(…)` |

The `:is()` around the selector is part of the change. The prehide is one
rule for the selectors of every rule that applies, joined with commas, and
one selector WebKit cannot parse drops a plain selector list whole: in
18.13.0 the generic `t-cookie-bar` rule's `:has()` inside a `:has()` left
no prehide on any page. `:is()` takes a forgiving list, so such a selector
drops only itself
([audit](../../../docs/audits/2026-12-04-autoconsent-18.13.0.md)). In
19.6.0 WebKit parses all 1,032 generic prehide selectors.

`getStyleElement`, `hideElements` and `appendStylesheetRule` stay in the
file, unused. Nothing else changed: `git diff` against the published file
shows those six places only. `CookieBannerMessageTests` fails when a change
is missing or anything else calls `getStyleElement`.

- `autoconsent.playwright.js` is the build that waits for a sender on
  `window.autoconsentSendMessage` and asks for its rules and settings with an
  `init` message. The app injects it in WebKit's client world, after its own
  sender (`CookieBanners.script`).
- `compact-rules.json` is the rule set in its indexed compact form. The app
  picks a frame's rules from it as autoconsent's `filterCompactRules` does
  (`CookieBannerRules` in BrowserCore).
- What the bundle does (read for 17.2.0 and again, as a diff, for 18.13.0,
  18.15.0, 18.19.0, 18.22.0, 18.23.0, 19.1.0 and 19.6.0):
  it has no `fetch`, `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `eval`,
  `new Function`, script elements or URLs. It reads `document.cookie` (in
  its `cookieContains` step, two consent managers' self-tests and some
  snippets) and `localStorage` (in snippets) to test whether a choice was
  stored, and writes neither. The 113 snippets (`EVAL_*`), which the app runs
  in the page's world when a rule asks, call the consent manager's own
  JavaScript API (Didomi, Sourcepoint, Usercentrics and others), read its
  cookie, or press its button with a synthetic mouse event; one posts a
  message to its own frame for a consent page that saves on it, one
  (since 18.19.0) leaves a `MutationObserver` on `body` that calls its
  consent manager's hide method, and one (since 18.22.0) removes `inert`
  from the children of `body` after its rule closes a dialog. None is async and none makes a request
  itself. What the consent manager then
  sends is the same as a click on its Reject button.
- Rule steps click, wait for, hide and check elements. Heuristic detection
  runs in "reject" mode: on a pop-up no rule knows, it clicks only a button it
  reads as a rejection, never "accept" (the library's `tier1` and `tier2` modes
  would).
- Some rules answer a notice that offers no choice with its only button
  (close, OK, sometimes labelled accept): what their opt-out clicks, their
  opt-in clicks too. 86 rules in 17.2.0, 168 in 18.13.0 (54 generic), 192
  in 18.15.0 (65 generic), 229 in 18.19.0 (76 generic), 229 in 18.22.0
  and in 18.23.0 (77 generic), 246 in 19.1.0 (84 generic), 278 in
  19.6.0 (99 generic).
  Answer Cookie Banners' Reject, the default, disables them through the
  `disabledCmps` of the `init` answer; Reject or Dismiss runs them. Their
  names are in `Packages/BrowserCore/Sources/BrowserCore/CookieBannerNotices.swift`,
  written by `scripts/vendor/autoconsent_notices.py` from `rules/rules.json`,
  which the app does not ship
  ([`engine.md`](../../../docs/engine.md#cookie-banners)).

These notes and the licence are left out of the app bundle (membership
exceptions in the project).

To update, from a scratch folder on the external disk:

```bash
npm view @duckduckgo/autoconsent@<version> dist.tarball dist.integrity
curl -sSfO <tarball>
echo "sha512-$(openssl dgst -sha512 -binary <file>.tgz | base64)"   # must equal dist.integrity
tar -xzf <file>.tgz
```

then read the diff of the bundle and the snippets for network calls and
`eval` as above, and rebuild the bundle from the package's own sources with
an esbuild you already have (none from the package, no install scripts):
`esbuild --bundle --format=iife --target=es2021 package/playwright/content.ts`
must give `dist/autoconsent.playwright.js` but for its source-path comments.
Compare the rule sets with
`python3 -I docs/audits/2026-12-04-autoconsent-18.13.0/rules.py <old>/package <new>/package`
(the compact set must say what `rules/rules.json` says; it lists the frame
rules that hide and the rules that answer a notice with its only button),
and parse the generic rules' prehide selectors in WebKit with
`swift docs/audits/2026-12-04-autoconsent-18.13.0/prehide-selectors.swift <new>/package/rules/compact-rules.json`
(a selector it lists is one `:is()` now drops; report it upstream). Then copy `package/dist/autoconsent.playwright.js`,
`package/rules/compact-rules.json` and `package/LICENSE` here, make the
local change again in the places the table names (and check that nothing
else in the new bundle calls `getStyleElement` or adds a style element to
the page), write the notice rules' names with
`python3 -I scripts/vendor/autoconsent_notices.py <new>/package` (it refuses
a package whose compact set is not the one copied here, and
`CookieBannerNoticesTests` fails until it has run), read the names it adds,
run the BrowserCore tests (`CookieBannerRulesTests` reads this
rule set, `CookieBannerMessageTests` this bundle) and the four cookie tests
of `PageIsolationTests` and `CookieBannerTests`, write the audit to `docs/audits/`, and update this
table and `docs/SOURCES.md`.
