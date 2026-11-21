# A page can tell that Answer Cookie Banners is on

Status: fixed (8dc5896c, 9d399e23)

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

## Cause

Autoconsent's `DomActions.prehide` appends the rule
`<selectors> { opacity: 0 !important; z-index: -1 !important; pointer-events: none !important; }`
to `style#autoconsent-prehide` in the page's `head`, and `undoPrehide`
removes the element. Every frame prehides from the moment the app answers
`init`, with a fixed Didomi list and the selectors of about 440 generic
rules, until the pop-up is answered or `prehideTimeout` (2 s) passes, and
again when a pop-up is found after that. `undoPrehide` makes the element
first if there is none, so a page with no pop-up also sees one come and go
when autoconsent gives up looking (that is the second one `/find-watch`
saw, about a minute later). Every host of autoconsent does it this way,
DuckDuckGo's own apps too
([`2026-11-21-cookie-prehide-in-other-hosts.md`](../research/2026-11-21-cookie-prehide-in-other-hosts.md)).

Measured on main in the tvOS 27.2 simulator (2026-11-22, `/cookie-prehide`,
test page 12i, blocking off): the element came 90 to 144 ms after the
page's script started and went at 1,230 ms (after the answer) in one run,
and at 2,130 ms (the timeout) in another, where it came back at 5,394 ms;
`document.styleSheets` went from 2 to 3 and back each time. The banner was
already hidden in the page's first frame.

## Fix

