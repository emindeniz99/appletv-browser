# A page could hand a crafted PDF to CoreGraphics without a click

Status: fixed (d4ea9fc9)

Found on 2026-11-15 by the publishing scan before the repository goes
public (finding S4). Any main-frame navigation to a PDF, a page's timer
included, downloaded the file and opened the reader at once, and the
reader called `CGPDFDocumentCreateWithProvider` in the app's own process.
In the tvOS 27.2 simulator that call stops the app for a file it cannot
make a document of: `EXC_BAD_ACCESS` with `objc_msgSend` inside
CoreGraphics and "possible pointer authentication failure", which points
at memory used wrongly rather than a clean refusal. The only guard,
`PDFResponse.namesCatalog`, searched the whole file for `/Root` or
`/Catalog`, comments included, so `%PDF-1.4`, a line `%/Root` and junk got
past it and crashed the app (reproduced: `PDFReaderTests`'
`testAPDFThatStoppedTheAppIsNotOpenedAgain`, crash report in
`CGPDFDocumentCreateWithProvider` from `PDFReaderViewController.viewDidLoad`).
A page that sent itself to such a file, restored at launch, could have
held the app in a crash loop.

Cause: the reader opened on the response alone, and the check looked for
words, not structure.

Fix (docs/engine.md, PDFs):

- A PDF arrives as the Open PDF screen, naming the file, its host and its
  size; CoreGraphics reads nothing until the user chooses Open PDF. Back is
  focused when the page sent itself to the PDF
  (`RedirectGuard.loadIsUserStarted`).
- A crash marker written before CoreGraphics parses the file and removed
  after the first page draws: after a crash, that tab says so and does not
  open the document again.
- The size cap went from 100 MB to 30 MB, and a 1,000-page cap came in.
- `PDFStructure.check` replaced the word search: it skips comments, strings
  and streams and wants `startxref`, a trailer, a root reference and the
  catalog object. It filters broken files; a crafted file with a real
  structure still passes it, which the screen and the marker answer.
- A private tab's file is read into memory and removed from `tmp/PDFs/`
  before the screen shows.

Not reported to Apple (owner, 2026-11-15).

Later the same day the reader moved to PDF.js, which parses the file in
WebKit's sandboxed web content process
([`2026-11-15-pdf-parsed-in-app-process.md`](2026-11-15-pdf-parsed-in-app-process.md)).
A crash there ends only the reader, so the Open PDF screen, the crash
marker and `PDFStructure` went with the merge of this fix into
`feat/pdfjs-reader` (owner's decision). The 30 MB and 1,000-page caps and
a private tab's file kept in memory stayed.
