# PDFs ask first, and the app's fetches stop at their caps

Two findings of the 2026-11-15 publishing scan, fixed before the
repository goes public, on `fix/pdf-and-fetch-caps`. The rules are in
[`engine.md`](../../engine.md#pdfs) (PDFs) and
[`engine.md`](../../engine.md#the-apps-own-requests) (the app's own
requests); the bugs are
[`bugs/2026-11-15-pdf-reaches-coregraphics-unasked.md`](../../bugs/2026-11-15-pdf-reaches-coregraphics-unasked.md)
and
[`bugs/2026-11-15-app-fetches-read-whole-bodies.md`](../../bugs/2026-11-15-app-fetches-read-whole-bodies.md).

Superseded in part the same day by
[the PDF.js reader](2026-11-15-pdfjs-reader.md): the Open PDF screen, the
crash marker and the structure check were removed once PDF.js parsed the
file in WebKit's sandboxed process; the caps, `CappedFetch` and a private
tab's file in memory stayed.

## S4: a page could feed a crafted PDF to CoreGraphics

- **The Open PDF screen** (`PDFPromptView`): a downloaded PDF names its
  file, host and size, with Open PDF and Back, and CoreGraphics reads
  nothing until Open PDF. Open PDF is focused after the user's click or
  load (`RedirectGuard.loadIsUserStarted`, the automatic-redirect
  record), Back when the page sent itself there, with "The page opened
  this PDF by itself."
- **The crash marker** (`PDFOpening`, `Caches/PDFReader/opening.json`):
  written before CoreGraphics parses, removed after the first page draws or
  a refusal. After a crash the tab says so once and refuses that document
  for the run. A private tab's marker names nothing.
- **The caps:** 30 MB (was 100 MB) and 1,000 pages.
- **The structure check** (`PDFStructure`): comments, strings and streams
  skipped; `startxref`, a trailer, a root reference and the catalog object
  required (object streams pass on the root). A filter for broken files,
  not a defence. A file cut before its cross-reference table, which opened
  before, is now refused.
- **Private tabs:** the file is read into memory and removed from
  `tmp/PDFs/` once the check has read it, before the screen shows.
- **Measured:** in the tvOS 27.2 simulator the scan's `%/Root` sample,
  let past the check by the Debug-only `-WBPDFNoPreCheck YES`, stopped
  the app in `CGPDFDocumentCreateWithProvider` (`EXC_BAD_ACCESS`,
  `objc_msgSend`, "possible pointer authentication failure"); after the
  relaunch the tab said so and refused the file.
- Not done, by the owner's decision: a report to Apple, and pdf.js in a
  WKWebView (its trade-offs are in engine.md).

## M2: the app's own fetches read whole bodies

- **`CappedFetch`** in BrowserCore, one helper for every app-side fetch:
  a declared length over the cap is refused before the body, a body
  without one is cancelled once it passes the cap, `keepPrefix` keeps the
  playlist sniff's first 1 KB, the caller's redirect rule passes through.
- **Every session** sets `timeoutIntervalForResource`
  (`browserEphemeral(resourceTimeout:)`, now in BrowserCore).
- **The fetches found:** site icons and favourite icons and manifests,
  the Now Playing image, subtitles (no cap before; now 2 MB), the
  playlist sniff, the redirect probe (no body; only the timeout),
  search suggestions, the update check, block lists and catalogs,
  userscript and extension installs, `GM_xmlhttpRequest` and an
  extension's background `fetch`. The Top Shelf extension fetches
  nothing; a PDF link's file is WebKit's download.

## Checked

- BrowserCore, `mise run test:only -- 'PDF|AutomaticRedirects|CappedFetch|RedirectGuard'`:
  49 tests in 9 suites, all passing (new: `PDFStructureTests`,
  `PDFOpeningTests`, `CappedFetchTests`, the user-started load in
  `AutomaticRedirectsTests`).
- `PDFReaderTests` in the tvOS 27.2 simulator: 8 of 8 (new: the screen
  after a click, the page's own PDF with Back focused, the page cap, the
  crafted file's refusal, the crash marker across a relaunch).
- The fetches changed: `UpdateCheckTests` (4 of 4) and `PlaybackHardening`'s
  subtitle and redirect tests (`testSubtitleDelayMovesTheShownCue`,
  `testChosenSubtitleLanguageIsRemembered`,
  `testRedirectToAnotherHostDropsTheReferer`,
  `testRedirectWithinTheHostKeepsTheReferer`, 4 of 4).
- By hand in the simulator: a private tab's PDF left `tmp/PDFs/` empty
  while its Open PDF screen showed, opened from memory, left no marker,
  and the log named no address; a normal tab's page fetched its touch icon
  through `CappedFetch` into `Caches/Favicons`.
- A Debug simulator build and `mise run lint` pass.

## Not verified

- The Apple TV (device checklist 71): the screen's focus, the crafted
  files' refusal, a large document's drawing time.
- A crash while drawing a page after the first is not recorded by the
  marker.
- Block lists and the extension and userscript paths were not run by a UI
  test here; their fetch code changed only to go through `CappedFetch`.

## Commits

- `d4ea9fc9` fix(pdf): ask before CoreGraphics parses a PDF, and remember a crash
- `2a80e8c5` test(pdf): serve the crafted samples and check the Open PDF screen
- `79d3a194` fix(engine): stop the app's own fetches at their size caps
- `386c6697` docs(pdf): describe the Open PDF screen, the crash marker and the caps
- `e9686c66` docs(engine): describe the caps and timeouts of the app's own requests
