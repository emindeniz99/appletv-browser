# The page can read and rewrite the Reader view, and what Read Aloud speaks

Status: fixed (f0541718)

Found on 2026-11-16 while going through everything the app's scripts put
into a page's DOM (docs/bugs/2026-11-16-page-sees-site-rules-style.md).

Seen in the code: Reader puts the cleaned article in a `wb-reader`
element under `html` with an open shadow root
(`Reader.swift`, `attachShadow({mode: 'open'})`). The client world runs
the script, but the page shares the DOM, so its scripts reach
`host.shadowRoot`:

- They read the Reader style sheet, which holds the Reader theme's
  colours, the profile's accent colour, the reader text size and the
  system's Larger Text factor (`ReaderStyle.css`).
- They can change the article after Readability cleaned it: add text,
  links or a fake sign-in form to the view the user chose for being
  clean.
- Read Aloud reads its paragraphs from the same shadow root
  (`Reader.paragraphs`), so it speaks what the page put there.

A closed shadow root would stop the page's `host.shadowRoot`, but the
client world that builds the view would then need its own reference to
the root (it keeps `window.__wbReader`, which is per world, so that
works). The host element stays visible in the DOM, and the page can
still remove it; the script puts it back.

## Reproduced

`ReaderTests.testThePageCannotReadOrRewriteReader` (BrowserUITests)
opens the test server's `/reader-attack` (docs/test-pages.md, row 12e),
shows Reader and starts Read Aloud. The page defines a custom element
named `wb-reader` and wraps `attachShadow` before Reader opens, then
tries every way it has to the view. On main (a36509d9), in the tvOS 27.2
simulator on 2026-11-21, it reported:

- `open=1`: `host.shadowRoot` was the root.
- `upgraded=1 internals=1`: the page's own `customElements.define` ran on
  the element the client world made, and the `ElementInternals` its
  constructor kept handed out the root. A closed root on `wb-reader` would
  have leaked the same way: the DOM standard makes a root attached to a
  custom element available to its internals whatever the mode.
- `captured=0`: the page's wrapper of `attachShadow` never saw the client
  world's call. Each world has its own prototypes.
- `css=1`, with the accent read as `rgba(10, 133, 255, 0.180)`.
- `injected=1`, then `spoken=1`: Read Aloud marked the page's paragraph as
  the one it was reading.
- `restyled=1`: inline `display: none !important` on the element took (its
  height went from 2031 to 0).
- `moved=1`: moved into the page's hidden body, the view stayed out of
  sight; the observer only put back an element taken out of the DOM.
- `cover=1`: the page's own element, with `!important` rules more
  specific than Reader's, lay over the view.
- `text=0`: the element's `innerText` holds nothing of the shadow tree.
  The element's computed colours and the root's background gave the
  theme (Dark).

## The ways to keep the page out of Reader, compared

| Way | The page reads Reader's look | The page changes the article or what Read Aloud reads | The page covers or hides the view | Reader's features | Cost |
|---|---|---|---|---|---|
| An open shadow root on `wb-reader` (before) | yes: the style sheet's text (measured) | yes (measured) | yes (measured) | all | — |
| A closed shadow root on `wb-reader`, held in the client world | yes: the page's own custom element of that name gets the root from its internals (measured with the open root; the standard does not look at the mode) | yes, the same way | yes | all | a word |
| **A closed shadow root on a built-in `div`, held in the client world (chosen)** | no style sheet; the theme from the root's background, roughly the text size from the article's height | no | yes: its own elements with stronger rules, or styles on `html` | all on tvOS 27; on tvOS 26, without the pointer world, the hover test and Snap to Links stop at the element (the click and smart focus reach it through `__wbReader`) | small: `Reader.swift`, a few lines each in `deepElement` and `linkTargets` |
| Reader in a web view of its own over the page, as the PDF reader | no | no | no | the pointer, smart focus and the remote's scrolling act on the tab's web view and would have to follow Reader into the second one (the PDF reader has none of them, only page turns); pictures load in that view's own store | large, in `BrowserViewController` and `BrowserTab`; a second web content process while Reader shows (63 MB for an empty page in the PDF engine measurements, docs/research/2026-11-15-pdf-engines.md) |
| A document of its own in the tab's web view (`loadHTMLString`, Reader until 2026-11-15) | no | no | no | all, but Hide Reader loads the page again from the network, at its top | small; Reader left it on 2026-11-15 for that reason (docs/engine.md, Reader) |
| A native view (UIKit text over the web view) | no | no | no | every feature built again natively: links, focus, the pointer, pictures fetched by the app outside WebKit's blocking and the tab's store, Read Aloud's marks, themes in UIKit | very large |

How other browsers do it, from their public documentation and source,
not measured here: none draws Reader into the site's own DOM. Firefox
shows `about:reader`, a page of its own; Chrome's simplified view is a
`chrome-distiller://` page; Firefox for iOS loads the article as a page
from its own local server; Safari keeps a Reader web view beside the
page's (docs/engine.md, Reader).

## Chosen: a closed shadow root on a `div`

It keeps every Reader feature as it is and closes what the bug names:
the page can neither read Reader's style sheet nor change the article,
so Read Aloud reads only what Readability kept.

- The root is closed, and only the client world holds it
  (`window.__wbReader.root`).
- The element is a `div` with `data-wb-reader`, not a custom element, so
  no definition of the page's reaches it.
- The `:host` rule is `!important`; inside a shadow root that beats every
  style of the page, inline `!important` included, so `div` rules of the
  page do not reach the element either.
- The sheet has no custom property: the scripts write the point length
  into it (`ReaderStyle.point`), so the page cannot set `--wb-pt` on the
  element or register it for the document.
- The observer puts the element back under `html` when the page moves
  it, not only when it takes it out, and puts back its attribute.
- Without the pointer world (tvOS 26) the client world's
  `PageFunctions.deepElement` and `linkTargets` enter the root through
  `__wbReader`, so smart focus and the click still reach Reader's links.

Measured with the fix, the same test and simulator, 2026-11-21:
`tag=div`, `open=0 upgraded=0 internals=0 captured=0 css=0 injected=0`,
`restyled=0` (the article's height stayed 1946 under the page's inline
`!important` styles and its registered `--wb-pt`), `moved=0`, and no
`spoken`: Read Aloud read the article. `ReaderTests.testSmartFocusReachesTheArticlesLink`
put the ring on the article's link inside the closed root and Select
opened the second part. The tvOS 26 path (`__wbReader` in the client
world) is held only by `DeepElementTests` and `LinkTargetsScriptTests` in
BrowserCore: no tvOS 26 simulator runtime was installed to run it.

What the page can still do, and why it is accepted for now: it shares
the DOM, so it can draw its own content over the view or restyle `html`
under it (`cover=1` after the fix too), see that Reader is open, read the
theme from the root's background (`rootBg` still gave Dark's colour) and
guess the text size from the article's height. A link followed from
Reader is a click the page sees and can cancel, as with any of its links
(not measured).

## The runner-up: Reader in a web view of its own

It is the only way that also stops the page drawing over Reader, and it
is what Safari does. It loses on cost: the pointer, smart focus and the
remote's scrolling would all have to act on a second web view while
Reader shows, in `BrowserViewController` and `BrowserTab`, and the TV
would run a second web content process while Reader shows, on a device
that keeps at most four live engines. If a page faking content over
Reader matters enough, that is the owner's call and a change of its own.
