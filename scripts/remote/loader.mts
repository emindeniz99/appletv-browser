#!/usr/bin/env bun
// Builds the phone remote's loader (docs/remote.md) from Packages/BrowserCore/Loader/src, and the
// panel it runs from Packages/BrowserCore/PhonePanel (React, one JS and one CSS file):
//
//   mise run loader              write the built files
//   mise run loader -- --check   fail if the committed files differ from a fresh build (lint)
//
// loader.ts and loader.css go inline into loader.html, whose CSP allows exactly that script and
// that style by their SHA-256, plus the blob: script and style the loader makes from the TV's
// bundle. The same bytes go to the TV (BrowserRemote/Panel/loader.html, served at `/`) and to the
// public copy (Loader/site/index.html, with its service worker sw.js), so the two cannot drift.
//
// The panel goes to BrowserRemote/Panel/app.js and app.css, which the TV sends only inside a
// paired session (the bundle). The loader is built with the SHA-512 of that bundle (`PANEL_SHA512`,
// over `panelText` of the three files as the TV sends them) and runs no other panel on the secure
// transport (docs/design/2026-11-16-loader-transport-security.md), so the panel is built first. React is built for production (`process.env.NODE_ENV`); without it
// Bun bundles React's development build, about 200 KB more. The panel's packages come from
// PhonePanel/bun.lock (`bun install --frozen-lockfile`, which the mise task runs first).

import { createHash } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { panelText } from '../../Packages/BrowserCore/Loader/src/pairing.ts';

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
const source = join(root, 'Packages/BrowserCore/Loader/src');
const panel = join(root, 'Packages/BrowserCore/PhonePanel/src');
const outputs = {
  tv: join(root, 'Packages/BrowserCore/Sources/BrowserRemote/Panel/loader.html'),
  panelScript: join(root, 'Packages/BrowserCore/Sources/BrowserRemote/Panel/app.js'),
  panelStyle: join(root, 'Packages/BrowserCore/Sources/BrowserRemote/Panel/app.css'),
  panelMarkup: join(root, 'Packages/BrowserCore/Sources/BrowserRemote/Panel/panel.html'),
  site: join(root, 'Packages/BrowserCore/Loader/site/index.html'),
  worker: join(root, 'Packages/BrowserCore/Loader/site/sw.js'),
};
const check = process.argv.includes('--check');

// The npm packages with code in the last bundle built, by name (`bytesInOutput` above 0).
let bundledPackages: string[] = [];

async function bundle(entry: string, folder = source, define: Record<string, string> = {}): Promise<string> {
  const result = await Bun.build({
    entrypoints: [join(folder, entry)], minify: true, target: 'browser', format: 'iife',
    define: { 'process.env.NODE_ENV': '"production"', ...define }, metafile: true,
  });
  if (!result.success) throw new Error(result.logs.map(String).join('\n'));
  const names = new Set<string>();
  for (const output of Object.values(result.metafile?.outputs ?? {})) {
    for (const [path, input] of Object.entries(output.inputs)) {
      const name = path.match(/node_modules\/((?:@[^/]+\/)?[^/]+)\//)?.[1];
      if (name && input.bytesInOutput > 0) names.add(name);
    }
  }
  bundledPackages = [...names].sort();
  return (await result.outputs[0].text()).trim();
}

// app.js goes to every paired phone, so it names what it contains, and each of those packages,
// at the version bundled, must be in THIRD_PARTY_NOTICES.md (where their licence texts are): a
// new dependency or a version bump without its notice fails the build and `lint:loader`.
function panelBanner(packages: string[]): string {
  const notices = readFileSync(join(root, 'THIRD_PARTY_NOTICES.md'), 'utf8').toLowerCase().replaceAll('-', ' ');
  const entries = packages.map((name) => {
    const manifest = JSON.parse(readFileSync(join(panel, '..', 'node_modules', name, 'package.json'), 'utf8'));
    const { version, license } = manifest as { version: string; license: string };
    if (!notices.includes(name.toLowerCase().replaceAll('-', ' ')) || !notices.includes(version)) {
      throw new Error(`app.js bundles ${name} ${version} (${license}), which THIRD_PARTY_NOTICES.md does not name`);
    }
    return `${name} ${version} (${license})`;
  });
  return `// Contains ${entries.join(', ')}. Their copyright notices and licence texts: THIRD_PARTY_NOTICES.md.\n`;
}

const sha256 = (text: string) => `'sha256-${createHash('sha256').update(text, 'utf8').digest('base64')}'`;

const panelScript = await bundle('main.tsx', panel);
const panelLicences = panelBanner(bundledPackages);
const panelStyle = await bundle('panel.css', panel);
// React's development build asks for its DevTools in the console; the production build does not.
if (panelScript.includes('Download the React DevTools')) {
  throw new Error('app.js holds React\'s development build');
}
// The three files exactly as written below and as the TV reads and sends them.
const panelFiles = {
  js: `// Built by scripts/remote/loader.mts from Packages/BrowserCore/PhonePanel. Do not edit.\n${panelLicences}${panelScript}\n`,
  css: `/* Built by scripts/remote/loader.mts from Packages/BrowserCore/PhonePanel/src/panel.css. Do not edit. */\n${panelStyle}\n`,
  html: readFileSync(outputs.panelMarkup, 'utf8'),
};
const panelHash = createHash('sha512').update(panelText(panelFiles.html, panelFiles.css, panelFiles.js), 'utf8')
  .digest('base64url');
const script = await bundle('loader.ts', source, { PANEL_SHA512: JSON.stringify(panelHash) });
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
  [outputs.panelScript, panelFiles.js],
  [outputs.panelStyle, panelFiles.css],
];

if (check) {
  const stale = files.filter(([path, text]) => !existsSync(path) || readFileSync(path, 'utf8') !== text);
  for (const [path] of stale) console.error(`stale: ${path.slice(root.length + 1)} (run: mise run loader)`);
  process.exit(stale.length ? 1 : 0);
}
for (const [path, text] of files) writeFileSync(path, text);
console.log(`loader.html: ${Buffer.byteLength(html)} bytes (script ${Buffer.byteLength(script)}, style ${Buffer.byteLength(style)}); sw.js: ${Buffer.byteLength(worker)} bytes`);
console.log(`panel: app.js ${Buffer.byteLength(panelScript)} bytes, app.css ${Buffer.byteLength(panelStyle)} bytes`);
