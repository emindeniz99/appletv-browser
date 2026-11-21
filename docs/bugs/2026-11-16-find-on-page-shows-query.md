# Find on Page shows the page what the user looks for

Status: open

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM (docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen in the code: Find on Page wraps every match in a `mark` element
(`PageScripts.find`), so the page's scripts can read what the user looks
for from the marks, and which match is current from its class. Its
scripts no longer run in the page's world (they used to, so the page
could also replace `String.prototype.toLowerCase` and read the query as
it was typed, or forge the counts), but the marks are in the DOM.

The words typed in the address field were also counted on the page by a
page-world script, so the page could read every address and search typed
while it was open; that part is fixed with this bug's sibling
(docs/bugs/2026-11-16-page-reads-typed-address.md).

A fix needs a highlight that is not in the DOM: WebKit's own find
(`WKWebView.find(_:configuration:completionHandler:)` selects the match,
which the page sees through `getSelection()`; the private
`_findString:options:maxCount:` draws WebKit's find overlay). Both need
measuring on tvOS.

## The ways compared (2026-11-21)

Measured in the tvOS 27.2 simulator over `/find-watch`
(docs/test-pages.md, row 12e), a page that reports every change to its DOM,
a non-empty `getSelection()` and every range in `CSS.highlights`. Each
WebKit call was made from lldb on the running app's web view. tvOS 27.2's
WebKit answers `findString:withConfiguration:completionHandler:`,
`_findString:options:maxCount:`, `_countStringMatches:options:maxCount:`,
`_hideFindUI` and `_setFindDelegate:`; it has no `findInteraction`, no
`UIFindInteraction` and no `UITextSearching` on its content view, and does
not support `::search-text`.

| Way | What the page learns | Count, next and previous, scroll, clear | On a WebKit without it | Cost and risk |
| --- | --- | --- | --- | --- |
| `mark` elements (before) | the words in every mark, the current one by its class, that Find is open (the style element, `padding-bottom` on `html`) | all | runs | none new |
| `findString:withConfiguration:completionHandler:` (public) | the words: `getSelection()` reads the match (`selection wbfindsecret`) | next, previous and scroll; no count, no highlight of the others | public since iOS 14 | small |
| `_findString:options:maxCount:` with overlay, indicator and highlight | the same selection | all, with WebKit's grey overlay and indicator; the count through a `_WKFindDelegate` | private; needs a fallback | a delegate object |
| CSS Custom Highlight API, set from the client world | the words: the registry is the document's, so the page's world lists it and reads each range (`highlight wb-find-probe wbfindsecret`) | all, with the browser's scroll | present in tvOS 27.2's WebKit | small |
| The browser draws every match over the page, from boxes measured in the client world | the scroll | all | content worlds only | the most code: up to 500 boxes kept in step with scrolling, fixed elements, clipped boxes and zoom |
| **Chosen:** `_countStringMatches:options:maxCount:` with case-insensitive and highlight draws every match; the browser's ring marks the current one, from its range in the client world | the scroll | all | private; without it only the ring shows | one private call, checked by the bridge; the ring is smart focus's |

`_countStringMatches:` with the highlight option marks every match with
WebKit's find yellow, a document marker painted in the page's rendering,
and selects nothing; `_hideFindUI` takes it off. The page reported nothing
for it.

The runner-up is the browser drawing every match itself. It needs no
private call, but the browser would have to redraw up to 500 boxes as the
page scrolls, moves its fixed elements, clips text in its scrolling boxes
and zooms, which WebKit's marker does in the page's own rendering. The
chosen way draws one box, the current match's, as smart focus already does
for its element. What it costs: WebKit's own search also marks a match
split across elements (`wb<b>find</b>`), which the bar does not count or
step to; and under Dark Pages' colour filter WebKit's yellow stays bright
while the text on it turns light, harder to read than the old marks' black
on yellow (seen in the simulator; docs/engine.md, Dark Pages). Drawing
every match itself would let the browser choose those colours.

## Fixed so far (af4b4019)

`PageIsolationTests.testThePageCannotSeeWhatFindOnPageLooksFor` (dcdb05fe)
searches `/find-watch` for `wbfindsecret`, steps to the last match and
closes the bar. Before the fix the page reported the `mark` elements
holding the word, the find style element and `padding-bottom: 45vh` on
`html`. With it, the matches are ranges in the client world (`PageScripts.find`),
WebKit draws them (`BrowserWebView.markFindMatches`), the browser rings the
current one, and the page reports nothing but its scroll. The padding,
which made room for a match at the end of the page, went too: the bar
moves to the top for such a match instead (`PageFind.barAtTop`). A bottom
content inset on the scroll view, tried first, changed the page's
`innerHeight` and visual viewport once scrolled into.

## What is left

A step scrolls the page, and its own scrolling boxes, to the current match,
and the page can read where it was scrolled to. A page built for it, with
each word it wants to test at a place of its own, can tell from that which
one was searched for. Find in any browser scrolls the same way; showing the
match without scrolling the page is the only way round it, and Find is
there to show the match in the page. The bug stays open for that.
