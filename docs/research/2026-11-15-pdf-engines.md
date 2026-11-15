# Which PDF engine replaces CoreGraphics (2026-11-15)

Today the app downloads a PDF and draws it with CoreGraphics in its own
process ([`engine.md`](../engine.md#pdfs)). The pre-public scan found that a
malformed PDF stops CoreGraphics with a pointer authentication failure,
which points at memory corruption. The app's process holds every profile's
cookies and the phone remote's keys. Drawing the PDF in a `WKWebView` moves
the parsing into WebKit's web content process, which is sandboxed and holds
none of that.

The owner's terms (2026-11-15): a proven JavaScript library, fetched by the
app from cdnjs or jsDelivr, its newest release at least 7 days old, checked
for integrity and kept as a cached copy. AGPL is acceptable.

No app code changed. A throwaway harness outside the repository loaded each
engine in the app's web view and drew three generated PDFs. Measured in the
Apple TV 4K (2nd generation) simulator, tvOS 27.2, with a Debug build of
main at `03b06c72`.

## The recommendation, ranked

1. **PDF.js (`pdfjs-dist` 6.5.438).** The smallest download (448 KB
   compressed for the core), the lowest peak memory on the 300-page file at
   4K height (213 MB in the web content process, against 304 MB and
   368 MB), and page turns as fast as the others (median 20 ms per page at
   4K, against 29 ms and 35 ms). Apache-2.0. Published on both CDNs.
   Mozilla ships it as Firefox's PDF viewer and releases monthly. Its npm
   package carries a provenance attestation. Release 4.2.67 removed `eval`
   from the font loader, and 6.5.438's builds contain no `new Function`,
   no `eval(` and no `isEvalSupported` option. Weak spots: opening takes 95 to 246 ms (the
   worker's round trip), against 4 to 16 ms; scanned pages draw at about
   half the others' speed (100 ms against 42 to 50 ms a page); search over
   300 pages took 0.4 to 1.4 s, against 0.3 to 0.5 s.
2. **EmbedPDF (`@embedpdf/pdfium` 2.15.1).** PDFium, Chrome's engine,
   compiled to WebAssembly. The fastest at the screen's own size (median
   14 ms a page), Chrome's rendering, MIT with PDFium under Apache-2.0. But
   it downloads 2.1 MB, peaked at 304 to 329 MB at 4K, is on jsDelivr only,
   and the project is 22 months old with one main maintainer (3,063 of the
   contributions; next is 112, a bot). It builds its own PDFium fork, and
   how quickly that fork takes Chrome's security fixes is not documented.
   PDFium is C++, so a parser bug is memory corruption inside the
   WebAssembly heap.
3. **mupdf.js (`mupdf` 1.28.1).** Good rendering and the fastest open and
   search, but the largest download (4.6 MB compressed, a 10.4 MB
   WebAssembly file) and the highest peak memory (359 to 368 MB at 4K). On
   jsDelivr only. MuPDF is C, with a heap overflow CVE in 2026
   (CVE-2026-3308, versions up to 1.27.0). AGPL-3.0 is fine here (see
   below); size and memory are what rank it last.

All three drew every page of every test file, found the search word on the
right page, and turned each malformed file into an error the page could
catch. None of them crashed the web content process.

## The licence answer

- **PDF.js: Apache-2.0.** Apache-2.0 code may be combined with GPL-3.0
  code ([FSF licence list](https://www.gnu.org/licenses/license-list.html#apache2)),
  so it fits the built app as it is. Its WebAssembly decoders carry BSD-2
  (OpenJPEG), BSD-3 (PDFium's JBIG2), MIT (qcms, QuickJS) and Apache-2.0
  notices. Each needs a row in `THIRD_PARTY_NOTICES.md`.
- **EmbedPDF: MIT, with PDFium under Apache-2.0.** The same answer.
- **mupdf.js: AGPL-3.0-or-later.** It is acceptable. GPL-3.0 section 13
  and AGPL-3.0 section 13 explicitly allow combining the two
  ([GPL-3.0](https://www.gnu.org/licenses/gpl-3.0.html#section13),
  [AGPL-3.0](https://www.gnu.org/licenses/agpl-3.0.html#section13)).
  Someone who builds this open-source app from source onto their own Apple
  TV distributes nothing and offers no network service to anyone else, so
  the licence asks nothing of them. Anyone who hands the app on must offer
  the whole source, which the GPL-3.0 parts already require. The
  repository's own code stays MIT; only a built app that contains or loads
  mupdf.js is AGPL as a whole. Fetching it at run time does not change
  this, and does not make it worse.

## What the web view allows

A probe page in the app's web view (a normal page from a local server)
showed:

| Check | Result |
| --- | --- |
| `WebAssembly` | runs; `compileStreaming` of a cross-origin `.wasm` from jsDelivr works; a memory grown to 1,016 MB was allowed |
| Classic `Worker` (same origin) | runs, and runs WebAssembly inside |
| Module `Worker` from a `blob:` URL | runs; it can `import()` PDF.js's worker from jsDelivr (PDF.js does exactly this for a cross-origin worker) |
| `Worker` from a cross-origin URL | refused, as in any browser |
| `OffscreenCanvas` | present |
| `fetch(…, { integrity })` | a right SHA-256 loads; a wrong one fails with `TypeError: Load failed` |
| Newer JavaScript (`Promise.withResolvers`, `Uint8Array.fromBase64`, `Math.sumPrecise`, `Float16Array`, iterator helpers) | all present |

So Workers and WebAssembly both work in the web view the app loads through
private API. Not checked: a worker loaded from a custom URL scheme served by
a `WKURLSchemeHandler`.

## Measurements

**Setup.** One run per row unless a range is given. Each run relaunched the
app on a fresh private tab, so every run started a new web content process
with an empty HTTP cache. The PDF came from a local server; the engine came
from jsDelivr unless marked "local copy". Memory is `footprint`'s
phys_footprint of the `com.apple.WebKit.WebContent` process (peak sampled
every 0.25 s, and 1.5 s after the last page), plus the WebKit GPU process,
where canvas drawing lands. An empty page's web content process was 63 MB
(76 MB peak). The Mac's load average was between 25 and 790 during the
runs, from other agents' builds and tests, so times vary by tens of
percent between runs. Times come from the Mac's CPU through the simulator;
an Apple TV is slower, by a factor not measured here.

**Page sizes.** The web view reported 1097 x 617 CSS pixels at a device
pixel ratio of 2. "Screen" draws each page fitted to 1,234 pixels high;
"4K" draws it fitted to 2,160 pixels high, as on a 4K TV. A page's time
ends when its pixels can be read back (`getImageData`), so PDF.js's canvas
drawing in the GPU process is counted.

**The files**, generated for this test:

- `text.pdf`: 6 A4 pages printed by Chrome from HTML. Embedded fonts (sans,
  serif, monospace, Turkish letters, 7 pt text), a table, and vector charts
  with 0.3 pt lines, a dashed circle and a gradient at 15% opacity.
  194 KB.
- `long.pdf`: the same page 300 times with different text and charts.
  5.9 MB.
- `scan.pdf`: 12 pages, each one JPEG of a page at 200 dpi (slightly turned,
  blurred, grey paper), no text layer. 6.5 MB.
- Three malformed files of the kinds that stopped CoreGraphics: a `%PDF-`
  header and a line of text, a header and zeros, a trailer with no root.

### The 300-page document

| | PDF.js | EmbedPDF | mupdf.js |
| --- | ---: | ---: | ---: |
| Engine loaded from jsDelivr | 225 to 573 ms | 445 to 661 ms | 363 to 1,075 ms |
| Open | 159 to 246 ms | 11 to 16 ms | 8 to 10 ms |
| First page on screen, from the page's start (screen) | 647 to 966 ms | 723 to 971 ms | 1,314 to 1,625 ms |
| Page turn, screen: median / p95 | 17 / 33 ms | 14 / 22 ms | 16 / 22 ms |
| Page turn, 4K: median / p95 | 20 / 46 ms | 29 / 37 ms | 35 / 41 ms |
| All 300 pages, 4K | 7.3 s | 9.0 s | 10.5 s |
| Page 1 at twice the fitted size (zoom), 4K | 35 ms | 149 ms | 183 ms |
| Search for one word in all 300 pages | 429 to 1,379 ms | 450 to 502 ms | 313 to 327 ms |
| Web content process, peak, screen | 184 to 213 MB | 188 to 207 MB | 227 MB |
| Web content process, peak, 4K | 195 to 213 MB | 304 to 329 MB | 359 to 368 MB |
| Web content process after, document open, 4K | 188 to 201 MB | 179 to 181 MB | 232 to 233 MB |
| GPU process, peak, 4K | 66 MB | 56 MB | 62 MB |

The search found page 250, and only page 250, in every engine.

### The scanned document (12 pages)

| | PDF.js | EmbedPDF | mupdf.js |
| --- | ---: | ---: | ---: |
| Page turn, screen: median | 100 ms | 42 ms | 50 ms |
| Page turn, 4K: median | 107 ms | 60 ms | 76 ms |
| Web content process, peak, 4K | 257 MB | 342 MB | 302 MB |

These scan runs predate the read-back at the end of each page, so PDF.js's
times here may be a little low. No engine finds text in a scan; none does
OCR.

### The text document and a cached copy

With the engine served from a local copy (as the app would serve its cached
one), engine load took 67 ms for PDF.js, 172 to 415 ms for mupdf.js (it
compiles 10.4 MB of WebAssembly) and 703 ms for EmbedPDF (one run, at a
load average near 240). The first page was on screen 526 to 2,190 ms after
the page started, PDF.js at 646 ms.

### Rendering quality

The three drew the text page alike at screen size: the same glyph shapes,
Turkish letters, 7 pt text readable, the 0.3 pt grid lines and the
gradient. PDFium draws text slightly lighter and snaps thin table borders
to whole pixels, so they look a little heavier. mupdf.js and PDF.js look
almost identical. The scanned pages looked the same in all three. (A first
mupdf.js run showed the gradient grey: the harness had drawn mupdf's
transparent pixmap as if it were not premultiplied. Drawing onto white
fixed it; it was not mupdf's fault.)

### Malformed files

| File | PDF.js | EmbedPDF | mupdf.js |
| --- | --- | --- | --- |
| Header and text | `InvalidPDFException: Invalid PDF structure.` | `PDFium error 3` (format) | `no objects found` |
| Header and zeros | the same | the same | the same |
| Trailer, no root | the same | the same | opens with 0 pages; page 1 throws `invalid page number` |

The web content process stayed up in all nine.

## Download and the CDNs

Sizes are as jsDelivr sent them with `Accept-Encoding: br, gzip`.

| Engine | Files the app needs | Compressed | On disk |
| --- | --- | ---: | ---: |
| PDF.js 6.5.438 | `build/pdf.min.mjs`, `build/pdf.worker.min.mjs` | 448 KB | 1.75 MB |
| | optional decoders in `wasm/`: `openjpeg.wasm` (JPEG 2000), `jbig2.wasm`, `qcms_bg.wasm` (colour profiles), loaded only when a file needs them | 121 KB | 0.42 MB |
| | `cmaps/`, `standard_fonts/`: one small file each, fetched only for a font the PDF does not embed | on demand | 1.97 MB in all |
| EmbedPDF 2.15.1 | `dist/index.browser.js`, `dist/pdfium.wasm` | 2.12 MB | 4.94 MB |
| mupdf.js 1.28.1 | `dist/mupdf.js`, `dist/mupdf-wasm.js`, `dist/mupdf-wasm.wasm` | 4.66 MB | 10.54 MB |

- **jsDelivr** serves all three from npm
  (`https://cdn.jsdelivr.net/npm/<package>@<version>/<file>`), with
  `Access-Control-Allow-Origin: *` and immutable caching. Its data API
  (`https://data.jsdelivr.com/v1/packages/npm/<package>@<version>?structure=flat`)
  lists each file's SHA-256 in base64, ready for an integrity check. The
  files used in the test matched those hashes.
- **cdnjs** has PDF.js 6.5.438 (`pdf.min.mjs`, `pdf.worker.min.mjs`, the
  viewer's CSS and module), but not `wasm/`, `cmaps/` or
  `standard_fonts/`, and its API gives an SRI hash only for the CSS. It has
  neither mupdf.js nor EmbedPDF (its API answers 404 for both). So jsDelivr
  is the one CDN that serves every candidate in full.
- **Release age**, on 2026-11-15: `pdfjs-dist` 6.5.438 is from 2026-11-01;
  `@embedpdf/pdfium` 2.15.1 from 2026-09-16; `mupdf` 1.28.6 is from
  2026-11-09, under seven days, so 1.28.1 (2026-09-06) was used.

**Fetching, checking and caching**, for the design: the app fetches the
files itself, checks each one's SHA-256, keeps them in `Library/Caches`
(fetching again if tvOS purges them) and serves them to the viewer page
through a URL scheme handler, so the page never loads code from the
network. Where the expected hash comes from is the real choice. A hash
pinned in the app's source, bumped by a script that picks the newest
release at least 7 days old, protects against a changed file on the CDN.
A hash read from jsDelivr's API at run time, as "no review step" suggests,
only protects against a damaged transfer, because the same operator serves
the file and its hash. A run-time check against a second operator would
fetch the npm tarball from `registry.npmjs.org`, check its signed
`dist.integrity` and unpack it, which is more work for the app. Not built
or measured here.

## Each engine

### PDF.js

- **Maintenance.** Mozilla, the PDF viewer in Firefox, 54,000 GitHub stars,
  a release roughly every month (5.6 in March 2026 to 6.5 on 2026-11-01).
  The npm package has a provenance attestation.
- **Security history.** PDF.js is JavaScript, so its bugs are code
  injection into the hosting page, not memory corruption. Its C parts
  (the JPEG 2000, JBIG2, colour and QuickJS decoders) run as WebAssembly.
  - CVE-2024-4367 (GHSA-wgrm-67xf-hhpq): a font's `FontMatrix` went
    unquoted into JavaScript that PDF.js built with `new Function` to draw
    glyphs, so a crafted PDF ran script in the hosting page. Fixed in
    4.2.67 (2024-04-29). The fix, pull request 18015, removed `eval` from
    the font loader: the worker now sends glyph drawing commands to the
    main thread as data. The `isEvalSupported` option that had been the
    workaround is gone from 6.5.438, and its builds contain no
    `new Function` and no `eval(`.
  - CVE-2026-16633 (GHSA-hq66-cqwq-w95j, published 2026-08-06): a
    malicious PDF ran script in the hosting page when the viewer's
    document scripting (`enableScripting`) was on. Versions 5.6.83 to
    before 6.2.108; fixed in 6.2.108. The harness used only the core API
    and never turned scripting on. The app should not either.
  - CVE-2018-5158: PostScript functions injected into generated code;
    fixed in 2018.
- **Worker and WebAssembly.** It wants a worker; with a cross-origin
  `workerSrc` it wraps the import in a `blob:` module worker, which works
  here. A served copy can be same-origin, or the page can make the worker
  and pass it as `workerPort`. WebAssembly only for the optional decoders.
- **On the TV.** One page per canvas, drawn by the platform's canvas.
  The arrow keys can stay native: the reader asks the page for the next
  page with `evaluateJavaScript`. Zoom redraws at twice the size (35 ms at
  4K). Text comes with positions (`getTextContent`), and `pdf_viewer.mjs`
  has a text layer and a find controller for highlighting, if search on a
  TV keyboard is ever worth it.

### EmbedPDF

- **What it is.** A viewer project (`embedpdf/embed-pdf-viewer`, started
  2025-01-18, 4,641 stars, 273 open issues) whose `@embedpdf/pdfium`
  package is PDFium compiled with Emscripten. The test used that package's
  raw PDFium calls (`FPDF_LoadMemDocument`, `FPDF_RenderPageBitmap`,
  `FPDFText_FindStart`); the project's higher-level `@embedpdf/engines`
  adds a worker wrapper (another 95 KB compressed).
- **Maturity.** Releases are frequent (2.13 to 2.15.1 between April and
  September 2026), but the work is mostly one person's. The PDFium fork was
  private at launch and made public in September 2025 after issue 90 asked
  for its source. Which PDFium revision 2.15.1 is built from was not
  checked.
- **Security.** PDFium is fuzzed and patched continuously by Chrome, which
  is in its favour, but only if the fork keeps up. A bug is memory
  corruption in the WebAssembly heap; that stays inside the sandboxed web
  content process, as with the other two.
- **Worker and WebAssembly.** WebAssembly always. It ran on the main thread
  in the test; a real viewer would put it in a worker (works, see the
  probe).

### mupdf.js

- **What it is.** Artifex's official WebAssembly build of MuPDF
  (`ArtifexSoftware/mupdf.js`, 614 stars, last push 2026-07-01). MuPDF
  itself is decades old and widely used. npm releases came 2026-01-06,
  06-29, 09-06 and 11-09.
- **Security.** MuPDF is C. CVE-2026-3308 (CERT VU#951662, 2026-04-02): an
  integer overflow in `pdf_load_image_imp` led to heap writes out of
  bounds, in versions up to 1.27.0. 1.28.1 is past that range.
- **Licence.** AGPL-3.0-or-later or a commercial licence from Artifex. See
  the licence answer above.
- **Worker and WebAssembly.** WebAssembly always (10.4 MB), main thread in
  the test, a worker in a real viewer.

## Dropped

- **WebKit's own PDF display.** On tvOS 27.2 a PDF in the web view stays
  blank ([`engine.md`](../engine.md#pdfs)). WebKit's built-in PDF.js
  viewer (the one Linux ports use) is not in the tvOS 27.2 runtime: its
  `WebCore.framework` has no `pdfjs` resources.
- **PDFKit.** Its `PDFView` stops the app on tvOS
  ([`roadmap/done/2026-11-15-pdf-reader.md`](../roadmap/done/2026-11-15-pdf-reader.md)),
  and it would parse in the app's process anyway.
- **Commercial web SDKs** (Nutrient, formerly PSPDFKit; Apryse WebViewer;
  Foxit): closed source, licence keys, not on cdnjs or jsDelivr as
  ready-made engines.
- **`@hyzyla/pdfium`**: another PDFium WebAssembly build (MIT, 3.0.0 of
  2026-10-10). The same engine as EmbedPDF with a smaller project behind
  it.
- **Wrappers around PDF.js** (react-pdf, ngx-extended-pdf-viewer,
  PDFObject): they add a framework or embed the browser's own viewer.
  ngx-extended-pdf-viewer carries its own PDF.js fork, which had its own
  advisory for CVE-2026-16633 (GHSA-w9hm-4m3m-fxmm), a reason to take
  PDF.js directly.
- **pdf-lib, jsPDF, pdfmake**: they create or edit PDFs; they do not draw
  them.
- **hayro** (a Rust PDF renderer that builds to WebAssembly): not
  evaluated; it is young, and not one of the proven libraries asked for.

## Not verified

- **The Apple TV.** Speed (the simulator runs on the Mac's CPU), the web
  content process's memory limit on the TV, and reaching jsDelivr from the
  TV's network. These decide whether 4K drawing of large scans is
  comfortable; they need a run on the TV.
- **tvOS 26.** No runtime on this Mac.
- **The design's own parts:** a worker or module loaded from a custom URL
  scheme (`WKURLSchemeHandler`), a Content Security Policy without
  `unsafe-eval` on the viewer page (PDF.js 6.5 should need no `eval`),
  and fetching the cached copy natively.
- **Other kinds of PDF:** encrypted files, forms, annotations, JPEG 2000
  and JBIG2 images, fonts the file does not embed (CJK above all), and
  real scans (often black-and-white CCITT or JBIG2, not JPEG).
- **Repeat runs.** One or two runs per cell, at load averages from 25 to
  790; the ranges above are what was seen, not a distribution.
- **cdnjs.** Its file list was read from its API; the test loaded every
  engine from jsDelivr.
- **EmbedPDF's PDFium revision** and how fast its fork takes upstream
  fixes.

## Sources

- PDF.js: <https://github.com/mozilla/pdf.js>,
  <https://www.npmjs.com/package/pdfjs-dist>,
  <https://www.jsdelivr.com/package/npm/pdfjs-dist>,
  <https://cdnjs.com/libraries/pdf.js>
- CVE-2024-4367: <https://codeanlabs.com/blog/research/cve-2024-4367-arbitrary-js-execution-in-pdf-js/>,
  <https://github.com/advisories/GHSA-wgrm-67xf-hhpq>,
  <https://github.com/mozilla/pdf.js/pull/18015>
- CVE-2026-16633: <https://github.com/mozilla/pdf.js/security/advisories/GHSA-hq66-cqwq-w95j>,
  <https://osv.dev/vulnerability/GHSA-hq66-cqwq-w95j>,
  <https://advisories.gitlab.com/npm/ngx-extended-pdf-viewer/GHSA-w9hm-4m3m-fxmm/>
- EmbedPDF: <https://github.com/embedpdf/embed-pdf-viewer>,
  <https://github.com/embedpdf/embed-pdf-viewer/issues/90>,
  <https://www.embedpdf.com/docs/pdfium/introduction>,
  <https://www.npmjs.com/package/@embedpdf/pdfium>
- mupdf.js: <https://github.com/ArtifexSoftware/mupdf.js>,
  <https://www.npmjs.com/package/mupdf>, CVE-2026-3308:
  <https://kb.cert.org/vuls/id/951662>
- `@hyzyla/pdfium`: <https://www.npmjs.com/package/@hyzyla/pdfium>
- Licences: <https://www.gnu.org/licenses/gpl-3.0.html#section13>,
  <https://www.gnu.org/licenses/agpl-3.0.html#section13>,
  <https://www.gnu.org/licenses/license-list.html#apache2>
- jsDelivr's data API: <https://www.jsdelivr.com/docs/data.jsdelivr.com>;
  cdnjs's API: <https://cdnjs.com/api>
