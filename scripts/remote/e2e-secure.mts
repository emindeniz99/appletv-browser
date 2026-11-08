#!/usr/bin/env bun
// End-to-end test of the phone remote's loader against the app in a simulator, over both
// transports (docs/testing.md#phone-remote, docs/remote.md):
//
//   mise run e2e-secure -- --sim <udid>
//
// It serves the loader's public copy (Packages/BrowserCore/Loader/site) from http://localhost,
// which WebKit treats as a secure context like an HTTPS host, and launches the installed app with
// a test secret and `-WBRemoteLoaderURL` naming that page. A WKWebView on the Mac (wk-page.swift,
// the WebKit of Safari) then plays the phone:
//
// - the public copy opens WebTransport to the simulator, pinned to the TV's certificate hash,
//   enrols with the code's secret (protocol v2) and keeps the phone's own credential, and runs the
//   panel the TV sends; a press in the panel opens the TV's menu; after a reload it connects with
//   that credential and does not pair again;
// - the code is one-time: a second page with the same code is told it was already used;
// - a wrong hash, a copy on another origin, and a wrong secret get no session (the last one also
//   makes the loader forget the pairing);
// - the TV's own copy (the Home network choice) enrols over the WebSocket with the new code, read
//   off the Phone Remote screen in a screenshot (agent access opens it), and says it is not
//   protected;
// - the public copy opens again with its host gone (its service worker).
//
// A second connection, the scripts' own WebSocket client (channel.mts), watches the TV's state to
// see each press land. Exit status 0 when every check passed.

import { execFileSync, spawn, type ChildProcessWithoutNullStreams } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { b64url, Channel, findPort, pairingKeys, sleep, type Message, type State } from './channel.mts';

const args: Record<string, string | true> = Object.fromEntries(process.argv.slice(2).reduce<[string, string | true][]>((pairs, arg, i, all) => {
  if (arg.startsWith('--')) pairs.push([arg.slice(2), all[i + 1] && !all[i + 1].startsWith('--') ? all[i + 1] : true]);
  return pairs;
}, []));
const sim = args.sim === undefined ? undefined : String(args.sim);
if (!sim) {
  console.error('Pass --sim <udid> (the app installed in that simulator).');
  process.exit(2);
}
const bundle = 'local.appletvbrowser';
const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '../..');
const site = join(root, 'Packages/BrowserCore/Loader/site');
const work = join(process.env.WB_WORK_ROOT || join(root, 'build'), 'remote-e2e');

