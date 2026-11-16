# A page could write the rule Hide an Element keeps

Status: fixed (5b69e46e, 19ac36e1)

Found on 2026-11-16 by reading the code against uBlock Origin's advisory
[GHSA-cmqw-9r2w-6wv2](https://github.com/gorhill/uBlock/security/advisories/GHSA-cmqw-9r2w-6wv2),
where a page got a second filter into the line the extension's element
picker wrote. Reproduced by `SiteStyleRulesTests` and with the test
server's `/picker-attack` (docs/test-pages.md, row 12c).

Seen, three ways in:

- **The tag went into the selector as written.** The picker escaped an
  element's id and classes with `CSS.escape` and not its tag. The HTML
  parser takes any character in a tag name up to a space, `/` or `>`, so
  `<x,*>` is an element, and pointing at it gave the selector `x,*`. Kept
  as a rule, that hid everything on the site and its subdomains until Show
  Hidden Elements Again.
- **The app accepted any answer without `{` or `}`.** `SiteStyleRules.add`
  refused only the two braces. A selector with a line break, a comma or
  `@import url(…);` at its start passed, and the newest rule is the first
  line of the site's style sheet, where `@import` is allowed. The picker's
  own script never wrote such text, but the next point made that the
  page's choice.
- **The picker could run in the page's world.** `evaluateIsolated(_:)`
  falls back to the page's own world in a WebKit without content worlds.
  There a page that had set `window.__wbPicker` before the picker started
  would have answered for it, with any selector and any label.

Two smaller ones beside them: a form control named `id`, `tagName`,
`classList`, `parentElement` or `children` replaces that property on its
form, so the picker threw on such a form and could not select it, and the
label in the question, the page's text, had no limit on its length or
lines.

A hidden element was never a line of My Filters, so none of this could
make a scriptlet or a network rule: the worst was CSS of the page's
choosing on its own site and subdomains.

Cause: the picker's answer was trusted as a selector because the picker
wrote it, while the page writes every name in it.

Fix: the tag is escaped like the id and classes, and all of them are read
through `Element.prototype`. `ElementPicker.isSelector` checks the answer
in the app: one line, at most six parts joined by ` > `, each `#id` or
`tag.class:nth-of-type(n)`; a comma, brace, `@`, `;`, quote, bracket, line
break of any kind or invisible format character refuses it. The check
runs on the answer (`Selection(json:)`), when a rule is kept
(`SiteStyleRules.add`) and when the style sheet is made
(`styleSheetRules`), so a rule from a backup or kept earlier is left out
unless it passes. The picker's scripts run through
`BrowserTab.evaluatePicker`, the main frame's client world or nothing, and
the picker does not start without that world. The label is cut to one line
of 100 characters.

Seen in the simulator afterwards, on `/picker-attack`: the id with a line
break was kept as `#ad\a 127\.0\.0\.1\#\#\+js\(alert\)`, one line; the
element named `x,*,html` as `x\,\*\,html`; the page's forged picker state,
`CSS.escape` and messages were never read (`forged=0 msg=0`). The form
still could not be pointed at, because the shared hit test
(`PageFunctions.deepElement`) read `tagName` too, and a class with U+2028
made the app refuse the answer; the second commit fixes both.
