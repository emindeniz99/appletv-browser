#!/usr/bin/env bun
// End-to-end test of the phone remote's loader against the app in a simulator, over both
// transports (docs/testing.md#phone-remote, docs/remote.md):
//
//   mise run e2e-secure -- --sim <udid> [--quick] [--only "<words of a group's name>"]
//
// It serves the loader's public copy (Packages/BrowserCore/Loader/site) from http://localhost,
// which WebKit treats as a secure context like an HTTPS host, and launches the installed app with
// a test secret and `-WBRemoteLoaderURL` naming that page. A WKWebView on the Mac (wk-page.swift,
// the WebKit of Safari) then plays the phone:
//
// - the public copy opens WebTransport to the simulator, pinned to the TV's certificate hash,
//   enrols with the code's secret (protocol v2) and keeps the phone's own credential, and runs the
//   panel the TV sends; a press in the panel raises the TV's toolbar; the profile picture in the panel
//   opens Profiles, whose Guest switches the TV and back; the PIN sheet opens from a `pin` in the
//   state and sends one digit per key; Profiles adds, renames, copies into and deletes a profile, and
//   one with a PIN asks for it on the phone's pad before an edit (e2e-profiles.mts); Tabs > Library adds the TV's page, imports a bookmark
//   file and edits, exports and deletes favourites (checkBookmarks); Type's address field fills
//   with the TV's address on a tap, and an edited one sent with Open loads on the TV, while over a
//   private tab it stays empty (checkEditAddress, e2e-address.mts); This phone shows the path and
//   round trip over both transports (checkRoundTrip, e2e-round-trip.mts); on a computer the pad
//   follows hover, the wheel and a captured mouse (checkMouseMode, e2e-mouse.mts); and outside the
//   quick tier
//   each page of the Library changes the TV, read back from it (checkLibrary, e2e-library.mts),
//   and so do Settings and its search engines (checkSettings, e2e-settings.mts), My Filters:
//   rules saved from the phone block and hide on a test page, a list added by address blocks,
//   and the owner's exceptions undo both lists' blocks (checkFilters, e2e-filters.mts), and a
//   subtitle file sent from Media to the TV's player, UTF-8 and Windows-1254, read back off the
//   TV's screen (checkSubtitles, e2e-subtitles.mts, with the test server for its video), and Send to
//   Phone and Diagnostics on the phone (checkSendToPhone, e2e-sendphone.mts);
//   after a reload it connects with that credential and does not pair again;
// - the code is one-time: a second page with the same code is told it was already used;
// - a wrong hash, a copy on another origin, and a wrong secret get no session (the last one also
//   makes the loader forget the pairing);
// - the TV's own copy (the Home network choice) enrols over the WebSocket with the new code, read
//   off the Phone Remote screen in a screenshot (agent access opens it), and says it is not
//   protected; with its localStorage cleared, as Safari may clear it, it scans again and the TV
//   replaces its old entry (checkStorageLost);
// - Back Up and Restore: the panel backs up the default profile and restores the file into a test
//   profile with Replace (checkBackupRestore);
// - the public copy opens again with its host gone (its service worker).
//
// A second connection, the scripts' own WebSocket client (channel.mts), watches the TV's state to
// see each press land. Exit status 0 when every check passed.

import { execFileSync, spawn, type ChildProcessWithoutNullStreams } from 'node:child_process';
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { b64url, Channel, findPort, fixedWait, pairingKeys, ports, recordScreens, sleep, usePortBase, type Message, type State } from './channel.mts';
import { portArgs, simulatorPortBase } from '../sim/ports.mts';
import { relaunch } from '../sim/relaunch.mts';
import { Timing } from './timing.mts';
import { checkLibrary } from './e2e-library.mts';
import { checkAddOns, checkSiteCSSRefusal } from './e2e-addons.mts';
import { checkSettings } from './e2e-settings.mts';
import { checkManage, checkManagePIN, deleteFromPhone, makeRoom } from './e2e-profiles.mts';
import { checkFilters } from './e2e-filters.mts';
import { checkSubtitles, startTestServer } from './e2e-subtitles.mts';
import { checkSendToPhone } from './e2e-sendphone.mts';
import { checkEditAddress } from './e2e-address.mts';
import { checkRoundTrip } from './e2e-round-trip.mts';
import { checkMouseMode } from './e2e-mouse.mts';
import { pickLanguage } from '../../Packages/BrowserCore/Loader/src/language.ts';
import { installFakeTV, type FakeTVScenario } from './fake-tv.mts';
import { group } from './e2e-panel.mts';
import { bundleID } from '../bundle-id.mts';
import { cleanUp } from './e2e-secure-cleanup.mts';

const args: Record<string, string | true> = Object.fromEntries(process.argv.slice(2).reduce<[string, string | true][]>((pairs, arg, i, all) => {
  if (arg.startsWith('--')) pairs.push([arg.slice(2), all[i + 1] && !all[i + 1].startsWith('--') ? all[i + 1] : true]);
  return pairs;
}, []));
const sim = args.sim === undefined ? undefined : String(args.sim);
if (!sim) {
  console.error('Pass --sim <udid> (the app installed in that simulator).');
  process.exit(2);
}
/** The quick tier (`mise run e2e:quick`, docs/testing.md#two-tiers): the core paths only. */
const quick = args.quick === true;
if (quick) {
  console.log('QUICK  core paths only; skipped: the scroll strip, "Not protected" and This Network, Add to Home Screen, '
    + 'the typed code, backup and restore, offline');
}
/** `--only <words>`: after the launch and the pairing they need, only the panel's groups over the
 *  secure transport whose name holds these words (any case), and nothing after them: the smallest
 *  run that repeats one check (docs/testing.md#one-group-alone). */
