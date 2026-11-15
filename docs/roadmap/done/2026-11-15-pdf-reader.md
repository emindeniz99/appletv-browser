# PDF reader

Candidate C47 from the
[comparison](../../research/2026-11-08-comparison.md#candidates), with the
probe that section 10 of
[`2026-11-14-tvos-26-27-apis.md`](../../research/2026-11-14-tvos-26-27-apis.md)
asked for first. Done on `feat/pdf-reader`. The rules are in
[`engine.md`](../../engine.md#pdfs) and
[`remote-controls.md`](../../remote-controls.md#in-the-pdf-reader).

## The probe

- **What the app showed.** A PDF link committed and showed a blank white
  page: `application/pdf` and an `application/octet-stream` file named
  `.pdf` alike. No download, no message (tvOS 27.2 simulator, main at
  `3feb4f6`).
- **PDFKit in this app.** The tvOS 27.2 SDK's headers declare PDFKit with
  macOS and iOS versions only, so nothing stops a tvOS build; only
  `PDFView.findInteraction` is marked unavailable on tvOS. The app's
  deployment target is tvOS 26.0. In the tvOS 27.2 simulator `PDFDocument`
  read the test file (five pages, its title, the first page's text) and
  `PDFPage.thumbnail` drew page 1. `PDFView` stopped the app as it was
  made: `-[PDFView initWithFrame:]` makes a `PDFViewController`, which
  sends `-[UIEditMenuInteraction initWithDelegate:]`, a selector tvOS's
  UIKit lacks (`NSInvalidArgumentException`, two crash reports).
- **Not run:** tvOS 26. This Mac has only the tvOS 27.2 simulator runtime
  and the Apple TV runs 27.2, so the floor is unchecked for this feature
  as for the rest of the app.
- **Also unavailable on tvOS:** text selection, find, the edit menu (the
  crash above), and so annotations and form filling through `PDFView`.
- **So:** `CGPDFDocument` drawing, as C47 planned. CoreGraphics' PDF
  drawing is documented on tvOS, and the app does not link PDFKit.
- **A second finding:** CoreGraphics on the tvOS 27.2 simulator stops the
  app (`EXC_BAD_ACCESS` in `CGPDFDocumentCreateWithProvider`, a pointer
  authentication failure) for a file it cannot make a document of, where
  macOS answers nil. Three such files crashed: a `%PDF-` header and a line
  of text, a header and zeros, a trailer with no root. A file cut before its
  cross-reference table, or with a wrong `startxref`, was rebuilt and
  opened. The reader now refuses a file that names no catalog
  (`PDFResponse.namesCatalog`) before CoreGraphics sees it. That keeps out
  the files seen; a crafted file could still reach the crash, so the TV
  needs the same check (device checklist 71).

## What was built

- **Which responses** (`PDFResponse` in BrowserCore): a main-frame
  response whose type says PDF, or a file type (or none) with a `.pdf`
  address or file name; a nameless file WebKit cannot show is read, and
  opens when its first 1,024 bytes hold `%PDF-`. Every file is read so
  before the reader opens. Subframes and pages stay WebKit's.
- **The download** is WebKit's own (`WKDownload` through the navigation
  response policy, `PDFDownload`): the site's cookies and the private
  store apply and nothing is requested twice. Two optional bridge parts,
  `WKNavigationResponse` and `WKDownload`; without them a PDF stays
  WebKit's blank page.
- **The cap**: 100 MB, refused before the bytes when declared, stopped at
  the cap when not. Reason: the TV keeps no files, tvOS may purge
  temporary files, and a larger file takes minutes on the TV's network.
- **The reader** (`PDFReaderViewController`) covers the page as the error
  screen does: one page fitted to the screen, the title and "Page N of M"
  in a capsule that fades after 6 s. Right and Down go forward, Left and
  Up back; Up at the first page raises the toolbar and Left there opens
  the sidebar. Select zooms to twice the fitted size; a swipe moves the
  zoomed page. Back returns to the page the link was on, with the
  highlight back on the link. Play/Pause raises the toolbar, which shows
  the document's address. The page's `/Rotate` is honoured.
- **The place** per document, for the session, in memory only
  (`PDFPlaces`; private tabs' in `PrivateSession`, normal tabs' emptied on
  a profile switch).
- **Files**: `tmp/PDFs/`, removed when the reader and the tab let go of
  them, and emptied at every launch.
- **Toasts** for a file that is not a PDF, one over the cap, a failed
  download, a locked PDF and one with no catalog or no pages. Strings in
  English and Turkish.
- **The phone remote** today: Back closes the reader, Menu raises the
  toolbar, Home leaves. Next and previous page were not added: the phone
  has no command a page turn fits, and a new one needs the panel, the
  protocol and an e2e run.
- **Test server**: `/pdf` (test page 47) makes its PDFs by hand, no
  library: by type, by name, sniffed, not a PDF, broken, behind the
  sign-in cookie, too large.

## Tests

- BrowserCore: `PDFResponseTests`, `PDFCatalogTests`, `PDFTitleTests`,
  `PDFPageTurnTests`, `PDFPageLayoutTests`, `PDFPlacesTests` (21 tests).
- UI: `PDFReaderTests` (4): a link opens the reader, the arrows turn
  pages, Back returns and the link reopens at the same page; Up at the
  first page raises the toolbar and Back returns to the reader; the
  members' document opens with the site's cookie; not a PDF and too large
  show their toasts.
- Also run, as the change touches Back, the toolbar and covers:
  `TabHistoryTests` (8) and `SidebarTests` (13), all passing; BrowserCore
  `BridgeCheck`, `NavigationTests`, `BackPress` and `PageFailure` with the
  PDF suites (85 tests). A Debug simulator build and `mise run lint` pass.
- By hand in the simulator: every link of `/pdf`, the toolbar's Back and
  Reload over the reader, the page menu's toast, and a private tab's file
  gone from `tmp/PDFs/` once the reader closed (the log named no address).

## Not verified

- The Apple TV (device checklist 71), tvOS 26, a long or scanned
  document's drawing time, a locked PDF, VoiceOver's announcement of the
  page, Light and Dark side by side on the TV.

## Commits

- `1b4fb7e3` feat(pdf): decide which responses open in a PDF reader
- `baf1a8b3` test(pdf): serve PDF links from the test server
- `90c27cab` feat(pdf): open PDF links in a native reader
- `3f773174` test(pdf): check the reader, its place, the cookie and the toasts
- `c4b3b19c` docs(pdf): describe the PDF reader and the PDFKit probe
