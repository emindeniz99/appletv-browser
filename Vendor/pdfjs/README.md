# PDF.js (npm, installed at build time)

Mozilla's PDF.js, the PDF reader's engine
([`docs/engine.md`](../../docs/engine.md#pdfs)), from the npm package
[`pdfjs-dist`](https://www.npmjs.com/package/pdfjs-dist) 6.5.438
(published 2026-11-01, with npm's provenance attestation). Licence:
Apache-2.0, with the parts listed in
[`THIRD_PARTY_NOTICES.md`](../../THIRD_PARTY_NOTICES.md).

Nothing of it is in the repository. This folder holds only:

- `package.json`: the one dependency, at an exact version.
- `bun.lock`: the version and npm's SHA-512 integrity hash, which
  `bun install --frozen-lockfile` checks.
- `bunfig.toml`: as the other packages here (releases seven days old,
  no install scripts, exact versions), and optional packages off, so
  `@napi-rs/canvas` and its native builds for Node never come in.

`mise run pdfjs` installs it into `node_modules/` (git ignores it) and runs
`scripts/pdfjs/bundle.mts`, which copies what the reader's page loads into
`Browser/Resources/PDFjs.bundle` (git ignores that too), byte for byte:
`build/pdf.min.mjs`, `build/pdf.worker.min.mjs`, `cmaps/`,
`standard_fonts/`, `wasm/` (without the JavaScript fallbacks and QuickJS)
and `iccs/`, with the licences. `scripts/xcodebuild.sh` runs it before
every build, and the app target's "Check PDF.js" phase stops a build whose
copy is missing or of another version.

## Updating

Dependabot (`.github/dependabot.yml`) opens a pull request for a release
seven days after it is published; it merges through `mise run gate`
([`CONTRIBUTING.md`](../../CONTRIBUTING.md#dependencies)). By hand: set the
version in `package.json`, run `bun install --cwd Vendor/pdfjs` through
`mise exec`, then `mise run pdfjs`, and run `PDFReaderTests`. Read the
release notes: the reader's page (`Browser/Resources/PDFViewer`) calls
PDF.js's API directly (`getDocument`, `getPage`, `render`,
`getTextContent`).

## What was checked

Not read line by line: the two scripts are 1.7 MB of minified code. Checked
on 2026-11-15, in 6.5.438: no `eval(` and no `new Function` in either file
(the one match, `new FunctionBasedShading`, is a class); no `WebSocket`,
`importScripts`, `sendBeacon`, `EventSource`, `document.cookie`,
`localStorage` or `indexedDB`; `fetch` and `XMLHttpRequest` are its loaders
for the document, the CMaps, the fonts and the WebAssembly files, which the
reader points at its own `wbpdf:` scheme. The reader's policy and rule list
block any other request ([`docs/engine.md`](../../docs/engine.md#pdfs)).
The engine comparison is
[`docs/research/2026-11-15-pdf-engines.md`](../../docs/research/2026-11-15-pdf-engines.md).