if (args.only === true) {
  console.error('Pass --only <words of a group name>, such as --only "profiles on the phone".');
  process.exit(2);
}
const only = args.only === undefined ? null : String(args.only).toLowerCase();
if (only !== null) console.log(`ONLY  the groups whose name holds "${only}"; everything else is skipped`);
/** Whether `--only` lets group `name` run. */
const wanted = (name: string) => only === null || name.toLowerCase().includes(only);
let groupsRun = 0;
const bundle = bundleID;
// The simulator's own ports (scripts/sim/ports.mts), passed at every launch: an app left running in
// another simulator keeps its own range and cannot answer here.
usePortBase(simulatorPortBase(sim));
const portLaunchArgs = portArgs(sim);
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
const timing = new Timing();
function check(name: string, ok: boolean, detail: string | number = '') {
  results.push({ name, ok });
  const seconds = (timing.lap(name, ok) / 1000).toFixed(1);
  const time = new Date().toISOString().slice(11, 19);
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${time}  +${seconds}s  ${name}${detail ? `  (${detail})` : ''}`);
}
// The app is closed however the run ends, an exception included: a test app left running holds one
// of the remote's three ports for every other simulator.
// A PIN on the default profile and the test profiles are taken away first, in a process of their own
// (e2e-secure-cleanup.mts): an exit handler cannot wait for the phone's answers. Ctrl-C and a
// terminate come here too. The next run also clears a PIN it finds (below), after a kill.
// So are the tabs the run opened and left open, by the default profile's tabs when it started
// (`startTabs`, e2e-tabs.mts).
let startTabs: string[] = [];
for (const signal of ['SIGINT', 'SIGTERM'] as const) process.on(signal, () => process.exit(130));
process.on('exit', () => {
  const keep = startTabs.length > 0 ? ['--keep-tabs', startTabs.join(',')] : [];
  try { execFileSync(process.execPath, [join(here, 'e2e-secure-cleanup.mts'), '--sim', sim!, ...keep], { stdio: 'inherit', timeout: 180000 }); } catch {
    console.log('CLEANUP  did not finish: run bun scripts/remote/e2e-secure-cleanup.mts --sim <udid>');
  }
  try { execFileSync('xcrun', ['simctl', 'terminate', sim!, bundle], { stdio: 'ignore' }); } catch {}
});
/** The summary and the exit status; `early` when a check the rest depends on failed. */
function finish(early = false): never {
  const failed = results.filter((result) => !result.ok);
  console.log(timing.summary());
  console.log(`\n${results.length - failed.length}/${results.length} checks passed${early ? ' (stopped early)' : ''}`);
  process.exit(failed.length || early ? 1 : 0);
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

timing.section('launch');
// The test phone's credential (the watcher below) and the code's secret, which the pages enrol with.
const secret = new Uint8Array(randomBytes(32));
const { key, token } = pairingKeys(secret);
const code = new Uint8Array(randomBytes(32));
const startArgs = [...portLaunchArgs, '-WBPhoneRemoteSecret', b64url(secret),
  '-WBPhoneRemoteCode', b64url(code), '-WBAgentAccess', 'YES', '-WBPhoneRemoteAutoApprove', 'allow,deny',
  '-WBRemoteLoaderURL', `${loaderOrigin}/`,
  // The default profile: a run stopped in check 7 leaves a test profile with a PIN as the last one.
  '-WBProfile', 'default',
  // Half time: the auto-answers come after 2.5 s instead of 5, and the code on screen still lasts
  // 30 s, longer than a check takes from reading it to using it.
  '-WBTestTimeScale', '0.5'];
relaunch(sim, bundle, startArgs);

const webPort = await findPort('127.0.0.1', 20000, token);
check('the TV serves its own copy of the loader', !!webPort, webPort ? `port ${webPort}` : `no answer on ${ports.join('/')}`);
if (!webPort) finish(true);

// The watcher: the WebSocket's hello names the secure transport's port and certificates.
class Watcher extends Channel {
  state: State | null = null;
  constructor(port = webPort!) { super({ host: '127.0.0.1', port, key, token }); }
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
if (!secure) finish(true);
await watcher.until(() => true);
// A PIN on the default profile, left by a run that was killed: this launch's phone starts locked and
// every check would fail at the PIN. Remove it the way `-WBProfilePIN none` does, and say so.
if (watcher.state?.phoneLocked) {
  console.log('NOTE  the default profile has a PIN left by an earlier run: removing it (-WBProfilePIN none)');
  relaunch(sim, bundle, [...startArgs, '-WBProfilePIN', 'none']);
  watcher.close();
  watcher.state = null;
  await findPort('127.0.0.1', 20000, token);
  await watcher.open();
  await watcher.until(() => true);
}
check('the default profile has no PIN to start with', !watcher.state?.phoneLocked);
if (watcher.state && !watcher.state.phoneLocked) startTabs = watcher.state.tabs.map((tab) => tab.id);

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

/** One group of the panel's checks over the secure transport, unless `--only` leaves it out. */
async function phoneGroup(name: string, run: () => Promise<void>): Promise<void> {
  if (!wanted(name)) return;
  groupsRun++;
  await group(check, name, run);
}

/** An agent press or key from the watcher answered at once (`settle: 0`), then `ui` until `ready`
 *  holds for the screen, for at most `ms`: as long as the app needs, where the default answer
 *  waits a fixed 1.5 s. */
async function act(message: Record<string, unknown>, ready?: (text: string) => boolean, ms = 8000): Promise<Message> {
  const ask = async (request: Record<string, unknown>) => {
    const answer = watcher.next((m) => m.t === 'ui', 8000);
    watcher.send(request);
    return (await answer) || { t: 'ui', text: '', error: 'no answer' };
  };
  const answer = await ask({ ...message, settle: 0 });
  if (!ready || answer.error) return answer;
  let text: string = answer.text;
  for (const start = Date.now(); !ready(text) && Date.now() - start < ms;) {
    await sleep(100);
    text = (await ask({ t: 'ui' })).text;
  }
  return { ...answer, text };
}

/** The code's secret on the TV's Phone Remote screen, read from a screenshot as a camera would:
 *  the watcher (agent access) opens the screen, and closes it again. */
async function codeOnScreen(): Promise<string | null> {
  // The TV closes a socket after 45 s without a message, and the watcher sends no keepalive.
  watcher.close();
  await watcher.open();
  await openPairing();
  let found: string | null = null;
  for (let i = 0; i < 10 && !found; i++) {
    const shot = join(work, 'screen.png');
    execFileSync('xcrun', ['simctl', 'io', sim!, 'screenshot', shot], { stdio: 'ignore' });
    const text = execFileSync(qr, [shot]).toString();
    found = /[#&]s=([A-Za-z0-9_-]{43})/.exec(text)?.[1] ?? null;
    if (!found) await sleep(500);
  }
  await closePairing();
  return found;
}

/** The typed code on the TV's Phone Remote screen ("Or type K7Q-4MZ8"), read as a person reads
 *  it: the watcher lists the screen. It has its own secret since C59, so the QR code does not give
 *  it; empty when the screen showed none. */
async function typedCodeOnScreen(): Promise<string> {
  watcher.close();
  await watcher.open();
  await openPairing();
  const shown = /\[phoneRemote\.shortCode\][^\n]*\b([2-9A-HJKMNP-Z]{3})-([2-9A-HJKMNP-Z]{4})\b/;
  const text = (await act({ t: 'ui', all: true }, (text) => shown.test(text))).text;
  await closePairing();
  return shown.exec(text)?.slice(1).join('') ?? '';
}

/** Switches This Network on the TV to Shared and back to Home, as the owner would on the Phone
 *  Remote screen (agent access presses the rows by label). Each choice is held until a state
 *  carries it (`network`), which the page's phone then sees too. */
async function sharedThenHome() {
  watcher.close();
  watcher.state = null;
  await watcher.open();
  await openPairing();
  await act({ t: 'press', label: 'Shared or public network' });
  await watcher.until((s) => s.network === 'shared', 8000);
  await act({ t: 'press', label: 'Home (private network)' });
  await watcher.until((s) => s.network === 'home', 8000);
  await closePairing();
}

class Page {
  private child: ChildProcessWithoutNullStreams;
  private lines: string[] = [];
  private waiting: ((line: string) => void)[] = [];

  /** `script`: a file of JavaScript that runs before the page's own (a fake TV). */
  constructor(url: string, standalone = false, script?: string) {
    this.child = spawn(wk, [url, ...(standalone ? ['--standalone'] : []), ...(script ? ['--script', script] : [])]);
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

  /** Runs the body of an async function in the page and returns its value. The body travels as
   *  one line, so a `//` comment on a line of its own would end the script there: it is refused. */
  async run(js: string): Promise<any> {
    if (/^\s*\/\/ /m.test(js)) throw new Error('page.run sends one line: a // comment ends the script there; use /* */');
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

  /** Reloads the page and waits until the new one runs scripts, so a check never reads the old one. */
  async reload(): Promise<void> {
    await this.run('window.__beforeReload = true; setTimeout(() => location.reload(), 0); return true;');
    await this.until('!window.__beforeReload', 10000);
  }

  close() { this.child.kill(); }
}

const fragment = (fields: Record<string, string | number>) =>
  Object.entries(fields).map(([name, value]) => `${name}=${value}`).join('&');
const pairing = { v: 2, a: '127.0.0.1', w: webPort, p: secure.port, c: secure.certs.join(','), s: b64url(code) };
const isOpen = "document.documentElement.dataset.transport && window.tvRemote && window.tvRemote.status === 'open'";
const bootText = "return (document.getElementById('boot') || {}).textContent || '';";

/** The sidebar beside the toolbar (stage 6b): its switch's "N Tabs" segment and its pinned rows are
 *  listed. (The old Play/Pause menu, gone since stage 6d, listed Bookmarks and History too but no
 *  switch; taken for the sidebar, it drew extra Menu presses.) */
const sidebarOpen = (s: State | null) => {
  const labels = (s?.screen?.sections || []).flatMap((section) => section.controls).map((control) => control.l);
  return labels.some((label) => /^\d+ Tabs?$/.test(label)) && labels.includes('Bookmarks');
};

/** Whether the TV's toolbar has focus (design stage 6a: Menu raises it on the address): the phone's
 *  screen list holds All Tabs, and its focused control is the address. */
const toolbarFocused = (s: State | null) => {
  const controls = (s?.screen?.sections || []).flatMap((section) => section.controls);
  const focused = controls.find((control) => control.f)?.l || '';
  return controls.some((control) => control.l === 'All Tabs')
    && (focused === 'Search or enter website' || /, (Not )?Secure$/.test(focused));
};

/** The labels of the screen the phone lists, for a check's line: what was on the TV. */
const screenLine = (s: State | null) => {
  const labels = (s?.screen?.sections || []).flatMap((section) => section.controls.map((control) => control.l));
  return s?.screen ? `screen ${s.screen.id}: ${labels.slice(0, 4).join(', ') || 'no controls'}` : 'no screen list';
};

/** A profile's first launch opened on the Remote Controls Guide until design stage 6d, and over it
 *  the first press after pairing was lost (docs/bugs/2026-11-08-e2e-failed-under-load.md). Since
 *  C58 a fresh install opens on a short guide to the remote (`FirstLaunchGuideView`), which
 *  `testLaunchArgs` keeps away (`-WBTestNoRemoteGuide`); this checks that neither shows. */
async function expectNoGuide() {
  const top = (await act({ t: 'ui' })).text.split('\n')[0];
  check('the app opens on the browser, not on a guide to the remote',
    !top.includes('ControlsGuideView') && !top.includes('FirstLaunchGuideView'), top);
}

/** Presses Menu in the panel and checks the TV's toolbar took focus (the watcher sees it), then
 *  presses it again to end the cycle. What was on screen before is printed: a screen over the
 *  browser (the guide, an alert) keeps Play/Pause from reaching the toolbar. */
async function pressMenu(page: Page, transport: string) {
  // On the start page the toolbar always shows, and focus may already be on it (a screen opened
  // from it closed back onto it): the rest of the cycle first, to the shelves.
  await endCycle(page);
  const before = toolbarFocused(watcher.state);
  const screenBefore = screenLine(watcher.state);
  await page.run("document.getElementById('keyMenu').click(); return true;");
  const opened = await watcher.until(toolbarFocused);
  // What agent access reads on the TV, for a check that failed.
  const tv = opened ? '' : `; the TV: ${(await act({ t: 'ui' })).text.split('\n').slice(0, 3).join(' | ')}`;
  check(`a press in the panel reaches the TV over the ${transport} (Menu raises the toolbar)`, !before && !!opened,
    `toolbar focused before: ${before}, after: ${toolbarFocused(watcher.state)}; before the press ${screenBefore}${tv}`);
  await endCycle(page);
}

/** Menu until neither the toolbar nor the sidebar beside it has focus: from the toolbar the cycle
 *  goes on to the sidebar (stage 6b), and from there to the page. */
async function endCycle(page: Page) {
  for (let step = 0; step < 3 && (toolbarFocused(watcher.state) || sidebarOpen(watcher.state)); step++) {
    const wasSidebar = sidebarOpen(watcher.state);
    await page.run("document.getElementById('keyMenu').click(); return true;");
    await watcher.until((s) => (wasSidebar ? !sidebarOpen(s) : !toolbarFocused(s)));
  }
}

/** The Phone Remote screen with its code: Settings > Phone Remote > Pair a Phone, from the sidebar
 *  (the old menu's Phone Remote went in stage 6d). */
async function openPairing() {
  await act({ t: 'key', key: 'playpause' }, (text) => text.includes('focus: [toolbar.'));
  await act({ t: 'key', key: 'playpause' }, (text) => text.includes('[sidebar.settings]'));
  await act({ t: 'press', id: 'sidebar.settings' }, (text) => text.includes('[settings.page.phoneRemote]'));
  await act({ t: 'press', id: 'settings.page.phoneRemote' }, (text) => text.includes('[settings.pairPhone]'));
  await act({ t: 'press', id: 'settings.pairPhone' }, (text) => text.includes('[phoneRemote.done]'));
}

/** Done on the code comes back to Settings, which closes to the sidebar; Play/Pause ends the cycle. */
async function closePairing() {
  await act({ t: 'press', id: 'phoneRemote.done' }, (text) => !text.includes('[phoneRemote.done]'));
  await act({ t: 'key', key: 'menu' }, (text) => text.split('\n')[0] === 'screen: BrowserViewController');
  const now = (await act({ t: 'ui' })).text;
  if (now.includes('[sidebar.settings]')) {
    await act({ t: 'key', key: 'playpause' }, (text) => !text.includes('[sidebar.settings]'));
  }
}

/** The trackpad's scroll strip (one-handed scrolling): a drag that starts on it sends scrolls and
 *  never a pointer move, while the same drag on the pad moves the pointer. A page on the TV puts
 *  the trackpad up (the start page shows the screen list instead). The panel's sends are counted
 *  by wrapping tvRemote.send; the mouse stands in for a finger (the pad and the strip take both). */
async function checkScrollStrip(page: Page) {
  watcher.send({ t: 'open', text: `${loaderOrigin}/` });
  const pad = await page.until("document.getElementById('scrollStrip') && document.getElementById('surface')", 10000);
  if (pad === null) return check('the trackpad shows over a page, with its scroll strip', false, 'no #surface or #scrollStrip');
  const drag = (selector: string, dx: number) => `
    const sent = []; const original = tvRemote.send; tvRemote.send = (m) => { sent.push(m.t); return original.call(tvRemote, m); };
    const el = document.querySelector('${selector}'); const r = el.getBoundingClientRect();
    const x = r.left + ${dx}, y = r.top + r.height / 2;
    el.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, clientX: x, clientY: y, buttons: 1 }));
    for (let i = 1; i <= 5; i++) {
      window.dispatchEvent(new MouseEvent('mousemove', { bubbles: true, clientX: x, clientY: y - 20 * i, buttons: 1 }));
      await new Promise((done) => setTimeout(done, 40));
    }
    window.dispatchEvent(new MouseEvent('mouseup', { bubbles: true }));
    await new Promise((done) => setTimeout(done, 1000));
    tvRemote.send = original;
    return sent;`;
  const onStrip: string[] = await page.run(drag('#scrollStrip', 22));
  check('a drag on the trackpad\'s scroll strip scrolls and never moves the pointer',
    onStrip.includes('s') && !onStrip.includes('m') && !onStrip.includes('c'), JSON.stringify(onStrip));
  const onPad: string[] = await page.run(drag('#surface', 40));
  check('the same drag on the pad itself moves the pointer', onPad.includes('m') && !onPad.includes('s'), JSON.stringify(onPad));
}

/** Open on TV (docs/design/open-on-tv.md), as the iOS Shortcut does it: Safari brings the paired
 *  tab back with `#k=<key>&t=<time>&open=<base64 of the link>` in its fragment, which a script
 *  setting `location.hash` reproduces (a `hashchange`, no reload). The key comes from This phone >
 *  Add Open on TV Shortcut (`tvRemote.shortcut.add()`, as its button calls it). The quick tier
 *  checks the link that opens; the full one also the refusals and The Tab on Screen. */
async function checkOpenOnTV(page: Page) {
  // The TV closes a socket after 45 s without a message, and the watcher sends no keepalive.
  watcher.close();
  watcher.state = null;
  await watcher.open();
  await watcher.until(() => true);
  // Read through a function: the assignment above would otherwise narrow `watcher.state` to null.
  const seen = (): State | null => watcher.state;
  const setup: string = await page.run('return window.tvRemote.shortcut.add();');
  const key = /^[^#]+#k=([A-Za-z0-9_-]{43})$/.exec(setup)?.[1];
  check('Add Open on TV Shortcut gives the setup text: this page\'s address and a new key, nothing else',
    !!key && setup.startsWith(`${loaderOrigin}/#k=`), setup.replace(/k=.*/, 'k=…'));
  // The Shortcut's Format Date writes the zone as an offset, so the + must survive the fragment.
  const now = (offsetMs = 0) => new Date(Date.now() + offsetMs).toISOString().replace('Z', '+00:00');
  const fragmentFor = (url: string, fields: { k?: string | null; t?: string } = {}) => {
    const k = fields.k === undefined ? key : fields.k;
    return `${k ? `k=${k}&` : ''}t=${fields.t ?? now()}&open=${Buffer.from(url).toString('base64')}`;
  };
  const share = (fragment: string) => page.run(`location.hash = ${JSON.stringify(fragment)}; return true;`);
  const status = "(document.getElementById('share') || { dataset: {} }).dataset.status";

  const before = seen()?.tabs?.length ?? 0;
  const target = `${loaderOrigin}/?shared+${Date.now()}`;
  await share(fragmentFor(target));
  const opened = await watcher.until((s) => s.page?.url === target && (s.tabs?.length ?? 0) === before + 1);
  const shown = await page.until(`${status} === 'opened'`, 8000);
  check('a link from the Shortcut opens on the TV in a new tab, and the panel says it opened', !!opened && shown !== null,
    `${seen()?.page?.url} · ${seen()?.tabs?.length} tabs (${before} before) · ${await page.run(`return ${status};`)}`);
  check('the fragment, with the key and the link, is gone from the address bar', (await page.run('return location.hash;')) === '');
  const sharedTab = seen()?.tabs?.find((tab) => tab.active);
  if (opened && sharedTab) {
    watcher.send({ t: 'tab', op: 'close', id: sharedTab.id });
    await watcher.until((s) => (s.tabs?.length ?? 0) === before);
  }
  if (quick) return;

  // Refusals: nothing reaches the TV, and the panel says why.
  const refused = async (name: string, fragment: string, expected: string) => {
    const url = seen()?.page?.url;
    const tabs = seen()?.tabs?.length;
    await share(fragment);
    const said = await page.until(`${status} === '${expected}'`, 5000);
    // The panel's status is the refusal itself: it is set where the panel decides not to send. That
    // nothing reached the TV is seen on the watcher, another connection, which no order ties to the
    // panel's (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md).
    const waited = await fixedWait(1500, 'the TV side is seen on a second connection');
    check(name, said !== null && seen()?.page?.url === url && seen()?.tabs?.length === tabs,
      `${await page.run(`return ${status};`)} · ${seen()?.page?.url}; ${waited}`);
  };
  await refused('a link without the key (a web page linking to this address) sends nothing',
    fragmentFor(`${loaderOrigin}/?no-key`, { k: null }), 'notYours');
  await refused('a link with another key sends nothing',
    fragmentFor(`${loaderOrigin}/?other-key`, { k: b64url(new Uint8Array(randomBytes(32))) }), 'notYours');
  await refused('an address replayed from history (its time more than two minutes old) sends nothing',
    fragmentFor(`${loaderOrigin}/?old`, { t: now(-5 * 60_000) }), 'old');
  await refused('a link that is not an http or https address sends nothing',
    `k=${key}&t=${now()}&open=${Buffer.from('javascript:alert(1)').toString('base64')}`, 'bad');

  // The Tab on Screen: the same tab, no new one. A page goes on screen first: with none (a fresh
  // simulator shows the start page) the link would need a new tab anyway.
  const base = `${loaderOrigin}/?base`;
  watcher.send({ t: 'open', text: base, newTab: true });
  await watcher.until((s) => s.page?.url === base);
  await page.run("window.tvRemote.shortcut.setTarget('tab'); return true;");
  const tabs = seen()?.tabs?.length ?? 0;
  const replaced = `${loaderOrigin}/?replaced`;
  await share(fragmentFor(replaced));
  const same = await watcher.until((s) => s.page?.url === replaced);
  check('with The Tab on Screen on, the link loads in the tab on screen', !!same && seen()?.tabs?.length === tabs,
    `${seen()?.tabs?.length} tabs (${tabs} before)`);
  await page.run("window.tvRemote.shortcut.setTarget('new'); return true;");
  await page.run('window.tvRemote.shortcut.forget(); return true;');
  await refused('after Forget Shortcut Keys, a link with the old key sends nothing',
    fragmentFor(`${loaderOrigin}/?forgotten`), 'notSetUp');
  // The tab opened for The Tab on Screen: every full run left it open until 2026-11-15.
  const baseTab = seen()?.tabs?.find((tab) => tab.url === replaced)?.id;
  if (baseTab) {
    watcher.send({ t: 'tab', op: 'close', id: baseTab });
    await watcher.until((s) => !s.tabs.some((tab) => tab.id === baseTab));
  }
}

/** Profiles in the panel: the active profile's picture at the pill's left opens Profiles; a tap
 *  on Guest switches the TV (the watcher sees it) and the panel follows, and the default profile
 *  comes back the same way. The PIN sheet is drawn from the state alone, so the page is handed a
 *  `pin`: the sheet opens with four dots, two of them filled, a key sends that one digit, and a
 *  state without `pin` closes it (e2e.mts types a real PIN over the same messages). */
async function checkProfiles(page: Page) {
  // A sheet that is closing stays in the page, marked data-exiting, until its exit animation ends,
  // which a window nobody sees may never run.
  const closed = (id: string) =>
    `(!document.getElementById('${id}') || !!document.getElementById('${id}').closest('[data-exiting]'))`;
  const chipNames = (name: string) =>
    `(document.getElementById('profile')?.getAttribute('aria-label') || '').includes(${JSON.stringify(name)})`;
  const name = watcher.state?.profile?.name ?? '';
  const chip = name ? await page.until(chipNames(name), 5000) : null;
  check('the panel shows the active profile\'s picture at the pill\'s left, named for VoiceOver', chip !== null,
    `${name}: ${await page.run("return document.getElementById('profile')?.getAttribute('aria-label') || 'no chip';")}`);
  const choose = async (id: string) => {
    await page.run("document.getElementById('profile').click(); return true;");
    const row = `document.querySelector('#profilesSheet [data-profile="${id}"]')`;
    const listed = await page.until(row, 5000);
    if (listed !== null) await page.run(`${row}.click(); return true;`);
    return listed !== null;
  };
  // Each wait's time, so a failure under load says which step ran out (2026-11-14: one merge-gate
  // run failed here after 20.7 s with nothing to say why; docs/bugs/2026-11-08-e2e-failed-under-load.md).
  let stepStart = Date.now();
  const took = () => { const ms = Date.now() - stepStart; stepStart = Date.now(); return ms; };
  const listedGuest = await choose('guest');
  const listedMs = took();
  const guest = await watcher.until((s) => s.profile?.guest === true, 15000);
  const switchedMs = took();
  const guestName = guest?.profile?.name ?? 'Guest';
  const followed = await page.until(`${closed('profilesSheet')} && ${chipNames(guestName)}`, 8000);
  check('Profiles lists Guest, and a tap on it switches the TV, with the panel still connected',
    listedGuest && !!guest && followed !== null,
    `${JSON.stringify(watcher.state?.profile)}; listed ${listedGuest} after ${listedMs} ms, TV on Guest ${!!guest} `
      + `after ${switchedMs} ms, panel followed ${followed !== null} after ${took()} ms`);
  const guestRefusal = watcher.next((m) => m.t === 'notice' && m.code === 'guest-bookmarks', 4000);
  watcher.send({ t: 'export' });
  check('Guest keeps no bookmarks: an export from the phone is refused', !!(await guestRefusal));
  await choose('default');
  const back = await watcher.until((s) => s.profile?.id === 'default', 15000);
  check('the default profile comes back from the panel the same way', !!back && (await page.until(isOpen, 5000)) !== null);

  // The panel takes each state whole, and the TV goes on sending states after the switch back (its
  // tabs and page come back over seconds): one that came after the handed state closed the sheet
  // before its dots were counted, and the check failed at random (0 filled,
  // docs/bugs/2026-12-04-e2e-secure-pin-sheet-closed-by-real-state.md). So the TV's states keep the
  // handed `pin` while the check runs, as the TV's own would while its pad is up, and are counted.
  await page.run(`const pin = { profile: 'Kids', digits: 2, step: 'current' };
    const panel = tvRemote.onmessage;
    const profilesSheet = document.getElementById('profilesSheet');
    window.wbPinCheck = { panel, real: 0,
      profiles: !profilesSheet ? 'gone' : profilesSheet.closest('[data-exiting]') ? 'closing' : 'open' };
    tvRemote.onmessage = (m) => {
      if (m.t !== 'state') return panel(m);
      window.wbPinCheck.real++;
      panel({ ...m, pin });
    };
    panel({ t: 'state', tabs: [], favorites: [], profiles: [], pin });
    return true;`);
  const sheet = await page.until("document.querySelectorAll('#pinSheet .pin-dot').length === 4", 5000);
  const filled = await page.run("return document.querySelectorAll('#pinSheet .pin-dot.on').length;");
  // No key when the sheet never opened (a busy Mac, 2026-11-14): then nothing is sent and the check
  // fails, instead of the click throwing and ending the run with no summary.
  const sent: unknown[] = await page.run(`
    const sent = []; const original = tvRemote.send; tvRemote.send = (m) => { sent.push(m); return original.call(tvRemote, m); };
    [...document.querySelectorAll('#pinSheet .pin-key')].find((b) => b.getAttribute('aria-label') === '7')?.click();
    await new Promise((done) => setTimeout(done, 300));
    tvRemote.send = original;
    return sent;`);
  const { real, profiles }: { real: number; profiles: string } = await page.run('const { panel, real, profiles } = '
    + 'window.wbPinCheck; tvRemote.onmessage = panel; delete window.wbPinCheck; return { real, profiles };');
  check('a pin in the state opens the PIN sheet with four dots, and a key sends that one digit',
    // Compared field by field: the key order of a message is not part of the protocol.
    sheet !== null && filled === 2 && sent.length === 1 && Object.keys(sent[0] as object).length === 2
      && (sent[0] as { t?: unknown }).t === 'pin' && (sent[0] as { digit?: unknown }).digit === 7,
    `${filled} filled, sent ${JSON.stringify(sent)}; ${real} state${real === 1 ? '' : 's'} from the TV meanwhile, each kept `
      + `the pin; Profiles was ${profiles} when the pin came`);
  await page.run("tvRemote.onmessage({ t: 'state', tabs: [], favorites: [], profiles: [] }); return true;");
  check('a state without pin closes the PIN sheet', (await page.until(closed('pinSheet'), 5000)) !== null);
}

/** The TV's search screen asks for text on the phone as a page's field does (C61; new-user
 *  walkthrough, 2026-12-17, finding 7): Type shows the prompt card, saying it is the search or a
 *  website and naming no field, and Go from the phone opens what was typed. Read by ids: the panel
 *  follows the Mac's language. */
async function checkSearchPrompt(page: Page) {
  const inToolbar = (text: string) => text.includes('focus: [toolbar.');
  const inSearch = (text: string) => text.includes('AddressSearchController');
  const now = await act({ t: 'ui' });
  if (!inToolbar(now.text) && !inSearch(now.text)) await act({ t: 'key', key: 'playpause' }, inToolbar);
  const opened = await act({ t: 'press', id: 'toolbar.address' }, inSearch);
  await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-keyboard')).click(); return true;");
  const card = await page.until("document.getElementById('prompt') && document.getElementById('promptText')", 8000);
  check('the TV\'s search screen shows the prompt card on the phone, naming no field',
    inSearch(opened.text) && card !== null && (await page.run("return !document.querySelector('#prompt b');")) === true,
    opened.error || opened.text.split('\n')[0]);
  const searched = `${loaderOrigin}/?searched-${Date.now()}`;
  await page.run(`const input = document.getElementById('promptText');
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, ${JSON.stringify(searched)});
    input.dispatchEvent(new Event('input', { bubbles: true }));
    await new Promise((done) => setTimeout(done, 100));
    input.form.querySelector('button[type=submit]').click(); return true;`);
  const loaded = await watcher.until((s) => s.page?.url === searched && !s.prompt, 10000);
  check('Go from the phone opens it on the TV and the card goes', !!loaded
    && (await page.until("!document.getElementById('prompt')", 5000)) !== null, watcher.state?.page?.url ?? 'no page');
  await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-layers')).click(); return true;");
}

/** Favorites and bookmark files in the panel (docs/remote.md, Bookmarks on the phone), from Tabs >
 *  Favorites: Add the Page on the TV; a bookmark file in three parts (a comment pads it past one
 *  message, and a 40 KB icon the phone must strip) whose preview counts two new favourites, one
 *  already there and one bookmarklet, and only Add changes the TV; rename, move up, export (the
 *  saved file holds the new title, the new order and the bar folder) and delete after the question.
 *  Everything it adds it deletes again. Texts are read by id and data attributes, never by their
 *  words: the panel follows the Mac's language. */
async function checkBookmarks(page: Page) {
  watcher.close();
  watcher.state = null;
  await watcher.open();
  await watcher.until(() => true);
  const seen = (): State | null => watcher.state;
  const favorites = () => seen()?.favorites ?? [];
  // The state carries the start page's favourites only (StartPageShelf.shownFavorites); a file's
  // favourites go after the others, past the shelf on a profile with many, so these checks read the
  // whole list from the Library.
  type Favorite = { id: string; title: string; url: string };
  let library: Favorite[] = [];
  const allFavorites = async (test: (list: Favorite[]) => boolean = () => true): Promise<Favorite[] | null> => {
    for (let i = 0; i < 40; i++) {
      const answer = watcher.next((m) => m.t === 'lib' && m.op === 'bookmarks', 8000);
      watcher.send({ t: 'lib', op: 'bookmarks' });
      library = (((await answer)?.items ?? []) as (Favorite & { fav: boolean })[]).filter((b) => b.fav);
      if (test(library)) return library;
      await sleep(200);
    }
    return null;
  };
  const stamp = Date.now();
  const onTV = `${loaderOrigin}/?favorite-${stamp}`;
  const a = `http://a.example/?e2e-${stamp}`;
  const b = `http://b.example/?e2e-${stamp}`;
  watcher.send({ t: 'open', text: onTV, newTab: true });
  await watcher.until((s) => s.page?.url === onTV);
  const tvTab = seen()?.tabs?.find((tab) => tab.active)?.id;

  // Tabs > Library > Favorites, and Bookmarks for the files (both pages of the Library sheet).
  const libraryPage = async (id: string) => {
    if (await page.run("return !!document.getElementById('librarySheetBack');")) {
      await page.run("document.getElementById('librarySheetBack').click(); return true;");
      await page.until("document.getElementById('libraryRoot')", 3000);
    }
    await page.run(`document.querySelector('#libraryRoot [data-page=${id}]').click(); return true;`);
  };
  await page.run("[...document.querySelectorAll('[role=tab]')].find((tab) => tab.querySelector('.lucide-layers')).click(); return true;");
  await page.until("document.getElementById('libraryButton')", 5000);
  await page.run("document.getElementById('libraryButton').click(); return true;");
  await page.until("document.getElementById('libraryRoot')", 5000);
  await libraryPage('favorites');
  const sheet = await page.until("document.getElementById('favAddPage') && !document.getElementById('favAddPage').disabled", 5000);
  await page.run("document.getElementById('favAddPage').click(); return true;");
  const added = await watcher.until((s) => s.favorites.some((f) => f.url === onTV), 8000);
  check('Tabs > Library > Favorites adds the page on the TV as a favourite', sheet !== null && !!added,
    `${favorites().length} favorites`);
  // The phone drew its own letters and colours (first-time walkthrough, 2026-12-16, finding 14).
  const tile = favorites().find((f) => f.url === onTV);
  check('the phone gets the start page\'s favourites with the TV\'s tiles: two rows at most, an address on the globe',
    favorites().length <= 12 && favorites()[0]?.url === onTV && tile?.letter === undefined && tile?.color === '#48484A'
      && favorites().every((f) => /^#[0-9A-F]{6}$/.test(f.color)), JSON.stringify(tile));
  await libraryPage('bookmarks');
  await page.until("document.getElementById('importButton')", 5000);

  const before = (await allFavorites())?.map((f) => f.url) ?? [];
  const file = ['<!DOCTYPE NETSCAPE-Bookmark-file-1>', `<!-- ${'x'.repeat(25000)} -->`, '<DL><p>',
    '<DT><H3 PERSONAL_TOOLBAR_FOLDER="true">Bookmarks bar</H3>', '<DL><p>',
    `<DT><A HREF="${a}" ICON="data:image/png;base64,${'A'.repeat(40000)}">Imported A</A>`,
    `<DT><A HREF="${b}">Imported B</A>`, `<DT><A HREF="${onTV}">Already there</A>`,
    '<DT><A HREF="javascript:void(0)">A bookmarklet</A>', '</DL><p>', '</DL><p>'].join('\n');
  const parts: unknown[] = await page.run(`
    const sent = []; const original = tvRemote.send; tvRemote.send = (m) => { if (m.t === 'import') sent.push(m.seq); return original.call(tvRemote, m); };
    const input = document.querySelector('#librarySheet input[type=file]');
    const files = new DataTransfer(); files.items.add(new File([${JSON.stringify(file)}], 'e2e-bookmarks.html', { type: 'text/html' }));
    input.files = files.files; input.dispatchEvent(new Event('change', { bubbles: true }));
    for (let i = 0; i < 50 && !document.querySelector('#importStatus[data-phase=preview], #importStatus[data-phase=failed]'); i++) {
      await new Promise((done) => setTimeout(done, 100));
    }
    tvRemote.send = original;
    return sent;`);
  const counts = await page.run(`return Object.fromEntries([...document.querySelectorAll('#importStatus [data-count]')]
    .map((row) => [row.dataset.count, Number(row.querySelector('dd').textContent)]));`);
  check('a bookmark file goes in parts, icons left out, and the TV previews it: 2 new, 1 already there, 1 skipped',
    JSON.stringify(parts) === "[0,1,2]" && counts.favorites === 2 && counts.duplicates === 1 && counts.skipped === 1
      && Object.keys(counts).length === 3
      && JSON.stringify((await allFavorites())?.map((f) => f.url)) === JSON.stringify(before),
    `parts ${JSON.stringify(parts)}, preview ${JSON.stringify(counts)}`);
  await page.run("document.getElementById('importAdd')?.click(); return true;");
  const merged = await allFavorites((list) => list.some((f) => f.url === a) && list.some((f) => f.url === b));
  const done = await page.until("document.querySelector('#importStatus[data-phase=done]')", 5000);
  check('Add merges it into the profile: the new favourites after the others, in the file\'s order',
    !!merged && done !== null && JSON.stringify(library.map((f) => f.url)) === JSON.stringify([...before, a, b]),
    JSON.stringify(library.map((f) => f.url).slice(-3)));
  await page.run("document.getElementById('importClose')?.click(); return true;");

  // Each row's "…" menu holds its edits (Library > Favorites). A closed dialog stays in the page while
  // its exit animation waits, which never runs in a window nobody sees: $live skips it.
  await page.run("window.$live = (s) => [...document.querySelectorAll(s)].find((e) => !e.closest('[data-exiting]')) || null; return true;");
  await libraryPage('favorites');
  const id = (url: string) => library.find((f) => f.url === url)?.id ?? '';
  const press = async (url: string, item: string) => {
    await page.until(`$live('[data-bm="${id(url)}"] [data-action=menu]')`, 5000);
    await page.run(`$live('[data-bm="${id(url)}"] [data-action=menu]').click(); return true;`);
    await page.until(`$live('[role=menu] [data-item=${item}]')`, 3000);
    await page.run(`$live('[role=menu] [data-item=${item}]').click(); return true;`);
  };
  await press(a, 'edit');
  await page.until("$live('#libEditTitle')", 5000);
  await page.run(`const input = $live('#libEditTitle');
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, '  Renamed A ');
    input.dispatchEvent(new Event('input', { bubbles: true }));
    await new Promise((done) => setTimeout(done, 100));
    $live('#libEditSave').click(); return true;`);
  const renamed = await allFavorites((list) => list.find((f) => f.url === a)?.title === 'Renamed A');
  check('a rename from the phone reaches the TV, trimmed', !!renamed, library.find((f) => f.url === a)?.title);
  await press(b, 'up');
  const moved = await allFavorites((list) => list.findIndex((f) => f.url === b) < list.findIndex((f) => f.url === a));
  check('Move Up puts the favourite one place earlier on the TV', !!moved);
  await libraryPage('bookmarks');
  await page.until("document.getElementById('exportButton')", 5000);

  // The loader's CSP allows no fetch of a blob: address, so the file is read from the Blob the
  // panel hands to URL.createObjectURL for its Save link.
  await page.run(`const original = URL.createObjectURL; window.__exported = null;
    URL.createObjectURL = (blob) => { window.__exported = blob; return original.call(URL, blob); };
    document.getElementById('exportButton').click(); return true;`);
  await page.until("document.getElementById('exportSave') && window.__exported", 8000);
  const exported = String(await page.run(`const link = document.getElementById('exportSave');
    return link.download + '\\n' + await window.__exported.text();`));
  const bar = exported.slice(exported.indexOf('PERSONAL_TOOLBAR_FOLDER="true"'));
  check('Export gives a Netscape bookmark file with the favourites in the bar folder, as the TV has them now',
    /^bookmarks-\d{4}-\d{2}-\d{2}\.html\n<!DOCTYPE NETSCAPE-Bookmark-file-1>/.test(exported) && bar.includes('>Renamed A</A>')
      && bar.indexOf(b.replace(/&/g, '&amp;')) < bar.indexOf(a.replace(/&/g, '&amp;')) && bar.indexOf(b) > 0,
    exported.slice(0, 60).replace(/\n/g, ' '));

  await libraryPage('favorites');
  for (const url of [a, b, onTV]) {
    await press(url, 'delete');
    await page.until("$live('[role=alertdialog] .btn.danger')", 5000);
    await page.run("$live('[role=alertdialog] .btn.danger').click(); return true;");
    await allFavorites((list) => !list.some((f) => f.url === url));
    await page.until("!$live('[role=alertdialog]')", 3000);
  }
  check('Delete, after its question, removes each favourite from the TV: nothing this check added is left',
    JSON.stringify(library.map((f) => f.url)) === JSON.stringify(before.filter((url) => url !== onTV)),
    `${library.length} favorites`);
  await page.run("$live('#librarySheet .sheet-head button[aria-label]:last-child')?.click(); return true;");
  if (tvTab) watcher.send({ t: 'tab', op: 'close', id: tvTab });
}

// 1. The public copy, over WebTransport.
timing.section('secure transport');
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
    const shown = await page.until("(document.getElementById('status') || {dataset: {}}).dataset.conn === 'open'", 5000);
    check('the panel shows that it is connected', shown !== null,
      await page.run("return (document.getElementById('status') || {}).textContent || 'no status pill';"));
    check('the panel is not marked unprotected', (await page.run("return !document.getElementById('unprotected');")) === true);
    // The panel runs with the table of the page's language, which the loader checked against its
    // pin for that language (bundle v2), and shows its strings.
    const tableFolder = join(root, 'Packages/BrowserCore/Sources/BrowserRemote/Panel/strings');
    const words: { language: string; lang: string; back: string | null } = await page.run(`return {
      language: navigator.language, lang: tvRemote.strings && tvRemote.strings.lang,
      back: (document.getElementById('keyBack') || { getAttribute: () => null }).getAttribute('aria-label') };`);
    const expected = pickLanguage(words.language || 'en', readdirSync(tableFolder).map((name) => name.replace(/\.json$/, '')));
    check("the panel runs with the table of the page's language, and shows its words",
      words.lang === expected && words.back === JSON.parse(readFileSync(join(tableFolder, `${expected}.json`), 'utf8')).back,
      `${words.language} reads ${words.lang}; Back is "${words.back}"`);
    check('right after pairing, the panel asks once for a name for this phone',
      (await page.until("document.getElementById('name')", 3000)) !== null);
    await expectNoGuide();
    await pressMenu(page, 'secure transport');
    await phoneGroup('profiles on the phone', () => checkProfiles(page));
    timing.section('profiles on the phone');
    await phoneGroup('managing profiles', () => checkManage({ page, watcher, check }));
    await phoneGroup('bookmarks', () => checkBookmarks(page));
    timing.section('the address from the phone');
    await phoneGroup('the address from the phone', () => checkEditAddress({ page, watcher, check, origin: loaderOrigin }));
    await phoneGroup('site CSS that loads an address', () => checkSiteCSSRefusal({ watcher, check }));
    timing.section('the search screen from the phone');
    await phoneGroup('the search screen from the phone', () => checkSearchPrompt(page));
    timing.section('the round trip');
    await phoneGroup('the round trip in This phone', () => checkRoundTrip({ page, check, secure: true }));
    timing.section('mouse mode');
    await phoneGroup('mouse mode on a computer', () => checkMouseMode({ page, watcher, check, origin: loaderOrigin }));
    if (!quick) {
      timing.section('the Library');
      await phoneGroup('the Library', () => checkLibrary({ page, watcher, check, origin: loaderOrigin }));
      timing.section('Settings on the phone');
      await phoneGroup('Settings on the phone', () => checkSettings({ page, watcher, check, origin: loaderOrigin }));
      timing.section('Add-ons on the phone');
      await phoneGroup('Add-ons on the phone', () => checkAddOns({ page, watcher, check, root, work, sim: sim! }));
      timing.section('My Filters on the phone');
      await phoneGroup('My Filters on the phone', () => checkFilters({ page, watcher, check, sim: sim! }));
      timing.section('subtitles from the phone');
      const server = wanted('subtitles from the phone') ? await startTestServer(root) : null;
      if (wanted('subtitles from the phone')) check('the test server answers, for the subtitle check\'s video', !!server);
      if (server) {
        try {
          await phoneGroup('subtitles from the phone', () => checkSubtitles({ page, watcher, check, act, testServer: server.origin }));
        } finally {
          server.stop();
        }
      }
      timing.section('Send to Phone and Diagnostics');
      await phoneGroup('Send to Phone and Diagnostics', () => checkSendToPhone({ page, watcher, check, act, sim, bundle, tvLog }));
    }
    await phoneGroup('Open on TV', () => checkOpenOnTV(page));
    if (only !== null) {
      page.close();
      if (groupsRun === 0) console.log(`ONLY  no group's name holds "${only}"`);
      finish(groupsRun === 0);
    }
    // Opened again: the credential connects, and the TV does not pair the phone a second time.
    const again = tvLog().length;
    await page.reload();
    const reopened = await page.until(`${isOpen} && document.documentElement.dataset.transport === 'secure'`);
    check('opened again, it connects with its own credential and is not paired twice',
      reopened !== null && !since(again).some((line) => line.includes('Phone paired')), since(again).join(' | '));
    await page.until("document.getElementById('status')", 3000);
    check('opened again, it does not ask for a name again', (await page.run("return !document.getElementById('name');")) === true);
  }
  page.close();
}
// `--only`, and the pairing failed: the groups it asked for could not run.
if (only !== null) finish(true);

timing.section('refusals');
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

// 4b. The code is one-time (after 3 and 4, which count the TV's requests: this page's QUIC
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
timing.section('own copy');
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
    await group(check, 'the round trip over the WebSocket', () => checkRoundTrip({ page, check, secure: false }));
    // Not in the quick tier: the scroll strip, "Not protected" with This Network, Add to Home Screen.
    if (!quick) {
      timing.section('own copy: more');
      await group(check, 'the scroll strip', () => checkScrollStrip(page));

      // 5a. "Not protected" closes for good on this phone (owner: seeing it once is enough), also
      //     after a reload, and comes back when the TV goes from Shared back to Home.
      const shown = await page.until("document.getElementById('unprotectedClose')", 3000);
      await page.run("document.getElementById('unprotectedClose').click(); return true;");
      const hidden = await page.until("!document.getElementById('unprotected')", 3000);
      await page.reload();
      await page.until(`${isOpen} && document.getElementById('status')`);
      await sleep(1500);
      const stillHidden = await page.run("return !document.getElementById('unprotected');");
      check('closing "Not protected" hides it, and it stays hidden on this phone after a reload',
        shown !== null && hidden !== null && stillHidden === true, `shown ${shown}, hidden ${hidden}, after reload ${!stillHidden ? 'shown' : 'hidden'}`);
      await sharedThenHome();
      const back = await page.until("document.getElementById('unprotected')", 8000);
      check('it shows again once the TV went from Shared back to Home', back !== null);

      // 5b. Add to Home Screen: the page holds a transfer address (this page's address with a one-time
      //     transfer secret from the TV) for its button to share or open in a new tab; its own address
      //     never changes. In a tab that address only says what to do; the Home Screen copy (its own
      //     storage, here a new WKWebView that reports itself standalone) pairs with it.
      // Add to Home Screen lives in This phone (the status pill opens it; the main screen has no chip,
      // owner 2026-11-08); its sheet's link carries the address.
      check('the main screen offers no Add to Home Screen chip', (await page.run("return !document.getElementById('home');")) === true);
      await page.run("document.querySelector('#status .who').click(); return true;");
      await page.until("document.getElementById('phoneHome')", 5000);
      await page.run("document.getElementById('phoneHome').click(); return true;");
      const ready = await page.until("document.getElementById('homeLink') && document.getElementById('homeLink').href.includes('x=')", 5000);
      const homeURL = String(await page.run("return (document.getElementById('homeLink') || {}).href || '';"));
      check('Add to Home Screen gets a transfer address ready, and this tab\'s address stays as it was',
        ready !== null && (await page.run('return location.hash;')) === '', homeURL.replace(/x=[^&]+/, 'x=…'));
      check('the transfer address holds no credential, only the transfer secret',
        !/[#&]s=/.test(homeURL) && !homeURL.includes(String(await page.run(
          "return Object.values(JSON.parse(localStorage.getItem('tvremote.v1.pairings') || '{}'))[0].secret;"))));
      const tabMark = tvLog().length;
      const tab = new Page(homeURL);
      const steps = await tab.until("/Add to Home Screen/.test((document.getElementById('boot') || {}).textContent || '')", 5000);
      const keptAddress = /x=/.test(String(await tab.run('return location.hash;')));
      tab.close();
      const homeMark = tvLog().length;
      const home = new Page(homeURL, true);
      const homeOpen = await home.until(`${isOpen} && document.documentElement.dataset.transport === 'local'`);
      const homePaired = homeOpen !== null && await logged(homeMark, 'Phone paired over the home network');
      // The barrier for "pairs nothing" (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md;
      // a wait of 1 s before): the transfer secret works once, so the Home Screen copy pairing with
      // it afterwards proves the tab did not, and the TV's log since the tab opened holds that one
      // pairing alone.
      const pairings = since(tabMark).filter((line) => line.includes('Phone paired')).length;
      check('opened in a tab, the transfer address says "Share → Add to Home Screen", keeps it, and pairs nothing',
        steps !== null && keptAddress && homePaired && pairings === 1,
        `${pairings} pairing${pairings === 1 ? '' : 's'} in the TV's log, the Home Screen copy's ${homePaired ? 'among them' : 'missing'}`);
      check('the Home Screen copy pairs with it as a phone of its own, with empty storage, and clears its address',
        homePaired && (await home.run('return location.hash;')) === '', since(homeMark).join(' | '));
      home.close();
      const shared = new Page(homeURL, true);
      const sharedTold = await shared.until("/already used/.test((document.getElementById('boot') || {}).textContent || '')", 10000);
      check('the same transfer address, added again later, pairs nobody', sharedTold !== null,
        await shared.run(bootText).catch(String));
      shared.close();
    }
    await group(check, 'a phone whose storage Safari deleted pairs again as the same phone', () => checkStorageLost(page, mark));
  }
  page.close();
}

