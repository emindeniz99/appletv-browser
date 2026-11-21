# A page can see and remove the style element with its site's hidden elements

Status: fixed (c6cb7cd4)

Found on 2026-11-16 while checking Hide an Element against uBlock
Origin's advisory
[GHSA-cmqw-9r2w-6wv2](https://github.com/gorhill/uBlock/security/advisories/GHSA-cmqw-9r2w-6wv2).
The test server's `/picker-attack` reports it as `box=` and `rules=`
(docs/test-pages.md, row 12c).

Seen: the site's hidden elements and CSS went into the page as a `style`
element marked `data-wb-site-rules`, made by a script in WebKit's client
world. The client world has its own JavaScript and shares the page's DOM,
so the page's scripts found the element with `querySelector`, read its
text and could remove it. The code and docs/engine.md said the page could
not see or remove the style sheet.

What a site learned: that this browser hides something on it, and which
selectors and CSS the user keeps for that site. It learned nothing about
another site. What it could do: show its hidden elements again.

Reproduced by `PageIsolationTests.testThePageCannotReadOrUndoItsSiteRules`
(BrowserUITests): with `#plain` hidden and a colour for `#styled` kept
for the test server's host, `/picker-attack?undo=1` reported `rules=1`
and `leak=1` (the selector in a style sheet it could read), and after it
removed every style element, `#plain` showed again and the colour was
gone.

## The ways to hide a site's elements, compared

Measured on 2026-11-16 with the Mac's WebKit (small scripts that compile
a list and load a page in a `WKWebView`), and the chosen way again in the
tvOS 27.2 simulator by the UI tests. "Inline `!important`" is the page
setting `style="display: block !important"` on a hidden element.

