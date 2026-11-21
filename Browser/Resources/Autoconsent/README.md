# DuckDuckGo autoconsent (vendored)

Two files the app uses to answer cookie banners, copied from the npm
registry's tarball of
[`@duckduckgo/autoconsent`](https://github.com/duckduckgo/autoconsent)
17.2.0 (MPL-2.0; the licence sits next to them), with one local change to
`autoconsent.playwright.js` (below). Do not reformat them: their checksums
are how a copy is checked against the registry.

Tarball `dist.integrity` (matched the registry):
`sha512-16K0g9pLMIyMkK+vkzSlZROAtD6SgelRd7ZI6wo7y0PaKDM11F3DmOogDvXESHKAm9/z9gTizDXXgTazxZU0pw==`

| File | From the package | SHA-256 |
| --- | --- | --- |
| `autoconsent.playwright.js` | `dist/autoconsent.playwright.js` | `ed4c4d7af2447c8aae96b7f338ebc267ffdedd1179b09029baf91e49c4537b85` as published, `da2821835b465311b23748a7be9a0a63256e5f57423c29d089ea56df786fc6b2` with the local change |
| `compact-rules.json` | `rules/compact-rules.json` | `ac79a3bbc0cca912533fb16757f4927d3acc503da1409c0fd70b1d700032aa9f` |
| `LICENSE` | `LICENSE` | `fab3dd6bdab226f1c08630b1dd917e11fcb4ec5e1e020e2c16f83a0a13863e85` |

## Local change

One, in `DomActions.prehide` and `DomActions.undoPrehide` (10 lines). As
published, `prehide` puts `style#autoconsent-prehide` in the page to hide a
consent pop-up until it is answered, and `undoPrehide` removes it; a page
that watches its DOM or `document.styleSheets` then learns that Answer
Cookie Banners is on
([`cookie-answerer-prehide-visible`](../../../docs/bugs/2026-11-21-cookie-answerer-prehide-visible.md)).
Here `prehide` sends the same rule to the app instead, as
`{type: "wbPrehide", css: "<selector> { <getHidingStyle("opacity")> } "}`,
and `undoPrehide` sends `{type: "wbUndoPrehide"}`. The app hides with a
WebKit user style sheet the page cannot see (`CookieBannerPrehide`,
[`engine.md`](../../../docs/engine.md#cookie-banners)). Nothing else in the
file changed: `git diff` against the published file shows those two
methods only. `CookieBannerMessageTests` fails when the change is missing.

- `autoconsent.playwright.js` is the build that waits for a sender on
  `window.autoconsentSendMessage` and asks for its rules and settings with an
  `init` message. The app injects it in WebKit's client world, after its own
  sender (`CookieBanners.script`).
- `compact-rules.json` is the rule set in its indexed compact form. The app
  picks a frame's rules from it as autoconsent's `filterCompactRules` does
  (`CookieBannerRules` in BrowserCore).
- What was read before it came in: the bundle has no `fetch`,
  `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `eval`, `new Function`, script
  elements or URLs. It reads `document.cookie` (in its `cookieContains` step,
  two consent managers' self-tests and some snippets) and `localStorage` (in
  snippets) to test whether a choice was stored, and writes neither. The 93 snippets (`EVAL_*`), which the app runs in the page's world when
  a rule asks, call the consent manager's own JavaScript API (Didomi,
  Sourcepoint, Usercentrics and others) or read its cookie; none is async and
  none makes a request itself. What the consent manager then sends is the
  same as a click on its Reject button.
- Rule steps click, wait for, hide and check elements. Heuristic detection
  runs in "reject" mode: on a pop-up no rule knows, it clicks only a button it
  reads as a rejection, never "accept" (the library's `tier1` and `tier2` modes
  would).

These notes and the licence are left out of the app bundle (membership
exceptions in the project).

To update, from a scratch folder on the external disk:

```bash
npm view @duckduckgo/autoconsent@<version> dist.tarball dist.integrity
curl -sSfO <tarball>
echo "sha512-$(openssl dgst -sha512 -binary <file>.tgz | base64)"   # must equal dist.integrity
tar -xzf <file>.tgz
```

then read the new bundle and snippets for network calls and `eval` as above,
copy `package/dist/autoconsent.playwright.js`, `package/rules/compact-rules.json`
and `package/LICENSE` here, make the local change again in the new
`DomActions.prehide` and `undoPrehide` (and check that nothing else in the
new bundle adds `autoconsent-prehide` to the page), run the BrowserCore
tests (`CookieBannerRulesTests` reads this rule set,
`CookieBannerMessageTests` this bundle), and update this table and
`docs/SOURCES.md`.