/** Safari may delete the page's script-written storage (localStorage) and keep the cookie the TV
 *  set (docs/bugs/2026-11-08-safari-drops-pairing.md). The page here does what such a phone does:
 *  its storage is cleared as Safari would clear it, it scans the code again, and the TV replaces
 *  the old entry instead of listing the phone twice. `paired` is the log's length before this
 *  page's first pairing. */
async function checkStorageLost(page: Page, paired: number) {
  const count = (line: string | undefined) => Number(/\((\d+) paired\)/.exec(line ?? '')?.[1] ?? NaN);
  // The TV's count after everything since this page paired (the Home Screen copy adds one).
  const before = count(since(paired).filter((line) => /\(\d+ paired\)/.test(line)).at(-1));
  check('the TV\'s page gives the browser a mark its scripts cannot read (HttpOnly)',
    (await page.run('return document.cookie;')) === '', String(await page.run('return document.cookie;')));
  // What Safari deletes: localStorage (and the rest of the script-written storage), not the cookie.
  // Reloaded without it, the page holds no pairing and opens no socket, so the phone is no longer
  // connected, as a phone whose tab Safari had dropped would not be. (A hop through about:blank
  // would make the next load cross-site, which the TV refuses.)
  await page.run('localStorage.clear(); return true;');
  await page.reload();
  const asks = await page.until("/Not paired/.test((document.getElementById('boot') || {}).textContent || '')", 5000);
  const waited = await fixedWait(1500, 'the closed socket reaches the TV before the next enrolment');
  const scanned = await codeOnScreen();
  const mark = tvLog().length;
  // The scan: the same page loads again with the new code in its address.
  await page.run(`history.replaceState(null, '', '#${fragment({ v: 2, a: '127.0.0.1', w: webPort!, s: scanned ?? '' })}'); return true;`);
  await page.reload();
  const took = await page.until(`${isOpen} && document.documentElement.dataset.transport === 'local'`);
  const replaced = await logged(mark, 'its old entry replaced');
  const after = count(since(mark).find((line) => line.includes('its old entry replaced')));
  check('after a scan it pairs again, and the TV replaces its old entry: still listed once',
    asks !== null && !!scanned && took !== null && replaced && after === before,
    `${asks === null ? 'the emptied page did not ask for a scan; ' : ''}${before} paired before, ${after} after; ${waited}; TV: ${since(mark).join(' | ')}`);
}