const results: { name: string; ok: boolean }[] = [];
/** The app's diagnostics log in the simulator, to see why the TV refused something. */
function tvLog(): string[] {
  try {
    const data = execFileSync('xcrun', ['simctl', 'get_app_container', sim!, bundle, 'data']).toString().trim();
    return readFileSync(join(data, 'Library/Caches/Diagnostics/wb.log'), 'utf8').split('\n').filter((line) => line);
  } catch {
    return [];
  }
}
/** The log lines written since `mark` (a line count). */
const since = (mark: number) => tvLog().slice(mark).filter((line) => line.includes(' remote '));
/** Waits up to `ms` for a log line since `mark` that contains `text`. */
async function logged(mark: number, text: string, ms = 15000): Promise<boolean> {
  for (let waited = 0; waited < ms; waited += 250) {
    if (since(mark).some((line) => line.includes(text))) return true;
    await sleep(250);
  }
  return false;
}
function check(name: string, ok: boolean, detail: string | number = '') {
  results.push({ name, ok });
  const time = new Date().toISOString().slice(11, 19);
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${time}  ${name}${detail ? `  (${detail})` : ''}`);
}

// ---- The loader's public copy, from localhost, and a second origin that must be refused ------

function serveSite(): ReturnType<typeof Bun.serve> {
  return Bun.serve({
    hostname: '127.0.0.1',
    port: 0,
    fetch(request) {
      const path = new URL(request.url).pathname;
      const file = path === '/' ? 'index.html' : path === '/sw.js' ? 'sw.js' : null;
      if (!file) return new Response('not found', { status: 404 });
      return new Response(readFileSync(join(site, file)), {
        headers: { 'content-type': file.endsWith('.js') ? 'text/javascript' : 'text/html; charset=utf-8' },
      });
    },
  });
}
const loader = serveSite();
const stranger = serveSite();
const loaderOrigin = `http://localhost:${loader.port}`;

// ---- Launch ------------------------------------------------------------------------------------

// The test phone's credential (the watcher below) and the code's secret, which the pages enrol with.
const secret = new Uint8Array(randomBytes(32));
const { key, token } = pairingKeys(secret);
const code = new Uint8Array(randomBytes(32));
try { execFileSync('xcrun', ['simctl', 'terminate', sim, bundle], { stdio: 'ignore' }); } catch {}
execFileSync('xcrun', ['simctl', 'launch', sim, bundle, '-WBPhoneRemoteSecret', b64url(secret),
  '-WBPhoneRemoteCode', b64url(code), '-WBAgentAccess', 'YES', '-WBRemoteLoaderURL', `${loaderOrigin}/`],
  { stdio: 'ignore' });

const webPort = await findPort('127.0.0.1', 20000, token);
check('the TV serves its own copy of the loader', !!webPort, webPort ? `port ${webPort}` : 'no answer on 47801-47803');
if (!webPort) process.exit(1);

// The watcher: the WebSocket's hello names the secure transport's port and certificates.
class Watcher extends Channel {
  state: State | null = null;
  constructor() { super({ host: '127.0.0.1', port: webPort!, key, token }); }
  receive(message: Message) {
    if (message.t === 'state') this.state = message as State;
  }
  async until(predicate: (state: State) => unknown, ms = 10000): Promise<State | null> {
    for (let waited = 0; waited < ms; waited += 100) {
      if (this.state && predicate(this.state)) return this.state;
      await sleep(100);
    }
    return null;
  }
}
const watcher = new Watcher();
await watcher.open();
let secure: { port: number; certs: string[] } | undefined;
for (let i = 0; i < 50 && !secure; i++) {
  secure = watcher.hello?.secure as typeof secure;
  if (!secure) {
    await sleep(200);
    watcher.close();
    await watcher.open();
  }
}
check('the TV runs the secure transport with a certificate in use and the next one',
  !!secure && secure.port > 0 && secure.certs.length === 2 && secure.certs.every((h) => h.length === 43),
  JSON.stringify(secure));
if (!secure) process.exit(1);
await watcher.until(() => true);

// ---- The phone: a WKWebView ----------------------------------------------------------------------

mkdirSync(work, { recursive: true });
const wk = join(work, 'wk-page');
const wkSource = join(here, 'wk-page.swift');
if (!existsSync(wk) || statSync(wkSource).mtimeMs > statSync(wk).mtimeMs) {
  execFileSync('xcrun', ['swiftc', '-O', '-o', wk, wkSource], { stdio: 'inherit' });
}
const qr = join(work, 'qr-read');
const qrSource = join(here, 'qr-read.swift');
if (!existsSync(qr) || statSync(qrSource).mtimeMs > statSync(qr).mtimeMs) {
  execFileSync('xcrun', ['swiftc', '-O', '-o', qr, qrSource], { stdio: 'inherit' });
}

/** The code's secret on the TV's Phone Remote screen, read from a screenshot as a camera would:
 *  the watcher (agent access) opens the screen, and closes it again. */
async function codeOnScreen(): Promise<string | null> {
  // The TV closes a socket after 45 s without a message, and the watcher sends no keepalive.
  watcher.close();
  await watcher.open();
  const opened = watcher.next((m) => m.t === 'ui', 8000);
  watcher.send({ t: 'key', key: 'playpause' });
  await opened;
  const pressed = watcher.next((m) => m.t === 'ui', 8000);
  watcher.send({ t: 'press', id: 'menu.phoneRemote' });
  await pressed;
  let found: string | null = null;
  for (let i = 0; i < 10 && !found; i++) {
    const shot = join(work, 'screen.png');
    execFileSync('xcrun', ['simctl', 'io', sim!, 'screenshot', shot], { stdio: 'ignore' });
    const text = execFileSync(qr, [shot]).toString();
    found = /[#&]s=([A-Za-z0-9_-]{43})/.exec(text)?.[1] ?? null;
    if (!found) await sleep(500);
  }
  const closed = watcher.next((m) => m.t === 'ui', 8000);
  watcher.send({ t: 'press', id: 'phoneRemote.done' });
  await closed;
  return found;
}

class Page {
  private child: ChildProcessWithoutNullStreams;
  private lines: string[] = [];
  private waiting: ((line: string) => void)[] = [];

  constructor(url: string) {
    this.child = spawn(wk, [url]);
    let buffer = '';
    this.child.stdout.on('data', (chunk: Buffer) => {
      buffer += chunk.toString();
      for (let index = buffer.indexOf('\n'); index >= 0; index = buffer.indexOf('\n')) {
        const line = buffer.slice(0, index);
        buffer = buffer.slice(index + 1);
        if (line.startsWith('{"event"')) continue;
        const next = this.waiting.shift();
        if (next) next(line); else this.lines.push(line);
      }
    });
  }

  /** Runs the body of an async function in the page and returns its value. */
  async run(js: string): Promise<any> {
    this.child.stdin.write(js.replace(/\n/g, ' ') + '\n');
    const line = this.lines.shift() ?? await new Promise<string>((resolve) => this.waiting.push(resolve));
    const answer = JSON.parse(line);
    if (answer.error) throw new Error(answer.error);
    return answer.value;
  }

  /** Waits until `js` (an expression) is true in the page, or `ms`; returns how long it took. */
  async until(js: string, ms = 15000): Promise<number | null> {
    const start = Date.now();
    while (Date.now() - start < ms) {
      if (await this.run(`return !!(${js});`).catch(() => false)) return Date.now() - start;
      await sleep(100);
    }
    return null;
  }

  close() { this.child.kill(); }
}

const fragment = (fields: Record<string, string | number>) =>
  Object.entries(fields).map(([name, value]) => `${name}=${value}`).join('&');
const pairing = { v: 2, a: '127.0.0.1', w: webPort, p: secure.port, c: secure.certs.join(','), s: b64url(code) };
const isOpen = "document.documentElement.dataset.transport && window.tvRemote && window.tvRemote.status === 'open'";
const bootText = "return (document.getElementById('boot') || {}).textContent || '';";

/** Whether the TV's menu is on screen: the phone's screen list holds its Phone Remote button. */
const menuOpen = (s: State | null) =>
  (s?.screen?.sections || []).some((section) => section.controls.some((control) => control.l === 'Phone Remote'));

/** Presses Menu in the panel and checks the TV's menu opened (the watcher sees its controls), then
 *  presses it again to close it. */
async function pressMenu(page: Page, transport: string) {
  const before = menuOpen(watcher.state);
  await page.run("document.getElementById('keyMenu').click(); return true;");
  const opened = await watcher.until(menuOpen);
  check(`a press in the panel reaches the TV over the ${transport} (Menu opens the menu)`, !before && !!opened,
    `menu open before: ${before}, after: ${menuOpen(watcher.state)}`);
  await page.run("document.getElementById('keyMenu').click(); return true;");
  await watcher.until((s) => !menuOpen(s));
}

// 1. The public copy, over WebTransport.
{
  const mark = tvLog().length;
  const page = new Page(`${loaderOrigin}/#${fragment(pairing)}`);
  const took = await page.until(`${isOpen} && document.documentElement.dataset.transport === 'secure'`);
  check('the public copy opens WebTransport to the TV, pinned to its certificate, and runs the panel', took !== null,
    took !== null ? `${took} ms` : await page.run(bootText).catch(String));
  if (took !== null) {
    check('the fragment, with the secret, is gone from the address bar', (await page.run('return location.hash;')) === '');
    const stored = await page.run("return JSON.parse(localStorage.getItem('tvremote.v1.pairings') || '{}');");
    const entry = Object.values(stored)[0] as { certs: string[]; secret: string; enrolled?: boolean; code?: string } | undefined;
    check('the pairing is kept with the certificate hashes the TV announced',
      JSON.stringify(entry?.certs) === JSON.stringify(secure.certs), JSON.stringify(entry?.certs));
    check("it enrolled: it keeps the phone's own credential, not the code's secret",
      entry?.enrolled === true && !!entry.secret && entry.secret !== b64url(code) && !entry.code);
    check('the TV paired it over the secure transport', await logged(mark, 'Phone paired over the secure transport'),
      since(mark).join(' | '));
    const shown = await page.until("/^(Connected|On the TV)/.test(document.getElementById('status').textContent)", 5000);
    check('the panel shows that it is connected', shown !== null,
      await page.run("return document.getElementById('status').textContent;"));
    check('the panel is not marked unprotected', (await page.run("return !document.getElementById('unprotected');")) === true);
    await pressMenu(page, 'secure transport');
    // Opened again: the credential connects, and the TV does not pair the phone a second time.
    const again = tvLog().length;
    await page.run('setTimeout(() => location.reload(), 0); return true;');
    await sleep(1000);
    const reopened = await page.until(`${isOpen} && document.documentElement.dataset.transport === 'secure'`);
    check('opened again, it connects with its own credential and is not paired twice',
      reopened !== null && !since(again).some((line) => line.includes('Phone paired')), since(again).join(' | '));
  }
  page.close();
}

// 2. A wrong certificate hash: the browser ends the TLS handshake, so the TV never sees a
//    request (nothing in its log) and the phone gets no panel.
{
  const mark = tvLog().length;
  const page = new Page(`${loaderOrigin}/#${fragment({ ...pairing, c: b64url(new Uint8Array(randomBytes(32))) })}`);
  const took = await page.until(isOpen, 8000);
  const lines = since(mark);
  check('a wrong certificate hash gets no session: the TV sees no request, the phone no panel', took === null
    && (await page.run('return !document.documentElement.dataset.transport;')) === true
    && !lines.some((line) => line.includes('Refused')), `${await page.run(bootText)}; TV: ${lines.join(' | ') || 'nothing'}`);
  page.close();
}

// 3. The right hash, from a page on another origin: the TV refuses the session.
{
  const mark = tvLog().length;
  const page = new Page(`http://localhost:${stranger.port}/#${fragment(pairing)}`);
  const refused = await logged(mark, 'secure session from another origin');
  const took = await page.until(isOpen, 3000);
  check('a copy on another origin gets no session: the TV refuses its origin', took === null && refused,
    since(mark).join(' | ') || 'nothing logged');
  page.close();
}

// 4. A wrong secret: the TV ends the session with 4401 and the loader forgets that pairing; never
//    paired, it says the code is no longer valid.
{
  const mark = tvLog().length;
  const page = new Page(`${loaderOrigin}/#${fragment({ ...pairing, s: b64url(new Uint8Array(randomBytes(32))) })}`);
  const took = await page.until("/no longer valid/.test((document.getElementById('boot') || {}).textContent || '')", 10000);
  const left = await page.run("return Object.keys(JSON.parse(localStorage.getItem('tvremote.v1.pairings') || '{}')).length;");
  const refused = await logged(mark, 'secure session with a wrong token');
  check('a wrong secret is refused (4401), and the loader forgets that pairing', took !== null && left === 0 && refused,
    `${await page.run(bootText)}; ${left} kept; TV: ${since(mark).join(' | ')}`);
  page.close();
}

// 4b. The code is one-time (after 2 to 4, which count the TV's requests: this page's QUIC
//     connection is closed two seconds after its refusal): a second phone with the same code (a photo of the QR code) is told so.
{
  const mark = tvLog().length;
  const page = new Page(`${loaderOrigin}/#${fragment(pairing)}`);
  const told = await page.until("/already used/.test((document.getElementById('boot') || {}).textContent || '')", 10000);
  const refused = await logged(mark, 'secure session with a used code');
  check('a second phone with the used code is told it was already used (4410)', told !== null && refused,
    `${await page.run(bootText)}; TV: ${since(mark).join(' | ')}`);
  page.close();
}

// 5. The TV's own copy (the Home network choice), over the WebSocket.
{
  const scanned = await codeOnScreen();
  check('the Phone Remote screen shows a new code after the pairing', !!scanned && scanned !== b64url(code));
  const mark = tvLog().length;
  const local = { v: 2, a: '127.0.0.1', w: webPort, s: scanned ?? '' };
  const page = new Page(`http://127.0.0.1:${webPort}/#${fragment(local)}`);
  const took = await page.until(`${isOpen} && document.documentElement.dataset.transport === 'local'`);
  check('the TV\'s own copy enrols over its WebSocket and runs the same panel',
    took !== null && await logged(mark, 'Phone paired over the home network'),
    took !== null ? `${took} ms; TV: ${since(mark).join(' | ')}` : await page.run(bootText).catch(String));
  if (took !== null) {
    check('it says it is not protected against the network',
      /not protected/i.test(await page.run("return (document.getElementById('unprotected') || {}).textContent || '';")));
    await pressMenu(page, 'WebSocket');
  }
  page.close();
}

// 6. Offline: after its first visit the public copy comes from its service worker's cache, so a
//    phone at home without internet still opens it.
{
  const page = new Page(`${loaderOrigin}/`);
  await page.until("document.getElementById('boot')");
  const worker = await page.run('return await navigator.serviceWorker.ready.then((r) => r.active && r.active.state);')
    .catch(String);
  loader.stop(true);
  await sleep(500);
  await page.run('setTimeout(() => location.reload(), 0); return true;');
  await sleep(1500);
  const shown = await page.until("/Not paired/.test((document.getElementById('boot') || {}).textContent || '')", 5000);
  check('the public copy opens offline after its first visit (service worker)', shown !== null, `worker ${worker}`);
  page.close();
}

watcher.close();
try { execFileSync('xcrun', ['simctl', 'terminate', sim, bundle], { stdio: 'ignore' }); } catch {}
stranger.stop(true);
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length ? 1 : 0);