The bundle's prehide sends its rule to the app, and the app hides with a
WebKit user style sheet the page cannot list
([`engine.md`](../engine.md#cookie-banners)):

- A local change to the vendored bundle (10 lines, in `DomActions.prehide`
  and `undoPrehide`, listed in its README): `{type: "wbPrehide", css}` and
  `{type: "wbUndoPrehide"}` to the app in place of the element.
- The app puts the CSS in a sheet bound to the web view, at the user level
  (`BrowserWebView.addCookiePrehide`, through `insertDocumentStyleSheet`):
  it goes into the top document open at that moment and no later one. It
  comes out on `wbUndoPrehide`, on a main-frame load of another document
  (before the old page can go into the back-forward cache, where nothing
  would remove it), and on the next commit. A prehide that arrives while
  the page is being left, or from a host that is no longer the tab's, is
  dropped (`CookieBannerSheets` in BrowserCore).
- Only the main frame prehides: a subframe's `init` answer has
  `enablePrehide: false`.

`BrowserWebView.applyStyleSheets` is unchanged: the prehide is not one of
its sources.

## The cosmetic rules' element

The same class, found while fixing the prehide: where a rule can only hide
a pop-up, autoconsent's `hide` and `stylesheet` steps (and TrustArc's and
Evidon's own code) write `style#autoconsent-css-rules` into the page and
leave it there. It tells a page the setting is on, and its selectors name
the consent manager that matched. Measured on the branch with the prehide
fix (2026-11-22, `/cookie-prehide?kind=cosmetic`, a banner only the
cc_banner rule knows): the element came 82 ms after the page's script
started and stayed, with one sheet more.

Fixed the same way (9d399e23): the local change sends the
rules to the app as `wbHide`, `wbStylesheet` and `wbUnhideAll`, and the app
puts each in a sheet bound to the web view, in the top document. The
lifetime is the element's, not the prehide's: the sheets stay while the
page is being left and come out when the next document commits. WebKit
keeps such a sheet in a cached page of the same site and takes it out of
one of another site
([`2026-11-21-extension-css-probe`](../research/2026-11-21-extension-css-probe/results.log),
steps 9 and 12), so the content script keeps what it sent and sends it
again on `pageshow` with `persisted`. Measured: back from the server's
other name the banner was still hidden; built without the re-send, it
showed again (`restored display=block`). `hide` rules (all
`!important`) sit at the user level; `stylesheet` rules at the author
level, where the element was, as some of them set values without
`!important`. Frames are no obstacle today: no frame rule in the set has a
`hide` or `stylesheet` step (0 of 34, `CookieBannerRulesTests`), and the
one built-in rule that runs in frames (Sourcepoint's) hides nothing; such a
message from a subframe is dropped, as its sheet would land in the top
document.

## Compared

Measured in the tvOS 27.2 simulator on `/cookie-prehide` where it could
run (A, C, D; the reports of each run are in the test's output); B was not
built. C was measured as the run without user style sheets, where the
patched bundle asks for a prehide and nothing hides.

| | A. Sheet bound to the web view, on autoconsent's messages (chosen) | B. Sheet for the page's host, like the lists' CSS | C. No prehide (`enablePrehide: false`) | D. As published |
|---|---|---|---|---|
| What a page can learn | Nothing in the DOM, `document.styleSheets` or `adoptedStyleSheets`, and no CSP report (user sheets skip CSP). A bait element with a consent manager's id reads opacity 0 in the first seconds. | As A. | Nothing from the prehide. | The element, its rule text, and on a strict `style-src` page a CSP violation event (read in WebKit, not tested). |
| Does a banner show before it is answered? | No. Hidden from the page's first frame (`first=0 visible=0`) and still at the answer, 675 ms in; the dark filter showed 15 ms after it. | As A. | Yes. With no prehide (the no-user-sheets run) the banner showed 34 frames, until the click 653 ms in; on a site, from the banner's first frame to the answer (0.8 s on The Guardian, [`engine.md`](../engine.md#cookie-banners)). | No: hidden from the first frame too. |
| Ends when autoconsent says, at the latest with the document, never on the next page | Yes. The sheet goes into no later document (measured for these sheets in [`2026-11-21-extension-css-probe`](../research/2026-11-21-extension-css-probe/results.log)); it comes out before a cached page can keep it. | Needs care: a host sheet goes into every new document of that host while it is in, so it must be out before the next load, and a cached page keeps a stale copy. | n/a | Yes, in the page's own DOM. |
| Frames | Main frame only: such a sheet reaches the top document or every frame, never one. 5 of 34 frame rules lose their prehide; the main frame's rules hide the known consent frames' containers. | Could cover a frame by its host, and with it every frame and page of that host. | n/a | Every frame. |
| Private tabs, the switch | Unchanged: no `init` answer with the setting or the site off, so no prehide; nothing stored or logged. | As A. | As A. | As A. |
| Patch to the vendored script | 10 lines in two methods; redone on each update; a BrowserCore test fails without it. | As A. | None: one value in the app's answer. | None. |
| Cost, risk | One sheet in and out per page (about 15 KB of selectors), into the open documents only. | `applyStyleSheets` swaps every sheet of the view on each change, so each prehide and its end would take out and put back the site rules, Dark Pages and the lists' CSS, and every document would rebuild its user sheets, twice more per page load; or `applyStyleSheets` learns to diff, a larger change to shared code. | None. | None. |

Runner-up: C. It is the only one that leaves the page nothing to learn
from the prehide, and it needs no patch. It loses what the setting is for
on a TV: every banner a rule knows shows until it is answered. What a page
can still learn under A takes a page that tests autoconsent's own selectors
in its first seconds, the bait test FingerprintJS already runs against
filter lists; the cookie lists among the block lists hide many of the same
banners anyway. If the owner would rather close that too, C is one value
(`enablePrehide: false` for every frame) and the patch can go. B fits the
lists' CSS, which follows the host, not one document, and would cost a full
swap of the view's sheets twice per page.

## Test

`PageIsolationTests.testThePageCannotSeeTheCookieBannerPrehide` opens
`/cookie-prehide` with the setting off, then on: the style elements and
sheets the page sees must be the same, and with it on Reject all must be
pressed while the banner and the dark filter still read opacity 0, and the
filter must show again after. On the code before the fix it failed on the
comparison only (`there STYLE#autoconsent-prehide`, `gone
STYLE#autoconsent-prehide`, 3 sheets at most against 2); with the fix it
passes. `testWithoutUserStyleSheetsTheCookieBannerPrehideStaysOutOfThePage`
checks that a WebKit without user style sheets gets no prehide and nothing
in the page instead. `testThePageCannotSeeHowACookieBannerIsHidden` does
the same on `?kind=cosmetic`, and `testAHiddenCookieBannerStaysHiddenAfterBack`
leaves that page for the server's other name and comes back through the
back-forward cache: the banner is still hidden. Both failed on the branch
before the second commit (`there STYLE#autoconsent-css-rules`, 2 sheets at
most against 1). Every one of these tests also fails when any style
element the page sees has an id with `autoconsent` in it.
`CookieBannerSheetsTests`, `CookieBannerMessageTests` and
`CookieBannerRulesTests` (BrowserCore) cover when the sheets come out, that
only a main frame prehides, that the vendored bundle calls
`getStyleElement` nowhere, and that no frame rule hides. The Find on Page
test runs with the setting on again.