timing.section('refusals: wrong hash');
// 2. A wrong certificate hash: the browser ends the TLS handshake, so the TV never sees a
//    request (nothing in its log) and the phone gets no panel. Run after 5, not before 3: the
//    reopened page of 1 leaves one session the TV ends 10 s later ("no token in time", seen in
//    every run on 2026-11-08), which must not fall inside this check's 8 s.
{
  const mark = tvLog().length;
  const page = new Page(`${loaderOrigin}/#${fragment({ ...pairing, c: b64url(new Uint8Array(randomBytes(32))) })}`);
  // A fixed wait: WebKit leaves a handshake against the wrong hash pending (its ready promise neither resolved nor rejected within 10 s, 2026-11-08), so there
  // is no failure to wait for, and the TV never sees a request it could refuse.
  const took = await page.until(isOpen, 8000);
  const waited = 'a fixed wait of 8 s: WebKit leaves the handshake pending';
  const lines = since(mark);
  check('a wrong certificate hash gets no session: the TV sees no request, the phone no panel', took === null
    && (await page.run('return !document.documentElement.dataset.transport;')) === true
    && !lines.some((line) => line.includes('Refused')), `${await page.run(bootText)}; TV: ${lines.join(' | ') || 'nothing'}; ${waited}`);
  page.close();
}

