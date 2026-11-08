#!/usr/bin/env bun
// Builds the phone remote's loader (docs/remote.md) from Packages/BrowserCore/Loader/src:
//
//   mise run loader              write the built files
//   mise run loader -- --check   fail if the committed files differ from a fresh build (lint)
//
// loader.ts and loader.css go inline into loader.html, whose CSP allows exactly that script and
// that style by their SHA-256, plus the blob: script and style the loader makes from the TV's
// bundle. The same bytes go to the TV (BrowserRemote/Panel/loader.html, served at `/`) and to the
// public copy (Loader/site/index.html, with its service worker sw.js), so the two cannot drift.

import { createHash } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
const source = join(root, 'Packages/BrowserCore/Loader/src');
const outputs = {
  tv: join(root, 'Packages/BrowserCore/Sources/BrowserRemote/Panel/loader.html'),
  site: join(root, 'Packages/BrowserCore/Loader/site/index.html'),
  worker: join(root, 'Packages/BrowserCore/Loader/site/sw.js'),
};
const check = process.argv.includes('--check');

async function bundle(entry: string): Promise<string> {
  const result = await Bun.build({ entrypoints: [join(source, entry)], minify: true, target: 'browser', format: 'iife' });
  if (!result.success) throw new Error(result.logs.map(String).join('\n'));
  return (await result.outputs[0].text()).trim();
}

const sha256 = (text: string) => `'sha256-${createHash('sha256').update(text, 'utf8').digest('base64')}'`;

const script = await bundle('loader.ts');
const style = await bundle('loader.css');
const worker = await bundle('sw.ts');
for (const [name, text, tag] of [['loader.ts', script, 'script'], ['loader.css', style, 'style']]) {
  if (text.toLowerCase().includes(`</${tag}`)) throw new Error(`${name} must not contain </${tag}`);
}
// The meta CSP covers both copies: on the TV's, its own header (LoaderPage.contentSecurityPolicy)
// narrows connect-src to that TV; on the public one, connect-src must allow https: for any TV's
// address (WebTransport) and ws: for the TV's own copy's WebSocket.
const csp = [
  "default-src 'none'",
  `script-src ${sha256(script)} blob:`,
  `style-src ${sha256(style)} blob:`,
  'img-src data:',
  "connect-src 'self' https: ws:",
  "worker-src 'self'",
  "base-uri 'none'",
  "form-action 'none'",
].join('; ');
const template = readFileSync(join(source, 'loader.html'), 'utf8');
const html = template
  .replace('<!doctype html>\n', '<!doctype html>\n<!-- Built by scripts/remote/loader.mts from Packages/BrowserCore/Loader/src. Do not edit. -->\n')
  .replace('%CSP%', csp)
  .replace('%STYLE%', () => style)
  .replace('%SCRIPT%', () => script);
const files: [string, string][] = [
  [outputs.tv, html],
  [outputs.site, html],
  [outputs.worker, `// Built by scripts/remote/loader.mts from Packages/BrowserCore/Loader/src/sw.ts. Do not edit.\n${worker}\n`],
];

if (check) {
  const stale = files.filter(([path, text]) => !existsSync(path) || readFileSync(path, 'utf8') !== text);
  for (const [path] of stale) console.error(`stale: ${path.slice(root.length + 1)} (run: mise run loader)`);
  process.exit(stale.length ? 1 : 0);
}
for (const [path, text] of files) writeFileSync(path, text);
console.log(`loader.html: ${Buffer.byteLength(html)} bytes (script ${Buffer.byteLength(script)}, style ${Buffer.byteLength(style)}); sw.js: ${Buffer.byteLength(worker)} bytes`);
