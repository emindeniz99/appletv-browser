# The PDF reader on PDF.js

Built on 2026-11-15, branch `feat/pdfjs-reader`, before the repository goes
public. It replaces the CoreGraphics drawing of the
[first reader](2026-11-15-pdf-reader.md) with Mozilla's PDF.js in a web
view, the engine the [comparison](../../research/2026-11-15-pdf-engines.md)
ranked first, on the owner's terms of the same day. It fixes
[`bugs/2026-11-15-pdf-parsed-in-app-process.md`](../../bugs/2026-11-15-pdf-parsed-in-app-process.md)
(finding S4). The rules are in [`engine.md`](../../engine.md#pdfs),
[`remote-controls.md`](../../remote-controls.md#in-the-pdf-reader) and
[`privacy.md`](../../privacy.md#the-pdf-reader).

## What was built

- **PDF.js in the app, from a lockfile.** `Vendor/pdfjs` holds
  `package.json` (`pdfjs-dist` 6.5.438, exact), `bun.lock` (npm's SHA-512)
  and `bunfig.toml` (optional packages off, so `@napi-rs/canvas` and its
  native builds never come in). `mise run pdfjs` installs it with
  `bun install --frozen-lockfile` and `scripts/pdfjs/bundle.mts` copies the
  display layer, the worker, `cmaps/`, `standard_fonts/`, `wasm/` (no
  fallbacks, no QuickJS) and `iccs/` into the git-ignored
  `Browser/Resources/PDFjs.bundle`, 199 files and 4.6 MB, which Xcode
  copies whole. `scripts/xcodebuild.sh` runs it before every build it
  makes, the merge gate's Release build included; the app target's "Check
  PDF.js" phase stops a build without the folder or with another version
  (it compares a marker file's name, since Xcode's script sandbox reads
  only declared inputs). The README's install guide has the step.
- **Updates.** `.github/dependabot.yml`: the `bun` ecosystem for
  `/Vendor/pdfjs`, `pdfjs-dist` only, daily, `cooldown: default-days: 7`.
  `CONTRIBUTING.md` (Dependencies): a dependency PR merges through
  `mise run gate`, with `PDFReaderTests` run for a PDF.js update.
- **The reader.** `PDFReaderViewController` keeps the remote, the capsule,
  the place and the cover, and now hosts a web view of its own
  (`PDFViewerEngine.swift`): a non-persistent store per reader, the
  `wbpdf:` scheme serving the page (`Browser/Resources/PDFViewer`), PDF.js
  and the document from the downloaded file, a Content-Security-Policy on
  every answer and a content rule list blocking every network scheme, a
  navigation delegate that lets the page go nowhere, and a message handler
  only the page's main frame reaches. The page draws one page fitted to
  the screen (double buffered), zooms to twice that with the top in view,
  scrolls the zoomed page with the swipe, and reports `opened`, `failed`,
  `shown`, `moved` and `reply`. No PDF scripting, XFA off,
  `isEvalSupported: false`. A page silent for 30 s, a failed load or an
  ended web content process close the reader with "Can't Open This PDF".
- **Find on Page.** Over the reader the page menu has Find on Page alone;
  the find bar searches every page's text, counts the matches, marks them
  on the page and turns to each match's page.
- **Removed.** CoreGraphics' drawing, `PDFResponse.namesCatalog` and the
  `unreadable` download failure, `PDFPageLayout` (its sums moved to
  `pdf-layout.js`), and the toast "The page menu is for web pages. Back
  closes the PDF."
- **Also fixed.** The reader's backdrop: the browser clears every cover's
  background, so the web page showed beside the sheet; the backdrop is a
  view of its own now.
- **Test server.** `/pdf` serves `zeros.pdf`, `no-root.pdf` and
  `comment-root.pdf` beside `broken.pdf`.

## Merged with the caps

`fix/pdf-and-fetch-caps` reached main while this branch was open
([its record](2026-11-15-pdf-and-fetch-caps.md)). Its stopgaps for
CoreGraphics in the app's process went in the merge, on the owner's word:
the Open PDF screen (`PDFPromptView`, its strings and `RedirectGuard`'s
user-started flag that only it read), the crash marker (`PDFOpening`,
`Caches/PDFReader/opening.json`, the launch check and the two notices) and
`PDFStructure`'s pre-check, with their tests and the test server's `?auto`
page. A PDF opens at once again. Kept: `CappedFetch` for the app's own
requests, the 30 MB cap, a private tab's file read into memory and removed
from `tmp/PDFs/` (the scheme handler serves those bytes), and the 1,000-page
cap, which the reader checks as soon as PDF.js reports the count, before a
page is drawn. The crafted `comment-catalog.pdf` joined the malformed files.

## The malformed files

In the tvOS 27.2 simulator, each of the five files that stopped the app in
CoreGraphics (`broken.pdf`, a header and a line of text; `zeros.pdf`;
`no-root.pdf`; `comment-root.pdf`, the scan's `%PDF-1.4\n%/Root\n…`;
`comment-catalog.pdf`, its `/Size 1` trailer with `%/Catalog`) ends
in `InvalidPDFException: Invalid PDF structure.` in the log, "Can't Open
This PDF" on screen, and the page the link was on, with the app running.
`truncated.pdf` (no cross-reference table) opens: PDF.js rebuilds it.

## Tests

- BrowserCore: `PDFViewerTests` (new: the scheme's routes and refusals,
  the types, the policy, the rule list, the messages, the calls' quoting,
  the timeout), with `PDFResponseTests`, `PDFTitleTests`,
  `PDFPageTurnTests` and `PDFPlacesTests`: 22 tests in 5 suites.
  `PDFCatalogTests` and `PDFPageLayoutTests` went with what they tested.
  `PDFStructureTests`, `PDFOpeningTests` and the user-started load in
  `AutomaticRedirectsTests` went in the merge with the caps. The whole
  package suite: 2,086 tests before the merge, 2,120 after it, all passing.
- `scripts/pdfjs/layout.test.mts` (bun, in `mise run test:scripts`): 7
  tests of the fitting, the pixel cap, Find on Page's folding, line joins
  and marks, and Next and Previous.
- UI (`PDFReaderTests`, 8 after the merge, all passing in the tvOS 27.2
  simulator): open, turn pages, Back and reopen at the same page; Up to
  the toolbar; the site's cookie; not a PDF and 31 MB; 1,001 pages (the log
  says `tooManyPages (1001 pages)`); the five malformed files end in
  "Can't Open This PDF" with the app running; Find on Page from the page
  menu ("1 of 5", Next turns to page 2); a private tab keeps its place for
  the run and not after a relaunch.
- Also run, as the change touches the page menu, Back and the covers:
  `FocusTransitions` `testFind`, `testPageMenuHangsFromTheToolbar` and
  `testPageMenuOpensOnZoomAndReopensOnTheLastAdjustment`,
  `TabHistoryTests` (8) and `SidebarTests` (16), all passing: 34 UI tests
  in all.
- `mise run lint`, a Debug simulator build and the gate's Release build for
  the Apple TV (signed; `codesign --verify --deep` passes with the nested
  `PDFjs.bundle`).
- By hand in the simulator: through the Web Inspector, the reader's page
  could not `fetch`, open a WebSocket, load an image from the test server
  or start a `blob:` worker (each a CSP violation, and the server logged no
  request), and `eval` and `new Function` from page code were refused; the
  content rule list compiled (a first version with `|` in its filter did
  not, WKErrorDomain 6, hence one rule per scheme); a zoomed portrait page
  scrolled 400 points with the top first. A fresh checkout's
  `mise run pdfjs` installed from the lockfile, and the "Check PDF.js"
  script refused a copy whose version marker was missing.

## Not verified

- The Apple TV: speed, the web content process's memory on a large or
  scanned document, and WebAssembly and workers on the TV itself (device
  checklist 71). tvOS 26: no runtime on this Mac.
- That PDF.js's worker applies the policy from its own answer: its loads
  go through the rule list, which was seen to compile, but no request was
  made from inside the real worker.
- A locked PDF (no sample), forms and annotations, JPEG 2000 and JBIG2
  images, a file that names a font it does not embed (CMaps and standard
  fonts), VoiceOver, the swipe on a zoomed page with a real touch surface
  (the page's scrolling was driven through its call).
- PDF.js was not read line by line (1.7 MB minified); the checks made are
  in [`Vendor/pdfjs/README.md`](../../../Vendor/pdfjs/README.md).
- Dependabot has not run: it acts only on GitHub.

## Commits

- `f0b10868` build(pdf): bundle PDF.js from a bun lockfile at build time
- `a535eb24` test(pdf): serve the files that stopped CoreGraphics and expect a message
- `776568ac` feat(pdf): draw PDFs with PDF.js in a web view of the reader's own
- `70fdf545` ci(pdf): propose PDF.js releases through Dependabot after seven days
- `cb1137e8` style(pdf): wrap the reader's lines as swift-format asks
- the `docs(pdf)` commit that adds this record