/** Types the short code shown under the QR code into a "Not paired" TV page; returns the page and
 *  the number it shows for the TV's question, or null. */
async function typeCode(short: string): Promise<{ page: Page; match: string | null }> {
  const page = new Page(`http://127.0.0.1:${webPort}/`);
  await page.until("document.getElementById('code')");
  await page.run(`document.getElementById('code').value = '${short.slice(0, 3)}-${short.slice(3)}';`
    + " document.querySelector('#boot form').requestSubmit(); return true;");
  await page.until("/shows \\d\\d/.test((document.getElementById('boot') || {}).textContent || '')", 10000);
  const text = String(await page.run(bootText));
  return { page, match: /shows (\d\d)/.exec(text)?.[1] ?? null };
}

/** Checks the TV's "Allow a new phone?" shows `match`, that a paired phone (the watcher) can neither
 *  see its buttons in its screen list nor press them, and that it is still open after trying. The
 *  launch's -WBPhoneRemoteAutoApprove answers it five seconds after it opened: only the Siri
 *  Remote can, and these checks have none. */
async function checkQuestion(match: string | null): Promise<{ asked: boolean; guarded: boolean }> {
  watcher.close();
  watcher.state = null;
  await watcher.open();
  await watcher.until(() => true);
  const read = async () => {
    const screen = watcher.next((m) => m.t === 'ui', 8000);
    watcher.send({ t: 'ui', all: true });
    return String((await screen)?.text ?? '');
  };
  // Every list the TV sends while the question is up counts, not only the last: one that named a
  // TV-only question's buttons was there for a moment
  // (docs/bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md). The one before is the
  // state the watcher has.
  const screens = recordScreens(watcher);
  const text = await read();
  const asked = !!match && text.includes('Allow a new phone?') && text.includes(`shows ${match}`);
  const askedAt = Date.now();
  const state = watcher.state as State | null;
  const lastListed = (state?.screen?.sections || []).some((section) =>
    section.controls.some((control) => control.l === 'Allow' || control.l === 'Deny'));
  const pressed = watcher.next((m) => m.t === 'ui', 8000);
  watcher.send({ t: 'press', id: 'tvOnly.approval.allow' });
  const answer = await pressed;
  const refused = typeof answer?.error === 'string' && !answer.result;
  const busy = watcher.next((m) => m.t === 'notice' && m.code === 'busy', 3000);
  watcher.send({ t: 'btn', b: 'select' });
  const stillOpen = (await read()).includes('Allow a new phone?');
  const listed = lastListed || screens.withControlsSince(askedAt).length > 0;
  screens.stop();
  return { asked, guarded: !listed && refused && !!(await busy) && stillOpen };
}

timing.section('typed code');
// 5c. A typed code (the one under the QR code), on the TV's own page with empty storage: the TV asks
//     "Allow a new phone?" with the number the page shows; Allow pairs it.
let typedCode = '';
if (!quick) {
  typedCode = await typedCodeOnScreen();
  const mark = tvLog().length;
  const { page, match } = await typeCode(typedCode);
  check('a typed code waits for the TV, and the page shows the number to compare', !!match, await page.run(bootText));
  const { asked, guarded } = await checkQuestion(match);
  check('the TV asks "Allow a new phone?" with the same number', asked);
  check('a paired phone neither lists its buttons nor presses them (agent press refused, Select busy)', guarded);
  const took = await page.until(`${isOpen} && document.documentElement.dataset.transport === 'local'`);
  check('after Allow on the TV the typed-code phone is paired and runs the panel',
    took !== null && await logged(mark, 'Typed-code phone allowed'), since(mark).join(' | '));
  page.close();
}

// 5d. The same typed code again: it was used.
if (!quick) {
  const page = new Page(`http://127.0.0.1:${webPort}/`);
  await page.until("document.getElementById('code')");
  await page.run(`document.getElementById('code').value = '${typedCode}';`
    + " document.querySelector('#boot form').requestSubmit(); return true;");
  const told = await page.until("/already used/.test((document.getElementById('boot') || {}).textContent || '')", 10000);
  check('a typed code works once: typed again it is refused as used', told !== null, await page.run(bootText));
  page.close();
}

