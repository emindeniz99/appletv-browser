# A malformed PDF stopped the app inside CoreGraphics

Status: fixed (776568ac)

Found on 2026-11-15, first while the PDF reader was built
([`roadmap/done/2026-11-15-pdf-reader.md`](../roadmap/done/2026-11-15-pdf-reader.md)),
then by the publishing scan before the repository goes public, which rated
it HIGH (finding S4).

The reader drew pages with CoreGraphics in the app's own process. In the
tvOS 27.2 simulator `CGPDFDocumentCreateWithProvider` stopped the app with
`EXC_BAD_ACCESS` and "possible pointer authentication failure" for a file
it could not make a document of, where macOS answers nil: a `%PDF-` header
and a line of text, a header and zeros, a trailer with no root. A pointer
authentication failure points at memory used wrongly, not a clean refusal,
and it happened in the process that holds every profile's cookies and the
phone remote's keys. The guard put in front of it, `PDFResponse.namesCatalog`,
looked for the words `/Root` or `/Catalog` anywhere in the file, comments
included, so the scan's crafted file (`%PDF-1.4`, a line `%/Root`, junk)
got past it and crashed the app. Any page could send the tab to such a file.

Cause: a PDF from any site was parsed by a C parser in the app's process,
and the only check looked for words, not structure. A better check would
still have left the parser exposed to a file crafted to pass it.

Fix: the reader no longer parses anything in the app. Mozilla's PDF.js
draws the document in a web view of the reader's own, so the file is parsed
in WebKit's web content process, which is sandboxed and holds none of the
app's data; a bug there is script in a page that can reach no network
(its policy and a content rule list) or that process ending, which the
reader answers with "Can't Open This PDF" ([`engine.md`](../engine.md#pdfs)).
CoreGraphics' drawing and `namesCatalog` are gone, and so are the
stopgaps of [`2026-11-15-pdf-reaches-coregraphics-unasked.md`](2026-11-15-pdf-reaches-coregraphics-unasked.md)
that only made sense with CoreGraphics in the app (the Open PDF screen,
the crash marker and `PDFStructure`); its caps stayed. The class, a file from a
site parsed by native code in the app's process, is checked by the five
files the test server serves (`/pdf/broken.pdf`, `zeros.pdf`, `no-root.pdf`,
`comment-root.pdf`, `comment-catalog.pdf`): `PDFReaderTests.testFilesThatStoppedTheAppEndInCantOpen`
opens each one and expects the message with the app still running. PDF.js
answers each with `InvalidPDFException: Invalid PDF structure.`

Not reported to Apple (owner, 2026-11-15).