| Way | The page reads it | The page undoes it | The user's own CSS | Cost of a change | With the compiled block lists |
|---|---|---|---|---|---|
| A `style` element from the client world (before) | yes: `querySelector`, `textContent` | yes: removes it, or inline `!important` | yes | none; applies at once | separate |
| A `style` element in a closed shadow root | the host element is in the DOM | yes: removes the host | no: a shadow root's styles reach only its own tree, never the page's elements | — | separate |
| `adoptedStyleSheets` from the client world | yes: one list per document; the page's world read its `cssRules` (measured) | yes: `document.adoptedStyleSheets = []` from the page showed the element again (measured) | yes | none | separate |
| A named content world, or the pointer world | as the client world: every world shares the DOM | yes | yes | none | separate |
| Inline `display: none !important` on each element (how AdGuard's ExtendedCss applies styles) | yes: the `style` attribute | yes; and elements added later need a `MutationObserver` | no | a walk of the DOM per change | separate |
| `WKContentRuleList`, `css-display-none` with `if-domain` | no: not in the DOM, `document.styleSheets` or `adoptedStyleSheets` (measured) | no: WebKit adds it at the user level; inline `!important` did not show the element (measured) | no: a selector only, always `display: none` | 1 to 150 rules compiled in 0.6 to 3 ms on the Mac (the TV is slower, not measured). Applies from the next load only: a page already open kept showing the element until it was reloaded (measured) | one more list on every web view. `ignore-previous-rules` acts within one list, so My Filters' `#@#` exceptions and the converter's `$elemhide` would not reach it |
| WebKit user style sheets (`_WKUserStyleSheet`, private) | no: not in the DOM, `document.styleSheets` or `adoptedStyleSheets` (measured) | no at the user level: inline `!important` did not show the element (measured). At the author level the page's inline `!important` wins, as it did over the style element | yes, any text, at the user or the author level | nothing to compile; added to or removed from the web view's content controller, and the open page restyled at once (measured: hidden on add, shown on remove, no reload) | separate from the lists. WebKit's match patterns (`*://site/*`, `*://*.site/*`) are checked against each document's own address, so a page of another site never got the sheet (measured) |

How other blockers do it:

- **uBlock Origin** inserts its cosmetic CSS with the browser's
  `tabs.insertCSS` and `cssOrigin: "user"` (Firefox, and Chromium MV2;
  uBO Lite uses `scripting.insertCSS` with the user origin): a style
  sheet in no element. Its fix for GHSA-cmqw-9r2w-6wv2 was about the
  picker's messages, not style sheets: 1.75.4 opens the picker only with a
  secret token from the content script, so a page can no longer drive it
  in a frame; 1.76.0 checks the filter about to be created and stops
  `war:`-related filters; 1.75.2 stopped scriptlets using XHR methods a
  page could have replaced
  ([advisory](https://github.com/gorhill/uBlock/security/advisories/GHSA-cmqw-9r2w-6wv2),
  [write-up](https://iter.ca/post/ubo-uxss/)). This browser's picker has
  no message channel, and its check of the picker's answer came with
  docs/bugs/2026-11-16-picker-selector-from-page.md.
- **Brave** applies its cosmetic filters as user-origin style sheets the
  browser inserts, `display: none !important`
  ([cosmetic filtering wiki](https://github.com/brave/brave-browser/wiki/Cosmetic-Filtering)).
- **Firefox** gives extensions the same user-origin `insertCSS` uBO uses.
- **Safari content blockers** have only `css-display-none`, which WebKit
  applies as a user-level sheet (the content rule list row).
- **AdGuard for Safari and for iOS** turn plain cosmetic rules into
  `css-display-none` in their content blockers, and run what a content
  blocker cannot hold (extended CSS, CSS with a body, scriptlets) from a
  Safari web extension's content script, which shares the page's DOM.
  How that script applies CSS was not read for this comparison.

So the blockers that keep their CSS out of the page's reach all use the
browser's user style sheets. WebKit's form of them is `_WKUserStyleSheet`,
which WebKit's own web extension support uses for `scripting.insertCSS`.

## Chosen: WebKit's user style sheets

`_WKUserStyleSheet` holds on every criterion: the page can neither read
nor remove it, it takes the user's CSS as written, a change shows on the
open page at once (the picker's Hide, the phone's CSS and Unhide), and
there is no list to compile or to order against the block lists.

The content rule list is the close second, for hidden elements alone: it
is public API and was as hidden from the page. It loses on two counts: it
cannot hold a site's own CSS, which would still need another way in, and
it applies only from the next load, so Hide and the phone's Unhide would
have to reload the page.

What the user style sheet costs: it is private API, so a tvOS update can
drop it. `WebKitRuntime` checks the class and the controller's selectors
at launch (`WebKitUserStyleSheet`, `WebKitUserStyleSheets`); without them
the site rules do not apply, rather than going back into the page's DOM.

How it is used (`PageStyleSheet`, `SiteStyleRules.styleSheets`,
`BrowserWebView.applyStyleSheets`):

- Each site gets up to two sheets with the patterns of the site and its
  subdomains: its hidden elements at the user level, so the page's own
  `!important`, inline included, cannot show them; its own CSS at the
  author level, where it cascades as it did as a style element (it wins by
  specificity or `!important` and loses a tie to the page's sheets).
- Every web view holds every site's sheets (their share is 3 KB), so they
  do not follow navigations: WebKit matches each document's own address,
  and a page of one site never gets another site's sheet, also while a
  load of the other site is under way. A private web view gets the
  private tabs' choices (`PrivateSiteChoices.allRules`).
- A change of the rules (`addOnsDidChange`) replaces the web view's
  sheets, and WebKit restyles its open pages, so the picker's Hide and the
  phone's CSS and Unhide no longer run a script in the page
  (`ElementPicker.hideNow` and `SiteStyleRules.liveScript` are gone).
- A stored site that is not a host (a backup written by hand) gets no
  sheet: a site of `*` would otherwise make a pattern for every page.

What a page can still learn: whether one of its elements is hidden, with
`getComputedStyle` or its size, as with every blocker. It can test its own
elements one by one; it cannot read the rules, and nothing of another
site's.

The picker's red outline is still a `div` in the DOM while the picker is
up; the page can see it and change its markup under it. That changes only
a rule for its own site, and the question shows the selector before
anything is kept.

## Everything else the app's scripts put where the page can reach

Every content world shares the page's DOM, so anything written into the
DOM is the page's to read and change, whichever world wrote it; a script
in the page's own world can also be watched through the methods it calls.
Gone through on 2026-11-16, from the code (each entry names where):

| What | Where it goes | The page can read | The page can undo or forge | Matters? |
|---|---|---|---|---|
| Site rules, the picker's Hide, the phone's live change (`SiteStyleRules`, `ElementPicker.hideNow`, `liveScript`) | were a `style[data-wb-site-rules]` | the user's selectors and CSS | remove them; plant a marked style for the next phone change to delete | **fixed here**: user style sheets |
| The address field's count on the page (`PageScripts.findCount`) | page world, the typed text in the script | every address and search typed over the page | — | **fixed here**: client world only (docs/bugs/2026-11-16-page-reads-typed-address.md) |
| Find on Page (`find`, `findStep`, `findClear`) | page world, `mark.__wb-find` elements, `#__wb-find-style`, `padding-bottom` on `html` | the query (in the marks), the current match | forge the counts; move the marks | scripts **moved to the client world here**; the marks stay (docs/bugs/2026-11-16-find-on-page-shows-query.md) |
| The block lists' CSS (`AdvancedRulesScript.clientWorld`) | an unmarked `style`, filled by `insertRule` | which cosmetic rules apply, so roughly which lists are on | remove or delete rules | yes: docs/bugs/2026-11-16-page-sees-advanced-css.md |
| Extended CSS (AdGuard's library) and the rule guard's check (`AdvancedRuleGuard`) | inline `!important` styles on matched elements; a brief inline `display: block` | which elements the lists match | fight the inline styles; shape the page so the guard turns a rule off for good | yes for the guard: docs/bugs/2026-11-16-rule-guard-steered-by-page.md |
| Scriptlets | page world, by design | that they ran (patched natives) | work around them | no: they must run there; uBO and AdGuard do the same |
| Reader (`Reader.swift`) | `wb-reader` with an **open** shadow root, a hiding `style` | Reader's colours, the accent colour, the text size, Larger Text | rewrite the clean article and what Read Aloud speaks | yes: docs/bugs/2026-11-16-reader-open-shadow-root.md |
| Read Aloud's mark | `class="wb-reading"` on the paragraph | how far the user has listened | remove it | no: only Reader's own view, covered by the Reader bug |
| Reading: text size, bolder text, sticky bars (`Reading.swift`) | `#__wb-reading` and `data-wb-fs`, `data-wb-bold`, `data-wb-c`, `data-wb-bar` | the reading choices for the site | strip them; mark its bars `data-wb-bar` so they stay | low: the choices are visible in the page's rendering anyway; undoing them hurts only the user's view of that page. Accepted |
| Dark Pages (`DarkPagesStyle`) | since 2026-11-16 a user style sheet and `data-wb-dark` on the root, set from the client world; `#__wb-dark` only where WebKit has no colour filter | that Dark Pages is on (not the rule) | remove the attribute, which leaves its own page light | low: the effect is visible; accepted |
| Page zoom, Fit to Width | `zoom` on `html` | the zoom | reset it | low: the zoom is visible; accepted |
| Clear Overlays, Let Clicks Through (`ClearOverlays`, `ClickCatchers`) | inline styles on overlays, a probe `div` for a moment, an unmarked `style` | that the user pressed it, or that the setting is on | put overlays back; a layer it put back is skipped from then on | low: the page already fights the user here; Clear Overlays can be pressed again. Accepted |
| Hide What's Playing (`NowPlayingPrivacy`) | `title` on every `audio` and `video` | that the setting is on (on by default for a profile with a PIN) | overwrite the title (the script writes it again) | low: noted. A page learns the setting, not the profile |
| The video bridge and full screen (`PageScripts`, `PageFunctions`) | page world: `window.__wbVideo`, patched video and full-screen prototypes, inline styles while a video fills the page | that this browser plays videos natively | replace `__wbVideo` and choose what the native player opens | low: it is the page's own video; the player loads it as the page could. Noted |
| Cookie banners (DuckDuckGo's autoconsent) | client world; two `style` elements with ids, clicks; rule snippets in the page world | that Answer Cookie Banners is on, and what was answered | plant a style with that id; forge a snippet's answer | low: the answer is the user's choice the page receives anyway. Noted |
| Userscripts and extensions: `GM_addStyle`, `GM_addElement`, content-script CSS, the popup blocker's UI | `style` and other elements, by design | which userscripts and extensions are installed | remove them | as in every browser, except an extension's CSS, which Safari and Chrome keep out of the page: since 2026-11-21 its `insertCSS` and its content scripts' CSS are user style sheets (docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md) |
| A page-world userscript's reply hook | `window.__wbUSReply_<launch token>_<id>` | the same name on every site in one launch | — | yes: docs/bugs/2026-11-16-userscript-hook-name-links-sites.md |
| The picker's outline | a `div` under `html` while the picker is up | that the picker is up, and the outlined box | move or resize it | low: only while the user points, and the question shows the selector before a rule is kept |
| Sign-in and text fill, `select` choices, Drag mode, clicks | values and events the user asked for | what the user typed or chose, by design | ignore untrusted events | no: the user sends them to that page |
| The bootstrap's focus style (`PageScripts`) | a `style` with `.__wb-focus` in every main frame | that this browser is in use | — | low, and dead code: no script sets the class. Left for its own change |