// 5e. Deny: the next code typed, and Deny on the TV.
if (!quick) {
  const short = await typedCodeOnScreen();
  const mark = tvLog().length;
  const { page, match } = await typeCode(short);
  await checkQuestion(match);
  const told = await page.until("/did not allow/.test((document.getElementById('boot') || {}).textContent || '')", 10000);
  check('Deny on the TV refuses the typed-code phone (4403), and it says so', told !== null
    && !since(mark).some((line) => line.includes('Phone paired')), await page.run(bootText));
  page.close();
}

timing.section('backup and restore');
// 6b. Back Up and Restore from the phone (docs/remote.md, Backup and Restore): in the default
//     profile the panel backs up a favourite and an open tab, the file is read for what it must and
//     must not hold, and in a test profile the same panel restores it with Replace; the TV then has
//     them there. A foreign file and a large one (the upload's speed) go first. The app is launched
//     in each profile, and in the default one again for the checks after this.
if (!quick) await group(check, 'Back Up and Restore', checkBackupRestore);

async function checkBackupRestore() {
  watcher.close();
  const launch = (profile: string) => {
    relaunch(sim!, bundle, [...portLaunchArgs, '-WBPhoneRemoteSecret', b64url(secret),
      '-WBPhoneRemoteCode', b64url(code), '-WBAgentAccess', 'YES', '-WBRemoteLoaderURL', `${loaderOrigin}/`,
      '-WBProfile', profile, ...(profile === 'default' ? [] : ['-WBProfilePIN', 'none']), '-WBTestTimeScale', '0.5']);
  };
  const connect = async () => {
    const port = (await findPort('127.0.0.1', 20000, token)) ?? webPort!;
    const tv = new Watcher(port);
    // A launch can drop the first socket while the app comes to the front: try a few times.
    for (let tries = 0; ; tries++) {
      try {
        await tv.open();
        break;
      } catch (error) {
        if (tries === 4) throw error;
        await sleep(1000);
      }
    }
    await tv.until(() => true, 15000);
    const hello = tv.hello?.secure as { port: number; certs: string[] } | undefined;
    const page = new Page(`${loaderOrigin}/#${fragment({ ...pairing, w: port, p: hello?.port ?? secure!.port,
      c: (hello?.certs ?? secure!.certs).join(',') })}`);
    await page.until(`${isOpen} && document.getElementById('status')`, 20000);
    // The panel asks once for a name after pairing; it is not part of this check.
    await page.run("document.querySelector('#name .btn.plain')?.click(); return true;");
    return { tv, page };
  };
  const openSheet = async (page: Page, button: string, sheet: string) => {
    await page.run("document.getElementById('profile').click(); return true;");
    await page.until(`document.getElementById('${button}')`, 5000);
    await page.run(`document.getElementById('${button}').click(); return true;`);
    return page.until(`document.getElementById('${sheet}')`, 5000);
  };
  const selected = (page: Page) => page.run(`return [...document.querySelectorAll('#backupSections [data-section]')]
    .filter((row) => row.hasAttribute('data-selected')).map((row) => row.dataset.section);`);
  const toggle = (page: Page, sheet: string, section: string) =>
    page.run(`document.querySelector('#${sheet} [data-section=${section}] input').click(); return true;`);

  // In the default profile: a page on the TV and a favourite to find in the file.
  launch('default');
  let { tv, page } = await connect();
  const stamp = Date.now();
  const onTV = `${loaderOrigin}/?backup-${stamp}`;
  tv.send({ t: 'open', text: onTV, newTab: true });
  await tv.until((s) => s.page?.url === onTV);
  tv.send({ t: 'fav', op: 'add' });
  const favorite = await tv.until((s) => s.favorites.some((f) => f.url === onTV), 8000);
  await page.run(`window.__info = null; const original = tvRemote.onmessage;
    tvRemote.onmessage = (m) => { if (m.t === 'backup' && m.op === 'info') window.__info = m; original(m); }; return true;`);
  const sheet = await openSheet(page, 'backupButton', 'backupSheet');
  const rows = await page.until("document.querySelectorAll('#backupSections [data-section]').length === 8", 8000);
  const info = await page.run('return window.__info;') as { sections: { id: string; parts: Record<string, number> }[] } | null;
  const favorites = info?.sections.find((section) => section.id === 'bookmarks')?.parts.favorites;
  check('Profiles > Back Up This Profile lists the eight sections with what the TV counts in each',
    !!favorite && sheet !== null && rows !== null && favorites === favorite?.favorites.length,
    `${favorites} favorites counted, ${favorite?.favorites.length} on the TV`);
  check('Settings, bookmarks, website settings, block lists and add-ons are on; tabs, history and videos off',
    JSON.stringify(await selected(page)) === JSON.stringify(['settings', 'bookmarks', 'website', 'blockLists', 'addOns']),
    JSON.stringify(await selected(page)));
  const plain = await page.run("return !!document.getElementById('backupPrivacy') && !document.getElementById('backupHistoryWarning');");
  await toggle(page, 'backupSheet', 'history');
  const warned = await page.until("document.getElementById('backupHistoryWarning')", 3000);
  await toggle(page, 'backupSheet', 'history');
  check('the sheet says the file is not encrypted, and that it holds the history once History is on',
    plain === true && warned !== null && (await page.until("!document.getElementById('backupHistoryWarning')", 3000)) !== null);
  await toggle(page, 'backupSheet', 'tabs');
  await page.run(`const original = URL.createObjectURL; window.__saved = null;
    URL.createObjectURL = (blob) => { window.__saved = blob; return original.call(URL, blob); };
    document.getElementById('backupMake').click(); return true;`);
  const made = Date.now();
  await page.until("document.getElementById('backupSave') && window.__saved", 30000);
  const saved = String(await page.run(`const link = document.getElementById('backupSave');
    return link ? link.download + '\\n' + await window.__saved.text() : '';`));
  const name = saved.slice(0, saved.indexOf('\n'));
  const text = saved.slice(saved.indexOf('\n') + 1);
  let file: { format?: string; version?: number; sections?: Record<string, unknown> } = {};
  try { file = JSON.parse(text); } catch {}
  const sections = Object.keys(file.sections ?? {}).sort();
  const bookmarks = (file.sections?.bookmarks ?? []) as { url: string }[];
  const tabs = (file.sections?.tabs ?? []) as { url: string }[];
  // The block lists' section is three keys of the file: the choices, My Filters and the lists added by address.
  check('Back Up gives a JSON file named for the profile and the day, with the chosen sections, the favourite and the tab',
    /^WebBrowser-[A-Za-z0-9-]+-\d{4}-\d{2}-\d{2}\.json$/.test(name) && file.format === 'web-browser-profile-backup'
      && file.version === 1 && JSON.stringify(sections) === JSON.stringify(['addOns', 'blockLists', 'bookmarks', 'customLists', 'myFilters', 'savedPages', 'settings', 'tabs', 'website'])
      && bookmarks.some((b) => b.url === onTV) && tabs.some((t) => t.url === onTV),
    `${name}, ${text.length} bytes in ${Date.now() - made} ms, ${JSON.stringify(sections)}`);
  check('the file holds no pairing, credential or cookie', ![b64url(secret), b64url(code), 'pairedPhones',
    'binarycookies', 'wbsession', 'listState', 'profiles.list'].some((secretText) => text.includes(secretText)));
  // The default profile is left as it was.
  const id = tv.state?.favorites.find((f) => f.url === onTV)?.id;
  if (id) tv.send({ t: 'fav', op: 'delete', id });
  const tab = tv.state?.tabs.find((t) => t.url === onTV)?.id;
  if (tab) tv.send({ t: 'tab', op: 'close', id: tab });
  const cleaned = await tv.until((s) => !s.favorites.some((f) => f.url === onTV) && !s.tabs.some((t) => t.url === onTV), 5000);
  check('the backup check leaves the default profile as it found it', !!cleaned && cleaned.favorites.length === (favorite?.favorites.length ?? 0) - 1,
    `${cleaned?.favorites.length} favorites`);
  // The bookmarks are saved a second after a change and the session two: wait for both before the
  // relaunch ends the app.
  await sleep(3000);
  page.close();
  tv.close();

  // In a test profile: a foreign file, a large one, then the backup with Replace.
  launch('e2eb4c00');
  ({ tv, page } = await connect());
  // Each upload waits for the TV's answer to it (a preview or a refusal), counted as it arrives.
  await page.run(`window.__answers = 0; const original = tvRemote.onmessage;
    tvRemote.onmessage = (m) => { original(m); if (m.t === 'restore' && (m.op === 'preview' || m.op === 'failed')) window.__answers++; };
    return true;`);
  const upload = (content: string, fileName: string, ms = 15000) => page.run(`
    const answers = window.__answers;
    const input = document.querySelector('#restoreSheet input[type=file]');
    const files = new DataTransfer(); files.items.add(new File([${JSON.stringify(content)}], '${fileName}', { type: 'application/json' }));
    input.files = files.files; input.dispatchEvent(new Event('change', { bubbles: true }));
    const start = Date.now();
    while (Date.now() - start < ${ms} && window.__answers === answers) await new Promise((done) => setTimeout(done, 50));
    const took = Date.now() - start;
    await new Promise((done) => setTimeout(done, 300));
    return { ms: took, phase: document.querySelector('#restoreFile') ? 'preview' : document.querySelector('#restoreStatus')?.dataset.phase };`);
  const restoreSheet = await openSheet(page, 'restoreButton', 'restoreSheet');
  const foreign = await upload('<!DOCTYPE NETSCAPE-Bookmark-file-1><DL></DL>', 'bookmarks.json') as { phase?: string };
  check('Restore refuses a file that is not a backup, and says so', restoreSheet !== null && foreign.phase === 'failed',
    JSON.stringify(foreign));
  // 8 MB the TV ignores (an unknown key), to time the upload the size cap rests on.
  const large = JSON.stringify({ format: 'web-browser-profile-backup', version: 1, padding: 'x'.repeat(8 * 1024 * 1024),
    sections: { settings: {} } });
  const big = await upload(large, 'large.json', 60000) as { ms: number; phase?: string };
  check('a large file goes in parts within the message rate and is read', big.phase === 'preview',
    `8 MB in ${(big.ms / 1000).toFixed(1)} s, ${(8 / (big.ms / 1000)).toFixed(2)} MB/s`);
  // A userscript record with no code, switched on, its address and digest the file's own: the
  // TV fetches such code again at a later launch, so the record must wait for the TV's Restored
  // Add-ons question as code that came with the file does (docs/storage.md, Backup).
  const heldID = randomUUID().toUpperCase();
  const withHeld = JSON.parse(text);
  withHeld.sections.addOns.userscripts.push({ files: {}, record: { id: heldID, name: 'e2e held', namespace: 'e2e.example',
    version: '1', sourceURL: 'https://scripts.example/held.user.js', sha256: 'a'.repeat(64), bytes: 10, requires: [],
    isEnabled: true, runsInPrivateTabs: false, isBuiltIn: false } });
  const mark = tvLog().length;
  const preview = await upload(JSON.stringify(withHeld), name) as { phase?: string };
  const listed = await page.run("return [...document.querySelectorAll('#restoreSections [data-section]')].map((row) => row.dataset.section);");
  check('the preview lists each section of the file, Merge chosen, and changes nothing on the TV yet',
    preview.phase === 'preview' && JSON.stringify(listed) === JSON.stringify(['settings', 'bookmarks', 'website', 'blockLists', 'addOns', 'tabs'])
      && (await page.run("return !!document.querySelector('#restoreSheet .choice-merge[data-selected]');")) === true
      && !tv.state?.favorites.some((f) => f.url === onTV),
    JSON.stringify(listed));
  await page.run("document.querySelector('#restoreSheet .choice-replace input').click(); return true;");
  await page.until("document.querySelector('#restoreSheet .choice-replace[data-selected]')", 3000);
  await page.run("document.getElementById('restoreApply').click(); return true;");
  await page.until("document.querySelector('[role=alertdialog] .btn.danger')", 5000);
  await page.run("document.querySelector('[role=alertdialog] .btn.danger').click(); return true;");
  const done = await page.until("document.querySelector('#restoreStatus[data-phase=done]')", 30000);
  const restored = await tv.until((s) => s.favorites.some((f) => f.url === onTV) && s.tabs.some((t) => t.url === onTV), 15000);
  check('after one confirmation Replace restores into the test profile: the favourite and the tab are there',
    done !== null && !!restored && restored.profile?.id === 'e2eb4c00'
      && await logged(mark, 'Restored a backup from a phone (replace)'),
    `${tv.state?.favorites.length} favorites, ${tv.state?.tabs.length} tabs; ${since(mark).filter((l) => l.includes('backup')).join(' | ')}`);
  check('the phone that restored is still connected and unlocked',
    (await page.run(`return ${isOpen} && !document.getElementById('lockScreen');`)) === true);
  const addOns = tv.next((m) => m.t === 'addons' && m.op === 'list', 8000);
  tv.send({ t: 'addons', op: 'list' });
  const scripts = ((await addOns) as { scripts?: { id: string; on: boolean }[] } | null)?.scripts ?? [];
  const held = scripts.find((script) => script.id === heldID);
  check('a restored userscript without its code is there switched off, waiting for the TV',
    !!held && held.on === false, JSON.stringify(held ?? scripts.map((script) => script.id)));
  if (held) tv.send({ t: 'addons', op: 'delete', kind: 'script', id: heldID });
  page.close();
  tv.close();
  launch('default');
  await findPort('127.0.0.1', 20000, token);
}

