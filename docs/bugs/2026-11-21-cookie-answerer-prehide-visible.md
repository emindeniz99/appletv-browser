# A page can tell that Answer Cookie Banners is on

Status: open

Found on 2026-11-21 by the agent fixing
[`find-on-page-shows-query`](2026-11-16-find-on-page-shows-query.md): its
`/find-watch` page saw a style element appear and go that had nothing to do
with Find, so its test turns `answerCookieBanners` off.

Seen: the bundled autoconsent
(`Browser/Resources/Autoconsent/autoconsent.playwright.js`, `getStyleElement`)
adds `style#autoconsent-prehide` to the page at load, to hide a banner
before it is answered, and removes it again about a minute later. The
element is in the page's DOM, so a page that watches its DOM learns that
the setting is on. It links no visits; it adds one fact to what a
fingerprinting script knows.

A fix to compare: give the prehide rules to WebKit as a user style sheet
for the page's site (`_WKUserStyleSheet`, as the site rules and Dark Pages
already are) instead of a `style` element, which means patching how the
vendored script inserts and removes them.

From the fix of
[`page-sees-advanced-css`](2026-11-16-page-sees-advanced-css.md)
(2026-11-21): `BrowserWebView.applyStyleSheets` would carry such a sheet as
one more source, but `AdvancedStyleSheets` does not fit it. The prehide
lasts one document and autoconsent decides inside the page when it starts
and ends, so it needs a source of its own, a message from the client-world
script when autoconsent adds and removes it, and the patch to the vendored
script.
