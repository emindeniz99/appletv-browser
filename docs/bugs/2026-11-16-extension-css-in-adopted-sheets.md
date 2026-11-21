# A page can read and drop the CSS an extension inserts

Status: fixed (36f6112a)

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM (docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen in the code: an extension's `tabs.insertCSS` and
`scripting.insertCSS` adopt a constructed style sheet from the
extension's content world (`ExtensionScripting.styleScript`), and its
content scripts' `css` files go in as `style` elements
(`ExtensionRuntime`). `adoptedStyleSheets` is one list per document:
measured on the Mac's WebKit on 2026-11-16, a sheet adopted from the
client world was in the page world's `document.adoptedStyleSheets`, its
`cssRules` readable, and `document.adoptedStyleSheets = []` from the page
showed the element it hid again.

What a site learns: the CSS of the user's extensions on it, so which
extensions are installed. What it can do: undo it.

In Safari and Chrome, `insertCSS` is a user or extension style sheet the
page cannot reach. The same WebKit user style sheets the site rules now
use (`PageStyleSheet`; `cssOrigin` maps to the level) would do that here,
with `removeCSS` removing one sheet; WebKit has no call to remove one
user style sheet, so the web view would put back the rest, as
`BrowserWebView.applyStyleSheets` does. Not fixed with the site rules:
the extension runtime keeps the sheets per frame and per extension, and
its tests drive the scripts.

The blocker comparison
([`research/2026-11-21-ready-made-blockers.md`](../research/2026-11-21-ready-made-blockers.md#what-to-take),
2026-11-21) picks the same fix: `insertCSS` as user style sheets, like the
advanced rules' CSS
([`page-sees-advanced-css`](2026-11-16-page-sees-advanced-css.md)). It
found that uBlock Origin Lite, the comparison's runner-up, has exactly this
bug in our extension host, and the fix would hide its CSS from the page as
Safari does.

One claim above is wrong: WebKit does remove one user style sheet,
`-[WKUserContentController _removeUserStyleSheet:]`, present in the tvOS
27.2 simulator and in WebKit since iOS 10 (measured 2026-11-21, below).

## Reproduced

`ExtensionStyleTests.testThePageCannotReadOrDropAnExtensionsCSS`
(BrowserUITests), with the test server's WB Styles Extension and
`/ext-styles?undo=1&next=1` (docs/test-pages.md, row 23d), in the tvOS
27.2 simulator on 2026-11-21. On main (`62007e08`, with the test from
`5dfb116c`) it failed: the `insertCSS` for frame 1 alone styled that
frame, and the page's reports (from the test server's log) said:

- before the undo, `leak=11` (rules naming `.wbstyles` the page read in
  its and its frame's sheets) and `adopted=5` (five adopted sheets);
- after removing its style elements and emptying `adoptedStyleSheets`,
  every box had lost the extension's colour: the inserted CSS, the
  content scripts' CSS and the CSS for every frame were gone, and
  `#inserted-user` took the page's own `color: red !important`.

With the fix (`36f6112a`, merged with main at `76ad9323`) it passes:
`leak=0` and `adopted=0` in every report, the same colours after the
undo, frame 1 refused and unstyled, none of the inserted CSS on the next
document, all of it again on the page restored from the back-forward
cache (`persisted=yes`), and none of the extension's CSS in a private tab.

## How Safari and Chrome do it

Read in their source on 2026-11-21
([`research/2026-11-21-insertcss-in-safari-and-chrome.md`](../research/2026-11-21-insertcss-in-safari-and-chrome.md)):

- **Safari** (WebKit's own extension support) makes each `insertCSS` an
  `API::UserStyleSheet` bound to the tab's page, the same `_WKUserStyleSheet`
  with `forWKWebView:`, in the extension's world, at the author level unless
  `origin` says `USER`. It goes into the documents the tab shows and no
  later one. Every main-frame commit in the tab removes the tab's inserted
  sheets. `frameIds` puts the CSS into the top frame, whatever frame it
  names (a FIXME for WebKit bug 262491, open since 2023), and `documentIds`
  into every frame. `removeCSS` matches the CSS text and the frames only, and
  WebKit takes a sheet out of a document by its address, which is empty for
  every `css` sheet, so it can take out another one. A content script's
  `css` is a user style sheet with the entry's patterns as WebKit's, its
  globs ignored.
- **Chrome** inserts into one document's style engine
  (`WebDocument::InsertStyleSheet`), at the author level by default. The
  CSS ends with that document; a page restored from the back-forward cache
  is the same document and keeps it. `removeCSS` removes the last sheet
  with the same key (the extension and the code or file) and origin.
  `allFrames` takes the frames present at the call and skips those the
  extension may not reach; `frameIds` names exactly those frames.

## The ways compared

Measured on 2026-11-21 in the tvOS 27.2 simulator with a probe app that
loads WebKit as the browser does
([`research/2026-11-21-extension-css-probe`](../research/2026-11-21-extension-css-probe/):
`Probe.swift`, `server.py`, `results.log`), and the chosen way again by
`ExtensionStyleTests`. "Bound" is a `_WKUserStyleSheet` made with
`forWKWebView:` (the tab's web view); "patterned" one made without it, with
match patterns.

| Way | The page reads it | The page drops it | Lifetime | Frames | Takes out one sheet |
|---|---|---|---|---|---|
| A constructed sheet in `adoptedStyleSheets` from the extension's world (before) | yes | yes: `adoptedStyleSheets = []` | the document | any one frame | yes |
| A `style` element (content scripts' CSS, before) | yes | yes: remove it | the document | per frame, by the entry's own matcher | yes |
| Brave's adopted sheet, put back every second | yes | for up to a second | the document | any | yes |
| Bound user style sheet | no (not in `styleSheets`, `adoptedStyleSheets` or the DOM) | no | the documents open at the call (a frame added later, a reload or the next page got nothing) | the top frame, or every frame, whatever its host: it ignores match patterns (a frame of another host got it) | yes, with `_removeUserStyleSheet:`. `_removeAllUserStyleSheets` drops it from WebKit's list but leaves it in the documents, where nothing can take it out again |
| Patterned user style sheet | no | no | every document its patterns match, now and later, until removed | the top frame or every frame, by WebKit's patterns: path without the query (`/top` took `/top?skip=1`, an exclusion `/top?skip=1*` excluded nothing), no `<all_urls>`, no port | yes |
| `WKContentRuleList`, `css-display-none` | no | no | from the next load | every frame, by `if-domain` | a list per change |

The back-forward cache with bound sheets (the probe's steps 8, 9, 11, 12):
a page restored from the cache kept its sheet. With the sheet removed when
the next page committed, as Safari does, a page of the same site came back
with it and a page of another site came back without it: the removal
reached that page in its own process. That is what wBlock works around in
Safari by inserting again on `pageshow` (its marker `--wblock-frame-styles`).

## Chosen: bound sheets for insertCSS, patterned ones for content scripts

`ExtensionStyleSheets` (BrowserCore), `ExtensionStyles` (the app),
`BrowserWebView.insertDocumentStyleSheet`:

- **`insertCSS`** is one bound sheet per call (per file with `files`), at
  the level `origin` or MV2's `cssOrigin` names, author by default. It has
  Chrome's lifetime by itself: WebKit puts it into the documents open at the
  call and into no later one. Each sheet gets an address of its own, so
  WebKit takes out exactly that one.
- **`removeCSS`** takes out the last sheet the same extension inserted
  with the same key (the CSS text, or the file), origin and frames, with
  `_removeUserStyleSheet:`, and nothing else (`InsertedStyleSheets`). It
  needs no access to the page, as in Safari.
- **A new document** in the tab takes the tab's inserted sheets out, as
  Safari does; Back and Forward then behave as in Safari (above). A call
  that waited while the tab committed fails rather than styling the new
  page.
- **`applyStyleSheets`** takes out its own sheets one by one, where it
  took out all of them before: `_removeAllUserStyleSheets` would have left
  every inserted sheet in the page for good, and taken it out of reach of
  `removeCSS`.
- **Content scripts' `css`** is one patterned sheet per file, at the
  author level, with WebKit's patterns for the entry's `matches` and
  `exclude_matches` (`<all_urls>` becomes `*://*/*`), held by every web view
  where the extension runs, as the site rules are. Where WebKit's patterns
  would match more than the entry's (below), the entry's CSS is a bound
  sheet for the top frame, added when its document commits if the entry's
  own matcher takes the address.

Runner-up: **patterned sheets for `insertCSS` too**, with the page's
address as the pattern and the sheet removed at each commit. One kind of
sheet for everything, in `applyStyleSheets`' list with the site rules. It
loses on what Chrome and Safari do: a patterned sheet follows the address,
not the document, so a reload or the next page at the same path (WebKit
ignores the query) would get the old document's CSS until the removal
arrives, a frame added later would get it, and a page in the back-forward
cache does not restyle when a patterned sheet is removed (WebKit restyles
only the documents in the frame tree; read in its source, not measured), so
what a restored page shows would depend on what changed while it was away. Bound sheets are what WebKit made
for this, and what Safari uses.

## The targets

| Target | A user style sheet can say it | What the browser does |
|---|---|---|
| A tab | yes: each tab's web view has a controller of its own | the tab named, or the active one; a private tab only for an extension on in private tabs |
| The top frame (no target, `frameIds: [0]`, the top document's id) | yes: bound, top frame only | as asked |
| `allFrames` | yes for an extension that reaches every site: bound, every frame open at the call | as asked; a frame added later gets nothing, as in Chrome |
| `allFrames` from an extension that reaches only some sites | no: a bound sheet for every frame ignores patterns, so it would reach frames of hosts the extension may not reach | the top frame only, logged once per extension and launch |
| `frameIds` or `documentIds` naming a subframe | no: no sheet goes into one subframe alone | the call fails with "Cannot insert CSS into frame N: this browser puts an extension's CSS only into a tab's top frame or all its frames." and inserts nothing, rather than styling the top frame (Safari) or every frame |
| A content script's `matches`, `exclude_matches`, `all_frames` | yes when every pattern ends in `*` with no query and no port, and every exclusion has a `*` only at its end: WebKit then matches no document the entry leaves out | a patterned sheet, every frame with `all_frames` |
| Any other pattern, a port, a query, `include_globs`, `exclude_globs` | no: WebKit matches the path without the query, refuses a port, has no globs | the top frame at commit, by the entry's own matcher; frames do not get it (logged once). The test server's sample extension is one (`exclude_matches` with a query): its frame's box is no longer styled |

## The rest

- **Private tabs and the extensions' switches:** an extension off in
  private tabs reaches no private tab with `insertCSS`, and private web
  views hold only the content-script sheets of extensions on there
  (`ExtensionStyleTests` checks a private tab gets none). Turning an
  extension off, or removing it, takes its sheets out of open pages at
  once.
- **A WebKit without the private API:** without `_WKUserStyleSheet` or
  `_addUserStyleSheet:`, no extension CSS applies; without
  `_removeUserStyleSheet:` alone, `applyStyleSheets` puts its sheets back
  whole as before, content scripts' patterned CSS still applies, and
  `insertCSS` fails with "insertCSS is not supported by this browser.":
  a bound sheet it could not take out would stay in the page. The CSS never
  goes back into the page's DOM. Each is a `WebKitRuntime` check
  (`WebKitUserStyleSheetRemoval`, `canRemoveUserStyleSheet`).
- **What a page can still learn:** that one of its elements is styled, by
  testing it, as in any browser.