timing.section('PIN lock');
// 7. A profile with a PIN (owner, 2026-11-08): every phone session starts locked, sees only the
//    profile's name and its own pad, and is refused everything else; the PIN typed in the panel
//    unlocks that session, whose controls then work. The app is relaunched in a test profile with
//    a PIN (-WBProfilePIN), then once more in the default profile, so later launches open no picker.
{
  watcher.close();
  const launchIn = (...extra: string[]) => {
    relaunch(sim, bundle, [...portLaunchArgs, '-WBPhoneRemoteSecret', b64url(secret),
      '-WBPhoneRemoteCode', b64url(code), '-WBRemoteLoaderURL', `${loaderOrigin}/`, ...extra]);
  };
  launchIn('-WBProfile', 'e2e5ec00', '-WBProfilePIN', '1234');
  const port = await findPort('127.0.0.1', 20000, token);
  const phone = new Watcher(port ?? webPort);
  await phone.open();
  const locked = await phone.until((s) => s.phoneLocked === true, 15000);
  check('a session to a profile with a PIN starts locked: the profile and its pad, no tabs, page or screen',
    !!locked && locked.tabs.length === 0 && !locked.page && !locked.screen && locked.pin?.digits === 0,
    JSON.stringify(locked).slice(0, 200));
  const refusal = phone.next((m) => m.t === 'notice' && m.code === 'locked', 4000);
  phone.send({ t: 'tab', op: 'new' });
  check('anything but a PIN key from a locked session answers locked', !!(await refusal));
  // `locked` is the TV's answer to the export itself, given where a file would be made: no file came
  // before it, and none can come after (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md;
  // a 2 s wait for no file before).
  let exported = false;
  const watchExport = (m: Message) => { if (m.t === 'export') exported = true; };
  phone.listeners.push(watchExport);
  const exportRefused = phone.next((m) => m.t === 'notice' && m.code === 'locked', 4000);
  phone.send({ t: 'export' });
  const refusedExport = await exportRefused;
  phone.listeners = phone.listeners.filter((listener) => listener !== watchExport);
  check('a locked session gets no bookmarks: export answers locked, and no file', !!refusedExport && !exported);

  const hello = phone.hello?.secure as { port: number; certs: string[] } | undefined;
  const page = new Page(`${loaderOrigin}/#${fragment({ ...pairing, w: port ?? webPort, p: hello?.port ?? secure.port,
    c: (hello?.certs ?? secure.certs).join(',') })}`);
  const lockScreen = await page.until(`${isOpen} && document.getElementById('lockScreen') && document.querySelectorAll('#lockScreen .pin-key').length === 11`, 20000);
  check('the panel opens on its lock screen, with the pad', lockScreen !== null,
    lockScreen === null ? await page.run(bootText).catch(String) : '');
  // The rest drives that panel: without it the next call throws and the run ends with no summary.
  if (lockScreen === null) finish(true);
  // Open on TV while locked (docs/design/open-on-tv.md): the link waits for the PIN, the lock
  // screen says so, and nothing reaches the TV until this phone is unlocked.
  const shareKey = /#k=([A-Za-z0-9_-]{43})$/.exec(await page.run('return window.tvRemote.shortcut.add();'))?.[1];
  const sharedWhileLocked = `${loaderOrigin}/?while-locked`;
  await page.run(`location.hash = ${JSON.stringify(`k=${shareKey}&t=${new Date().toISOString()}&open=${
    Buffer.from(sharedWhileLocked).toString('base64')}`)}; return true;`);
  const waits = await page.until("(document.getElementById('share') || { dataset: {} }).dataset.status === 'locked' && document.getElementById('lockScreen')", 5000);
  check('a link shared while the phone is locked waits, and the lock screen says to unlock', waits !== null,
    await page.run("return (document.getElementById('share') || {}).textContent || 'no banner';"));
  await page.run(`for (const d of ['1', '2', '3', '4']) {
      [...document.querySelectorAll('#lockScreen .pin-key')].find((b) => b.getAttribute('aria-label') === d).click();
      await new Promise((done) => setTimeout(done, 150));
    } return true;`);
  const unlocked = await page.until("!document.getElementById('lockScreen') && document.getElementById('status')", 10000);
  check('the PIN typed in the panel unlocks its session: the panel runs', unlocked !== null);
  // Its own answer, not the last state it got: a command from it is still answered `locked`. The
  // panel's unlock came first, and the TV handles messages in order
  // (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md).
  const stillLocked = phone.next((m) => m.t === 'notice' && m.code === 'locked', 8000);
  phone.send({ t: 'tab', op: 'new' });
  check('the other session is still locked meanwhile', phone.state?.phoneLocked === true && !!(await stillLocked));
  for (const digit of [1, 2, 3, 4]) phone.send({ t: 'pin', digit });
  const open = await phone.until((s) => !s.phoneLocked && s.tabs.length > 0, 10000);
  const arrived = await phone.until((s) => s.tabs.some((tab) => tab.url === sharedWhileLocked), 10000);
  check('once the PIN is typed on the phone, the waiting link opens on the TV, once',
    !!arrived && arrived.tabs.filter((tab) => tab.url === sharedWhileLocked).length === 1
      && (await page.until("(document.getElementById('share') || { dataset: {} }).dataset.status === 'opened'", 5000)) !== null,
    JSON.stringify(phone.state?.tabs.map((tab) => tab.url)));
  await page.run('window.tvRemote.shortcut.forget(); return true;');
  const before = open?.tabs.length ?? 0;
  await page.run("tvRemote.send({ t: 'tab', op: 'new' }); return true;");
  const more = await phone.until((s) => s.tabs.length > before, 10000);
  check('controls from the unlocked panel work: its new tab opens on the TV', !!open && !!more,
    `${before} -> ${phone.state?.tabs.length}`);
  // Unlocked to use the profile is not unlocked to change it: an edit asks for the PIN again.
  await group(check, 'a profile edit asks for the PIN', () => checkManagePIN({ page, watcher: phone, check, id: 'e2e5ec00', pin: '1234' }));
  page.close();
  phone.close();

  // The same lock as a pattern (owner, 2026-11-15): 5 steps, U L D R U. The locked session's pad
  // says pattern and how many dots, never which steps; digits do nothing on it; the panel's lock
  // screen shows four arrows, and the steps entered there unlock that session.
  launchIn('-WBProfile', 'e2e5ec00', '-WBProfilePIN', 'ULDRU');
  const patternPort = await findPort('127.0.0.1', 20000, token);
  const patternPhone = new Watcher(patternPort ?? webPort);
  await patternPhone.open();
  const patternLocked = await patternPhone.until((s) => s.phoneLocked === true && s.pin?.kind === 'pattern', 15000);
  check('a session to a profile with a pattern starts locked; its pad says pattern and 5 dots, never which steps',
    !!patternLocked && patternLocked.pin?.of === 5 && patternLocked.pin.digits === 0
      && Object.keys(patternLocked.pin).every((key) => ['profile', 'digits', 'step', 'kind', 'of', 'msg'].includes(key)),
    JSON.stringify(patternLocked?.pin));
  for (const digit of [1, 2, 3, 4]) patternPhone.send({ t: 'pin', digit });
  patternPhone.send({ t: 'pin', dir: 'U' });
  const oneStep = await patternPhone.until((s) => s.pin?.digits === 1, 5000);
  check('digits do nothing on a pattern\'s pad; one arrow fills one dot', !!oneStep, JSON.stringify(patternPhone.state?.pin));
  for (const dir of ['D', 'D', 'D', 'D']) patternPhone.send({ t: 'pin', dir });
  const wrongPattern = await patternPhone.until((s) => s.phoneLocked === true && s.pin?.msg === 'wrong', 5000);
  check('a wrong pattern says so and the session stays locked', !!wrongPattern, JSON.stringify(patternPhone.state?.pin));
  const patternHello = patternPhone.hello?.secure as { port: number; certs: string[] } | undefined;
  const patternPage = new Page(`${loaderOrigin}/#${fragment({ ...pairing, w: patternPort ?? webPort,
    p: patternHello?.port ?? secure.port, c: (patternHello?.certs ?? secure.certs).join(',') })}`);
  const arrows = await patternPage.until(`${isOpen} && document.querySelectorAll('#lockScreen #patternKeys [data-dir]').length === 4 && document.querySelectorAll('#lockScreen .pin-dot').length === 5`, 20000);
  check('the panel\'s lock screen shows four arrows and five dots for a pattern', arrows !== null,
    arrows === null ? await patternPage.run(bootText).catch(String) : '');
  if (arrows !== null) {
    await patternPage.run(`for (const d of ['U', 'L', 'D', 'R', 'U']) {
        document.querySelector('#patternKeys [data-dir="' + d + '"]').click();
        await new Promise((done) => setTimeout(done, 150));
      } return true;`);
  }
  const patternOpen = await patternPage.until("!document.getElementById('lockScreen') && document.getElementById('status')", 10000);
  check('the pattern entered with the panel\'s arrows unlocks its session: the panel runs', patternOpen !== null);
  patternPage.close();
  patternPhone.close();
  launchIn('-WBProfile', 'default');
  // Until the default profile runs (its server answers): a fixed 3 s before.
  await findPort('127.0.0.1', 20000, token);
}

timing.section('delete the open profile');
// 7b. Deleting the open profile opens the default one; with a PIN on the default profile that is
//     behind the TV's locked picker, and every phone session locks again
//     (docs/bugs/2026-11-10-delete-active-opens-default-without-pin.md: the default profile's pages
//     showed at once). The default profile gets a PIN for this (-WBProfilePIN works for it), the
//     panel deletes a test profile that is open, and the default profile's PIN goes again. The
//     watcher is the test phone, which -WBPhoneRemoteSessionUnlocked exempts from the session
//     locks, so it can read the TV's screen.
{
  const launchIn = (...extra: string[]) => {
    relaunch(sim, bundle, [...portLaunchArgs, '-WBPhoneRemoteSecret', b64url(secret),
      '-WBPhoneRemoteCode', b64url(code), '-WBRemoteLoaderURL', `${loaderOrigin}/`, '-WBAgentAccess', 'YES',
      '-WBPhoneRemoteSessionUnlocked', 'YES', ...extra]);
  };
  const doomed = 'e2ede1e0';
  launchIn('-WBProfile', 'default', '-WBProfilePIN', '4321');
  {
    // Room for the test profile: with the TV's five taken a launch naming a new one opens another.
    const room = new Watcher((await findPort('127.0.0.1', 20000, token)) ?? webPort);
    for (let tries = 0; ; tries++) {
      try {
        await room.open();
        break;
      } catch (error) {
        if (tries === 4) throw error;
        await sleep(1000);
      }
    }
    await room.until(() => true, 10000);
    await makeRoom(room, 1, ['e2e5ec00', 'e2eb4c00', doomed]);
    room.close();
  }
  launchIn('-WBProfile', doomed, '-WBProfilePIN', 'none');
  const port = await findPort('127.0.0.1', 20000, token);
  const tv = new Watcher(port ?? webPort);
  // A launch can drop the first socket while the app comes to the front: try a few times.
  for (let tries = 0; ; tries++) {
    try {
      await tv.open();
      break;
    } catch (error) {
      if (tries === 4) throw error;
      await sleep(1000);
    }
  }
  const opened = await tv.until((s) => s.profile?.id === doomed && !s.phoneLocked, 15000);
  const hello = tv.hello?.secure as { port: number; certs: string[] } | undefined;
  const page = new Page(`${loaderOrigin}/#${fragment({ ...pairing, w: port ?? webPort, p: hello?.port ?? secure.port,
    c: (hello?.certs ?? secure.certs).join(',') })}`);
  const ready = await page.until(`${isOpen} && document.getElementById('profile') && !document.getElementById('lockScreen')`, 20000);
  await page.run("document.querySelector('#name .btn.plain')?.click(); return true;");
  const asked = ready !== null && !!opened && await deleteFromPhone(page, doomed);
  const after = await tv.until((s) => s.profile?.id === 'default' && !(s.profiles ?? []).some((p) => p.id === doomed), 15000);
  const lockedPage = await page.until("document.getElementById('lockScreen')", 10000);
  check('the phone deletes the open profile, and the default one with a PIN locks the phone', asked && !!after
    && lockedPage !== null, `${JSON.stringify(tv.state?.profile)}; lock screen ${lockedPage !== null}`);
  const answer = tv.next((m) => m.t === 'ui', 8000);
  tv.send({ t: 'ui' });
  const screen = (await answer) ?? { t: 'ui', error: 'no answer' };
  const seen = tv.state;
  check('the TV shows the locked picker on the default profile\'s card, and the phone none of its pages',
    String(screen.text ?? '').includes('[profiles.card.default]') && !seen?.page && (seen?.tabs ?? []).length === 0,
    `${String(screen.text ?? screen.error ?? '').split('\n').slice(0, 3).join(' | ')}; page ${JSON.stringify(seen?.page)}`);
  page.close();
  tv.close();
  launchIn('-WBProfile', 'default', '-WBProfilePIN', 'none');
  await findPort('127.0.0.1', 20000, token);
}

