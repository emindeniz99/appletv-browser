# The JSON and text viewer

Built on 2026-12-18, branch `feat/json-text-viewer`, from the roadmap's
"A JSON and text viewer" (owner: "as Firefox has, so a large JSON answer
opens folded and readable instead of as raw text"). The rules are in
[`engine.md`](../../engine.md#json-and-text).

## What other browsers do

- **Firefox** replaces a JSON answer with a viewer of its own: JSON, Raw
  Data and Headers tabs; the JSON tab is a tree with Save, Copy, Collapse
  All, Expand All and Filter JSON, and opens fully expanded when the
  answer is small; Raw Data has Pretty Print. Plain text stays raw.
- **Chrome** shows JSON as text with a Pretty-print checkbox, no tree.
- **Safari** shows JSON and plain text as raw text.

What a Siri Remote can use from Firefox's list: walking and opening rows,
switching to the raw text, and a formatted text view. Left out: Save and
Copy (a TV has no files or clipboard to hand them to; Send to Phone sends
the address), Headers (no one reads headers on a TV), Filter JSON (typing
on a TV is slow; Find on Page covers the drawn text) and Expand All (on a
large answer it draws every row at once, which is what the folding avoids).

## The ways it could be built

| | (a) A script in the page's document | (b) A web view of its own, as PDF.js | (c) A native SwiftUI or UIKit tree |
| --- | --- | --- | --- |
| Page isolation | Runs in WebKit's client world: shares the DOM, none of the page's JavaScript. A JSON or text answer runs no script of its own, so nothing in the page sees it work. | Best: the answer never runs in the site's origin. | Best for the page; worst for the app: the app's process parses what a server sent, the class of bug the PDF reader moved out of the app ([S4](../../bugs/2026-11-15-pdf-parsed-in-app-process.md)). |
| Focus on tvOS | Smart focus already walks `<summary>`, buttons and `tabindex` rows, and Select clicks them; the phone remote drives the same. | The reader's own cover, remote handling and page menu, as the PDF reader needed. | Native focus is the best of the three, but a deep tree in a `List` needs its own Back, page menu and scroll handling. |
| Back, address bar, history, reload, Send to Phone | WebKit's page: all unchanged. | The answer becomes a download over the page: none of them apply, as with PDFs. | As (b). |
| 20 MB | Parsed in the web content process; the app never reads it. A cap leaves larger answers as wrapped text. | Same, plus the download and a copy to the viewer. | The whole answer in the app's memory, with tvOS's per-app limit. |
| Cost | One script, one style sheet, a hook in the tab. | A scheme handler, a cover controller, a download path, CSP and a rule list: the PDF reader's 740 lines of Swift again. | A tree model, views, a parser guard, and the cover's plumbing. |

**Chosen: (a).** It keeps every page behaviour the brief lists for free,
keeps the answer out of the app's process, and reuses smart focus. Its
cost against (b) is that the viewer's DOM lives in the site's origin: a
same-origin page that opened the answer in a window could read or change
the tree. That page could fetch the same answer itself, and the viewer
runs nothing the page can call. Runner-up: (b), if a later need (Save to
the phone, headers) wants the answer out of the page.

No third-party code: the tree is about 250 lines of script.

## What was built

- **BrowserCore `TextViewer`**: which main-frame answers get the viewer
  (JSON types and `+json`; `text/plain` under a `.json` address if it
  parses; other `text/plain`), the 10-million-character cap, and the call
  the tab makes, with its labels passed as one JSON value.
- **`Browser/Resources/TextViewer/text-viewer.js` and `.css`.** Tree, Pretty
  and Raw over a tree whose top level is open and whose objects and arrays
  fold; rows drawn on first open, 100 at a time with Show More; integers
  past 2^53 keep their digits where JavaScriptCore gives a reviver the
  source text. Plain text wraps, in monospace for code and logs and in the
  system font for prose. The style sheet goes in as a user style sheet for
  the one document, so an API's `default-src 'none'` cannot refuse it.
- **`BrowserTab.showTextViewer`**: after the load, only with WebKit's client
  world; one log line with the mode.
- **Strings**: Tree, Pretty, Raw, Show More and the two notes, in every
  shipped language (the strings lint requires all eleven, not only English,
  Turkish and Japanese).
- **Test server**: `/text-view` (test page 56).

## Tests

- **Unit tests** (`TextViewerTests`, BrowserCore): which answers get the
  viewer. JSON types and `+json` open as JSON, `text/plain` at a `.json`
  path only if it parses, other `text/plain` as text, and HTML, scripts,
  CSS, XML, CSV, JSONP and subframes never. These are the lines between
  "a page the site built" and "an answer WebKit drew as text"; getting one
  wrong rewrites a real page. The call test checks that a path with
  quotes and newlines reaches the script as one JSON value.
- **Script tests** (`scripts/text-viewer`, Bun): the model with no DOM.
  Folded summaries, rows in chunks of 100, key order kept, a 20-digit
  number kept to the digit in Tree and Pretty, Pretty equal to
  `JSON.stringify` with two spaces, and the code-or-prose guess for text.
- **UI tests** (`TextViewerTests`, test page 56): the JSON answer opens
  folded with its big number intact; Down and Select open a row; Raw
  switches the view; the look survives `default-src 'none'`; problem+json
  and a `.json` served as text open as trees; a cut-short answer and the
  20 MB one show as text with a note and the app keeps running; a log is
  monospace and wrapped, prose is not monospace, and an HTML page with
  JSON in a `<pre>` is left alone. With the call to the viewer turned off,
  the first test fails (`on` false); with it, all five pass.

Two things the UI tests found. Single quotes in a `-WBPageProbe` written
in a UI test do not reach the app, so the probe was a syntax error and
reported nothing (docs/testing.md now says so). And smart focus placed its
first highlight before the viewer had drawn the buttons, so the first
Down found nothing; the tab now tells the controller when the viewer has
drawn a tree, and the highlight starts on Tree.

## Left

- The Apple TV (device checklist 119): readability from the sofa at the
  default zoom, and how long the 20 MB answer takes to draw.
- Find on Page in Tree finds only the rows that are open.
- Collapse All, and opening small answers fully as Firefox does: left out
  to keep the first version small.
- A setting to turn the viewer off: none; Raw is one press away.

## Commits

- `b9d24673` feat(engine): open JSON as a folded tree and wrap plain text
- `9367caad` test(testing): drive the JSON and text viewer through test page 56
- docs(roadmap): this entry, the engine notes and device checklist 119
