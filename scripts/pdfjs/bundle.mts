#!/usr/bin/env bun
// Copies the parts of PDF.js the PDF reader's viewer page loads (docs/engine.md, PDFs) from the
// installed package into Browser/Resources/PDFjs.bundle, which git ignores and the app bundles
// as one folder:
//
//   mise run pdfjs      install Vendor/pdfjs from its bun.lock, then run this
//
// The package comes from npm through Vendor/pdfjs/bun.lock (`bun install --frozen-lockfile`
// checks each file against the lock's integrity hash). Only what the viewer needs is copied: the
// display layer and its worker, the CMaps and standard fonts for fonts a PDF does not embed, the
// WebAssembly image and colour decoders, the colour profile, and the licences. Never the
// scripting sandbox (pdf.sandbox.mjs, QuickJS): the viewer runs no PDF JavaScript.
//
// A marker file named after the version (`pdfjs-dist@<version>`) lets the app target's "Check
// PDF.js" build phase compare it with Vendor/pdfjs/package.json by name alone (Xcode's script
// sandbox lets a phase see that a file exists, but read only its declared inputs), so a build
// after an update without this step stops.

import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
const pkg = join(root, 'Vendor/pdfjs/node_modules/pdfjs-dist');
const output = join(root, 'Browser/Resources/PDFjs.bundle');

if (!existsSync(join(pkg, 'package.json'))) {
  throw new Error('pdfjs-dist is not installed: run `mise run pdfjs`, which installs it first');
}
const wanted = JSON.parse(readFileSync(join(root, 'Vendor/pdfjs/package.json'), 'utf8')).dependencies['pdfjs-dist'];
const installed = JSON.parse(readFileSync(join(pkg, 'package.json'), 'utf8')).version;
if (installed !== wanted) {
  throw new Error(`pdfjs-dist ${installed} is installed but Vendor/pdfjs/package.json asks for ${wanted}`);
}

/** Every file of `folder` whose name `keep` accepts, by its path in the package. */
function files(folder: string, keep: (name: string) => boolean = () => true): string[] {
  return readdirSync(join(pkg, folder)).filter(keep).map((name) => `${folder}/${name}`);
}

const copies = [
  'LICENSE',
  'build/pdf.min.mjs',
  'build/pdf.worker.min.mjs',
  ...files('cmaps'),
  ...files('standard_fonts'),
  ...files('iccs'),
  // The decoders the worker loads only for a file that needs them, and their licences. Not the
  // JavaScript fallbacks for a WebKit without WebAssembly, nor QuickJS (scripting).
  ...files('wasm', (name) => !name.includes('_nowasm_fallback') && !/quickjs/i.test(name)),
];

rmSync(output, { recursive: true, force: true });
for (const path of copies) {
  mkdirSync(dirname(join(output, path)), { recursive: true });
  cpSync(join(pkg, path), join(output, path));
}
writeFileSync(join(output, `pdfjs-dist@${installed}`), '');
console.log(`PDF.js ${installed}: ${copies.length} files in Browser/Resources/PDFjs.bundle`);