timing.section('a fake TV');
// 7b. A host that holds a certificate the page pinned but not the pairing's key
//     (docs/bugs/2026-12-03-loader-trusts-unproven-tv.md): the built loader in WebKit, with a fake TV
//     (fake-tv.mts) in place of WebTransport before its script runs, and a pairing in its storage.
//     The TV is not involved. A refusal shows as the loader ending the session on the "scan again"
//     screen, a take as its asking for the panel; each check waits for one or the other.
{
  const hash = (label: string) => b64url(new Uint8Array(createHash('sha256').update(label).digest()));
  const [inUse, next, fakeA, fakeB] = ['in use', 'next', 'fake', 'fake next'].map(hash);
  const credential = b64url(new Uint8Array(randomBytes(32)));
  const now = Date.now();
  const stored = { 'tv.local:47801': { host: 'tv.local', web: 47801, port: 47801, certs: [inUse, next], provenAt: now - 3_600_000,
    certsAt: now - 3_600_000, secret: credential, enrolled: true, used: now } };
  const settled = "window.__fakeTV && (__fakeTV.closedByLoader || __fakeTV.sent.includes('bundle') || __fakeTV.sent.includes('enrol'))";
  const play = async (name: string, scenario: FakeTVScenario) => {
    const script = join(work, `fake-tv-${name}.js`);
    writeFileSync(script, `(${installFakeTV.toString()})(${JSON.stringify({ stored, ...scenario })});`);
    const page = new Page(`${loaderOrigin}/`, false, script);
    const took = await page.until(settled, 10000);
    const seen = await page.run(`const p = JSON.parse(localStorage.getItem('tvremote.v1.pairings') || '{}')['tv.local:47801'] || {};
      return { sent: __fakeTV.sent, closedByLoader: __fakeTV.closedByLoader, secret: p.secret, certs: p.certs,
        provenAt: p.provenAt, scan: /match the TV's certificate/.test((document.getElementById('boot') || {}).textContent || '') };`)
      .catch((error) => ({ error: String(error) }));
    page.close();
    return { took, ...seen } as { took: number | null; sent: string[]; closedByLoader: boolean; secret: string; certs: string[];
      provenAt: number; scan: boolean; error?: string };
  };
  const refused = (got: Awaited<ReturnType<typeof play>>) => got.took !== null && got.closedByLoader && got.scan
    && JSON.stringify(got.sent) === '["auth","proof"]' && got.secret === credential
    && JSON.stringify(got.certs) === JSON.stringify([inUse, next]) && got.provenAt === stored['tv.local:47801'].provenAt;
  const detail = (got: Awaited<ReturnType<typeof play>>) => got.error ?? `sent ${JSON.stringify(got.sent)}, closed by the loader `
    + `${got.closedByLoader}, scan screen ${got.scan}, credential kept ${got.secret === credential}, hashes ${JSON.stringify(got.certs)}`;
  const control = await play('proven', { secret: credential, afterProof: [{ hello: { mac: 'valid', certs: [inUse, next] } }] });
  check('a positive control: the built loader opens a session with a TV that proves the key, and asks for the panel',
    control.took !== null && control.sent.includes('bundle') && control.secret === credential, detail(control));
  const noProof = await play('no-proof', { afterProof: [{ hello: { mac: 'none', certs: [fakeA, fakeB] } }] });
  check('a hello without the TV\'s proof opens nothing: the loader ends the session, keeps the pairing and its hashes, and asks for a scan',
    refused(noProof), detail(noProof));
  const wrongProof = await play('wrong-proof', { afterProof: [{ hello: { mac: 'wrong', certs: [fakeA, fakeB] } }] });
  check('a hello whose proof another secret made is refused the same way', refused(wrongProof), detail(wrongProof));
  const enrolled = await play('enrolled', {
    afterProof: [{ hello: { mac: 'none', certs: [fakeA, fakeB], enrol: true } }],
    afterEnrol: [{ send: { t: 'enrolled', secret: b64url(new Uint8Array(randomBytes(32))) } }],
  });
  check('a fake TV that asks a paired phone to enrol gets no enrolment, and its credential replaces nothing',
    refused(enrolled) && !enrolled.sent.includes('enrol'), detail(enrolled));
}

timing.section('refusals: the token alone');
// 8. The secure transport wants a proof made with the secret, not the token (S5,
//    docs/design/2026-11-16-loader-transport-security.md). The test phone's token is what its Home
//    WebSocket shows in the clear (the watcher sends it as a protocol name). Last, so the two failed
//    pairings it counts cannot lock out a later check. A page at the loader's origin runs its own
//    WebTransport client: with the right proof it gets a hello that proves the key back (so the
//    client works, and the TV proves itself), with only the token no session. Then the loader, from
//    a link that pins a hash that is not the TV's, gets 4409.
{
  const probe = (wrongMac: boolean) => `
    const b = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(s.length / 4) * 4, '=')), (c) => c.charCodeAt(0));
    const u = (bytes) => btoa(String.fromCharCode(...bytes)).replace(/\\+/g, '-').replace(/\\//g, '_').replace(/=+$/, '');
    const enc = new TextEncoder();
    const join = (...parts) => { const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0)); let i = 0; for (const p of parts) { out.set(p, i); i += p.length; } return out; };
    const secret = b(${JSON.stringify(b64url(secret))});
    const token = u(new Uint8Array(await crypto.subtle.digest('SHA-512', join(enc.encode('tvremote/v1/token'), secret))).slice(0, 18));
    const certs = ${JSON.stringify(secure!.certs)};
    const wt = new WebTransport('https://127.0.0.1:${secure!.port}/tvremote/v1', { serverCertificateHashes: certs.map((h) => ({ algorithm: 'sha-256', value: b(h) })) });
    await wt.ready;
    const stream = await wt.createBidirectionalStream();
    const writer = stream.writable.getWriter();
    const frame = (m) => { const body = enc.encode(JSON.stringify(m)); const out = new Uint8Array(4 + body.length); new DataView(out.buffer).setUint32(0, body.length); out.set(body, 4); return out; };
    wt.closed.catch(() => {});
    await writer.write(frame({ t: 'auth', v: 2, token }));
    const reader = stream.readable.getReader();
    let buffer = new Uint8Array();
    const seen = [];
    const nonce = crypto.getRandomValues(new Uint8Array(32));
    let challenge = null;
    const key = await crypto.subtle.importKey('raw', new Uint8Array(await crypto.subtle.digest('SHA-512', join(enc.encode('tvremote/v2/auth'), secret))).slice(0, 32), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify']);
    const deadline = Date.now() + 8000;
    while (Date.now() < deadline) {
      const { value, done } = await Promise.race([reader.read().catch((e) => { seen.push('read error ' + (e && (e.message || e.name))); return { done: true }; }), new Promise((r) => setTimeout(() => r({ done: true }), Math.max(0, deadline - Date.now())))]);
      if (done) break;
      buffer = join(buffer, value);
      while (buffer.length >= 4) {
        const n = new DataView(buffer.buffer, buffer.byteOffset).getUint32(0);
        if (buffer.length < 4 + n) break;
        const m = JSON.parse(new TextDecoder().decode(buffer.slice(4, 4 + n)));
        buffer = buffer.slice(4 + n);
        seen.push(m.t === 'close' ? 'close ' + m.code : m.t);
        if (m.t === 'challenge') {
          challenge = b(m.ch);
          const mac = ${wrongMac} ? token : u(new Uint8Array(await crypto.subtle.sign('HMAC', key, join(enc.encode('tvremote/v2/proof\\n'), challenge, enc.encode(certs.join(','))))));
          await writer.write(frame({ t: 'proof', certs, mac, nonce: u(nonce) }));
        }
        if (m.t === 'hello') {
          /* The TV's proof of the key: its MAC over the challenge, this nonce and the hashes it names. */
          const proven = typeof m.mac === 'string' && Array.isArray(m.certs) && await crypto.subtle.verify('HMAC', key, b(m.mac),
            join(enc.encode('tvremote/v2/hello\\n'), challenge, nonce, enc.encode(m.certs.join(','))));
          seen.push(proven ? 'proven' : 'not proven');
          try { wt.close(); } catch {}
          return seen;
        }
      }
    }
    const closed = await Promise.race([wt.closed.then((info) => info.closeCode ?? 0, (e) => 'rejected ' + (e && (e.message || e.name)) + ' ' + (e && e.streamErrorCode)), new Promise((r) => setTimeout(() => r(-2), 3000))]);
    seen.push('session ' + closed);
    try { wt.close(); } catch {}
    return seen;`;
  /** A challenge, then the refusal: the TV's last message on the stream, or the session's close code,
   *  which is what the loader reads when WebKit drops the stream's last bytes. No hello either way. */
  const refusedWith = (seen: unknown, code: number) => Array.isArray(seen) && seen[0] === 'challenge'
    && !seen.includes('hello') && seen.includes(`close ${code}`);
  const page = new Page(`${loaderOrigin}/`);
  await page.until("document.getElementById('boot')");
  const right = await page.run(probe(false)).catch(String);
  check('the secure transport opens for a proof made with the secret (the probe works), and the TV\'s hello proves the key back',
    JSON.stringify(right) === '["challenge","hello","proven"]', JSON.stringify(right));
  let mark = tvLog().length;
  const tokenOnly = await page.run(probe(true)).catch(String);
  // The refusal's code must reach the page on the stream: with the FIN sent alongside it, WebKit
  // dropped it after a challenge and the loader took the refusal for a lost connection.
  check('the token a Home-mode WebSocket shows opens no secure session (4401)',
    refusedWith(tokenOnly, 4401) && await logged(mark, 'secure session with a wrong proof'),
    `${JSON.stringify(tokenOnly)}; TV: ${since(mark).join(' | ')}`);
  page.close();
  // The loader itself, opened from a link that pins a hash next to the TV's (a crafted link): the
  // TV refuses its right proof with 4409, and the loader keeps the pairing and asks for a new scan.
  mark = tvLog().length;
  const fake = b64url(new Uint8Array(randomBytes(32)));
  const crafted = new Page(`${loaderOrigin}/#${fragment({ ...pairing, c: [...secure!.certs, fake].join(','), s: b64url(secret) })}`);
  const told = await crafted.until("/match the TV's certificate/.test((document.getElementById('boot') || {}).textContent || '')", 10000);
  const kept = await crafted.run("return Object.keys(JSON.parse(localStorage.getItem('tvremote.v1.pairings') || '{}')).length;");
  check('a right proof over a pinned hash that is not the TV\'s is refused (4409); the loader keeps the pairing and asks for a scan',
    told !== null && kept === 1 && !(await crafted.run('return !!window.tvRemote;')) && await logged(mark, 'not the TV\'s'),
    `${await crafted.run(bootText)}; ${kept} kept; TV: ${since(mark).join(' | ')}`);
  crafted.close();
}

timing.section('offline');
// 6. Offline: after its first visit the public copy comes from its service worker's cache, so a
//    phone at home without internet still opens it.
if (!quick) {
  const page = new Page(`${loaderOrigin}/`);
  await page.until("document.getElementById('boot')");
  const worker = await page.run('return await navigator.serviceWorker.ready.then((r) => r.active && r.active.state);')
    .catch(String);
  loader.stop(true);
  await page.reload();
  const shown = await page.until("/Not paired/.test((document.getElementById('boot') || {}).textContent || '')", 5000);
  check('the public copy opens offline after its first visit (service worker)', shown !== null, `worker ${worker}`);
  page.close();
}

watcher.close();
stranger.stop(true);
finish();
