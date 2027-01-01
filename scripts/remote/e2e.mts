#!/usr/bin/env bun
// End-to-end test of the phone remote against the running app (docs/testing.md#phone-remote).
//
//   mise run e2e -- --sim <udid>                launch the installed app in a simulator
//   mise run e2e -- --device <udid> --host <tv-ip>
//                                               launch it on an Apple TV (devicectl)
//
// It launches the app with `-WBPhoneRemoteSecret <random secret>`, which turns the remote on for one
// launch with that secret as a test phone's credential, and `-WBPhoneRemoteCode <random secret>`
// as the code's, which only enrols a phone (checked here too). Then it acts as a phone: the same
// nacl.js the panel loads seals every
// message. It serves a test page from this Mac, opens it on the TV, and checks the effects through
// the state the TV publishes (the page title changes when the TV clicks, scrolls or fills a field).
// The security checks send what an attacker would and expect a refusal. Round 2's checks drive the
// Page tab (zoom, This Site's choices, put back with Reset This Site), the remote's buttons (Back
// never leaves the app) and the screen list (a tap presses a control). Last, it relaunches the app
// with agent access (`-WBAgentAccess YES`, wb.mts), checks `ui`, `key` and `press`, which the first
// launch must have refused, and uses them to open a private tab whose title the phone must never
// receive. In a simulator it then checks profiles from the phone: a test profile (`-WBProfile`)
// gets a PIN typed on the phone's pad, the phone switches profiles and stays connected, a wrong
// PIN and a cancel leave the profile as it was, the right one switches, Guest opens, and a profile
// locked after the app was away sends none of its tabs until its PIN comes from the phone. The
// test profile is deleted again at the end. Moving focus in Settings needs `axe` (docs/testing.md).
// Runs on the Bun in mise.toml (global WebSocket). Exit status 0 when every check passed.

import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import { readFileSync, existsSync, mkdirSync, renameSync } from 'node:fs';
import { networkInterfaces } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { OutgoingHttpHeaders } from 'node:http';
import type { AddressInfo } from 'node:net';
import { b64url, Channel, closeCode, enrol, findPort, fixedWait, pairingKeys, ports, PROTOCOL, raw as rawRequest, sleep, usePortBase, type Message, type State } from './channel.mts';
import { simulatorPortBase } from '../sim/ports.mts';
import { relaunch } from '../sim/relaunch.mts';
import { Timing } from './timing.mts';
import { bundleID } from '../bundle-id.mts';
import { testLaunchArgs } from '../test-launch.mts';
import { leftBehind } from './e2e-tabs.mts';
import { linesSince, logLines } from './app-log.mts';

const args: Record<string, string | true> = Object.fromEntries(process.argv.slice(2).reduce<[string, string | true][]>((pairs, arg, i, all) => {
  if (arg.startsWith('--')) pairs.push([arg.slice(2), all[i + 1] && !all[i + 1].startsWith('--') ? all[i + 1] : true]);
  return pairs;
}, []));
const bundle = bundleID;
const here = dirname(fileURLToPath(import.meta.url));
const tvHost = String(args.host || '127.0.0.1');
const sim = args.sim === undefined ? undefined : String(args.sim);
const device = args.device === undefined ? undefined : String(args.device);
/** The quick tier (`mise run e2e:quick`, docs/testing.md#two-tiers): the core paths only. */
const quick = args.quick === true;
if (quick) console.log('QUICK  core paths only; skipped: the remote\'s buttons and screen list, Add to Home Screen\'s transfer secret, profiles');
// A simulator's own ports (scripts/sim/ports.mts): another simulator's app cannot hold them.
const portArgs = sim ? ['-WBRemotePortBase', String(simulatorPortBase(sim))] : [];
if (sim) usePortBase(simulatorPortBase(sim));

const results: { name: string; ok: boolean }[] = [];
const timing = new Timing();
function check(name: string, ok: boolean, detail: string | number = '') {
  results.push({ name, ok });
  const seconds = (timing.lap(name, ok) / 1000).toFixed(1);
  console.log(`${ok ? 'PASS' : 'FAIL'}  +${seconds}s  ${name}${detail ? `  (${detail})` : ''}`);
}
// The default profile's tabs when the run started, and as the TV last listed them: a check that
// failed before its own close left its tab open, and the runs piled them up
// (docs/bugs/2026-11-14-held-menu-rows-missing.md; e2e-tabs.mts).
let startTabs: string[] = [];
let lastTabs: { id: string }[] = [];
// A simulator's app is closed however the run ends, an exception included: simulators share the
// Mac's loopback and the remote has only three ports, so a test app left running holds one of them
// for every other simulator. Before that, the tabs the run left open are closed (an exit handler
// cannot wait for the TV, so a process of its own does it).
for (const signal of ['SIGINT', 'SIGTERM'] as const) process.on(signal, () => process.exit(130));
process.on('exit', () => {
  const left = startTabs.length > 0 ? leftBehind(startTabs, lastTabs).length : 0;
  if (sim && left > 0) {
    try {
      execFileSync(process.execPath, [join(here, 'e2e-secure-cleanup.mts'), '--sim', sim, '--keep-tabs', startTabs.join(',')],
        { stdio: 'inherit', timeout: 180000 });
    } catch {
      console.log('CLEANUP  did not finish: run bun scripts/remote/e2e-secure-cleanup.mts --sim <udid> --keep-tabs <ids>');
    }
  } else if (left > 0) {
    console.log(`NOTE  ${left} tab${left === 1 ? '' : 's'} this run opened may still be open on the TV`);
  }
  if (sim) {
    try { execFileSync('xcrun', ['simctl', 'terminate', sim, bundle], { stdio: 'ignore' }); } catch {}
  }
});
/** The summary and the exit status; `early` when a check the rest depends on failed. */
function finish(early = false): never {
  const failed = results.filter((result) => !result.ok);
  console.log(timing.summary());
  console.log(`\n${results.length - failed.length}/${results.length} checks passed${early ? ' (stopped early)' : ''}`);
  process.exit(failed.length || early ? 1 : 0);
}

// ---- Pairing values, derived as the panel derives them ------------------------------------

const secret = new Uint8Array(randomBytes(32));
const { key, token } = pairingKeys(secret);
const code = new Uint8Array(randomBytes(32));

// ---- Launch ----------------------------------------------------------------------------------

timing.section('launch');
/** The last simulator relaunch: when it began (the terminate), when the launch returned, and how
 *  it went. A failure after a relaunch prints it with the app's own log (`appLogSince`). */
let lastLaunch: { began: number; done: number; outcome: string } | null = null;
const iso = (ms: number) => new Date(ms).toISOString();
function launch(extra: string[] = []) {
  const appArgs = ['-WBPhoneRemoteSecret', b64url(secret), '-WBPhoneRemoteCode', b64url(code),
    '-WBPhoneRemoteTransferSeconds', '4', ...portArgs, ...extra];
  if (sim) {
    // In a simulator, the default profile unless the call names one: a profile with a PIN that
    // an interrupted run left as the last one would open on the picker, where the remote does not
    // run yet. relaunch() keeps tvOS's Home screen from opening over the new copy.
    const profile = extra.includes('-WBProfile') ? [] : ['-WBProfile', 'default'];
    // A launch with no Home screen request before it may still be covered by one a moment later,
    // which sends the app to the background and stops its server: say so, as the failing checks
    // after it only say "no answer".
    const began = Date.now();
    const outcome = relaunch(sim, bundle, [...appArgs, ...profile]);
    lastLaunch = { began, done: Date.now(), outcome };
    if (outcome === 'no home request') console.log('NOTE  relaunch: tvOS asked for no Home screen within 10 s of the terminate');
  } else if (device) {
    // As with simctl: `launch --terminate-existing` over the app in front left the new copy in the
    // background on the Apple TV (tvOS 27.2, 2026-11-07), so its server stopped at once. Stop the
    // running copy first, then launch.
    const processes = execFileSync('xcrun', ['devicectl', 'device', 'info', 'processes', '--device', device])
      .toString();
    for (const [, pid] of processes.matchAll(/^\s*(\d+)\s.*Browser\.app\/Browser\s*$/gm)) {
      try {
        execFileSync('xcrun', ['devicectl', 'device', 'process', 'terminate', '--device', device, '--pid', pid],
          { stdio: 'ignore' });
      } catch {}
    }
    execFileSync('sleep', ['1']);
    execFileSync('xcrun', ['devicectl', 'device', 'process', 'launch', '--device', device, bundle, '--',
      ...testLaunchArgs, ...appArgs],
      { stdio: 'ignore' });
  } else {
    console.error('Pass --sim <udid> or --device <udid> --host <tv-ip>.');
    process.exit(2);
  }
}
launch();

/** In a simulator, the app's diagnostics log (Library/Caches/Diagnostics/wb.log) from the second of
 *  `since` on: the remote's lines say when its server listened and stopped, when the app went to
 *  the background and what it refused. Empty when there is no log to read. */
function appLogSince(since: number): string[] {
  const from = iso(Math.floor(since / 1000) * 1000).replace(/\.\d+Z$/, 'Z');
  return appLog().filter((line) => /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ /.test(line) && line.slice(0, 20) >= from);
}

/** The app's diagnostics log in the simulator, line by line (`logLines`); empty on a device or
 *  with no log. */
function appLog(): string[] {
  if (!sim) return [];
  try {
    const data = execFileSync('xcrun', ['simctl', 'get_app_container', sim, bundle, 'data']).toString().trim();
    return logLines(readFileSync(join(data, 'Library/Caches/Diagnostics/wb.log'), 'utf8'));
  } catch {
    return [];
  }
}

/** Where the log ends now, for `refusedInLog`. */
const logMark = () => appLog().length;

/** The TV's own word that it refused something: `count` lines since `mark` with `Refused: <reason>`
 *  (RemoteServer's refusals, written when the message is turned away, at the point where an
 *  accepted one would go on to the app). A refusal check that only waits for nothing to happen
 *  passes when the thing happens late (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md);
 *  this is the positive answer. Null on a device, whose log the script does not read: the check
 *  then rests on its barrier alone, and says so. */
async function refusedInLog(mark: number, reason: string, count = 1, ms = 10000): Promise<boolean | null> {
  if (!sim) return null;
  for (const start = Date.now(); ; await sleep(250)) {
    if (linesSince(appLog(), mark, `Refused: ${reason}`).length >= count) return true;
    if (Date.now() - start > ms) return false;
  }
}
const logWord = (refused: boolean | null) =>
  refused === null ? 'the TV\'s log is not read on a device' : refused ? 'the TV logged the refusal' : 'no refusal in the TV\'s log';

/** After a failure that followed a relaunch: when the relaunch ran, and what the app logged since. */
function explainRelaunch(asked: number) {
  if (!lastLaunch) return;
  const { began, done, outcome } = lastLaunch;
  console.log(`NOTE  relaunch (${outcome}): terminate at ${iso(began)}, launch returned at ${iso(done)}, `
    + `${((done - began) / 1000).toFixed(1)} s; the request went at ${iso(asked)}`);
  const lines = appLogSince(began);
  console.log(`NOTE  the app's log since the relaunch, ${lines.length} line${lines.length === 1 ? '' : 's'}${lines.length > 40 ? ' (the last 40)' : ''}:`);
  for (const line of lines.slice(-40)) console.log(`        ${line}`);
}

// ---- Raw HTTP, for requests a browser would never let a page make ------------------------------

const raw = (port: number, method: string, path: string, headers: OutgoingHttpHeaders) =>
  rawRequest(tvHost, port, method, path, headers);

let port = await findPort(tvHost, 20000, token);
check('the TV serves the panel', !!port, port ? `port ${port}` : `no answer on ${ports.join('/')}`);
if (!port) finish(true);
const origin = `http://${tvHost}:${port}`;

timing.section('refusals');
const panel = await raw(port, 'GET', '/', { Host: `${tvHost}:${port}` });
check('the loader has a CSP that allows its own script by hash, and no-store',
  String(panel.headers?.['content-security-policy'] || '').includes("script-src 'sha256-")
  && panel.headers?.['cache-control'] === 'no-store');

const upgrade = (extra: OutgoingHttpHeaders): OutgoingHttpHeaders => ({
  Host: `${tvHost}:${port}`, Upgrade: 'websocket', Connection: 'Upgrade', 'Sec-WebSocket-Version': '13',
  'Sec-WebSocket-Key': randomBytes(16).toString('base64'), ...extra,
});
const refusals: [string, string, string, OutgoingHttpHeaders, number][] = [
  ['a wrong Host (DNS rebinding) is refused', 'GET', '/', { Host: `attacker.example:${port}` }, 421],
  ['a GET that tries to act is refused', 'GET', '/api/open?url=https%3A%2F%2Fevil.example', { Host: `${tvHost}:${port}` }, 404],
  ['a POST is refused', 'POST', '/ws', { Host: `${tvHost}:${port}`, 'Content-Length': '0' }, 405],
  ['a request from another origin is refused, even with the token', 'GET', '/ws',
    upgrade({ Origin: 'http://attacker.example', 'Sec-WebSocket-Protocol': `${PROTOCOL}, tvremote.token.${token}` }), 403],
  ['a cross-site fetch is refused', 'GET', '/', { Host: `${tvHost}:${port}`, 'Sec-Fetch-Site': 'cross-site' }, 403],
  ['no token is refused', 'GET', '/ws', upgrade({}), 401],
  ["a v1 loader's socket is refused (the TV speaks protocol v2)", 'GET', '/ws',
    upgrade({ 'Sec-WebSocket-Protocol': `tvremote.v1, tvremote.token.${token}` }), 401],
];
for (const [name, method, path, headers, status] of refusals) {
  const response = await raw(port, method, path, headers);
  check(name, response.status === status, `got ${response.status}`);
}
const unknown = await closeCode(tvHost, port, 'AAAAAAAAAAAAAAAAAAAAAAAA');
check('a wrong token gets a socket that closes at once with 4401, so a removed phone forgets it', unknown === 4401,
  `closed with ${unknown}`);

// ---- Enrolment: the code's secret only enrols a phone, which then has its own credential --------

timing.section('enrolment');
{
  const enrolling = new Channel({ host: tvHost, port, ...pairingKeys(code) });
  await enrolling.open();
  check("the code's secret opens a socket that is told to enrol", enrolling.hello?.enrol === true);
  // Before it enrols, the code's socket gets neither the panel nor the state. Proven, not waited
  // out (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md): the TV's log must say it
  // refused the panel request; a state the TV publishes meanwhile (to the test phone, which opens
  // a session now) must not reach this socket; and its own enrol, sent after both, is the barrier:
  // the server reads a socket's messages and sends to it in order, so whatever the TV sent this
  // socket before came before `enrolled`. A wait of 1.5 s passed whenever the answer was later.
  const seen: string[] = [];
  enrolling.listeners.push((m) => seen.push(m.t));
  const mark = logMark();
  enrolling.send({ t: 'bundle' });
  const other = new Channel({ host: tvHost, port, key, token });
  await other.open();
  const published = await other.next((m) => m.t === 'state', 8000);
  const answer = enrolling.next((m) => m.t === 'enrolled');
  enrolling.send({ t: 'enrol', name: 'e2e phone' });
  const enrolled = await answer;
  other.close();
  const early = seen.slice(0, seen.indexOf('enrolled')).filter((t) => t === 'state' || t === 'bundle');
  const refused = await refusedInLog(mark, 'message before enrolment');
  check("before it enrols, the code's socket gets neither the panel nor the state",
    !!enrolled && !!published && early.length === 0 && refused !== false,
    `${early.join(', ') || 'nothing'} before enrolled; the test phone ${published ? 'got' : 'got no'} a state meanwhile; ${logWord(refused)}`);
  const credential = typeof enrolled?.secret === 'string' ? new Uint8Array(Buffer.from(enrolled.secret, 'base64url')) : null;
  check('enrolling gives the phone a credential of its own', credential?.length === 32
    && b64url(credential) !== b64url(code) && b64url(credential) !== b64url(secret));
  enrolling.close();
  const reused = await closeCode(tvHost, port, pairingKeys(code).token);
  check('the code is one-time: once a phone paired with it, it is refused as used (4410)', reused === 4410,
    `closed with ${reused}`);
  if (credential) {
    const own = new Channel({ host: tvHost, port, ...pairingKeys(credential) });
    await own.open();
    const ownState = await own.next((m) => m.t === 'state', 5000);
    check('the credential connects as that phone, with no enrolment, and gets the state',
      own.hello?.enrol === undefined && !!ownState);
    // Bundle v2: the panel with the table of the language the phone names, byte for byte as the
    // build wrote it (the loader checks its SHA-512). The TV seals it with its TweetNaCl port, which
    // takes seconds for the panel in a Debug build on a busy Mac. A language the TV has no table
    // for gets English's: RemoteLoaderTests, and e2e-secure's page asks for English.
    const built = (lang: string) => readFileSync(
      join(here, '../../Packages/BrowserCore/Sources/BrowserRemote/Panel/strings', `${lang}.json`), 'utf8');
    const asked = Date.now();
    const answer = own.next((m) => m.t === 'bundle', 30_000);
    own.send({ t: 'bundle', lang: 'de' });
    const german = await answer;
    const js = String(german?.js ?? '');
    check('the panel comes with the one table the phone asks for, as built, and its script holds no table',
      german?.v === 2 && german.lang === 'de' && german.strings === built('de') && js.length > 100_000
        && ['de', 'en'].every((lang) => !js.includes(JSON.parse(built(lang)).homeNetworkText)),
      german ? `${german.lang}: ${String(german.strings ?? '').length} characters of table, ${js.length} of script, `
        + `${Date.now() - asked} ms` : 'no bundle');
    own.close();
  }
}

// ---- The phone -----------------------------------------------------------------------------

class Phone extends Channel {
  messages: Message[] = [];
  state: State | null = null;
  recorded: Uint8Array[] = [];

  // The port of the latest launch: simulators share the Mac's loopback, so a relaunch can land on
  // another port while another simulator's app holds the first one (2026-11-08: a phone opened on
  // the first launch's port reached that other app and was closed with 4401).
  constructor() {
    super({ host: tvHost, port: port!, key, token });
  }

  receive(message: Message) {
    this.messages.push(message);
    if (message.t !== 'state') return;
    this.state = message as State;
    if (this.state.profile?.id === 'default' && !this.state.phoneLocked) lastTabs = this.state.tabs;
  }

  send(message: Record<string, unknown>) { const frame = super.send(message); this.recorded.push(frame); return frame; }
  sendRaw(frame: Uint8Array) { this.ws.send(frame); }

  async until(predicate: (state: State) => unknown, ms = 8000): Promise<State | null> {
    for (let waited = 0; waited < ms; waited += 100) {
      if (this.state && predicate(this.state)) return this.state;
      await sleep(100);
    }
    return null;
  }
}

// A test page from this Mac: four quadrants that name themselves in the title when clicked (with
// the click's detail and the page's count of clicks so far, `A 1 #3`), a field whose submitted
// value goes to the title, and a tall body that reports its scroll position. The field fills its
// quadrant: the page's place on screen depends on Settings > Page Margins, and a smaller field,
// placed for the Safe Area margins, ended up above the click once pages filled the screen.
const page = `<!doctype html><html><head><meta charset="utf-8"><title>ready</title>
<style>body{margin:0;height:400vh} div,form{position:fixed;width:50vw;height:50vh}
#a{left:0;top:0;background:#335} #b{left:50vw;top:0;background:#353} #c{left:0;top:50vh;background:#533}
input{font-size:40px;position:absolute;left:0;top:0;width:100%;height:100%;margin:0;box-sizing:border-box}
</style></head><body><script>var clicks=0;</script>
<div id="a" onclick="document.title='A '+event.detail+' #'+(++clicks)"></div>
<div id="b" onclick="document.title='B '+event.detail+' #'+(++clicks)"></div>
<form id="c" onsubmit="event.preventDefault();document.title='typed '+document.getElementById('f').value">
<input id="f" name="f" type="text"></form>
<script>addEventListener('scroll',function(){document.title='scrolled '+Math.round(scrollY)});
// The browser's page zoom (Settings > Default Page Zoom) scales viewport units too; divide it out
// so the quadrants stay quadrants. The zoom arrives after load, so check again and again.
setInterval(function(){var z=parseFloat(document.documentElement.style.zoom)||1;
['a','b','c'].forEach(function(id){var e=document.getElementById(id);e.style.width=(50/z)+'vw';e.style.height=(50/z)+'vh';
e.style.left=(id==='b'?50/z:0)+'vw';e.style.top=(id==='c'?50/z:0)+'vh';});document.body.style.height=(400/z)+'vh';},200);</script>
</body></html>`;
// Now Playing needs a video: a 30-second test clip from ffmpeg, served with range support so
// WebKit can play it. The clip is always the same, so it is rendered once into the work folder
// (docs/testing.md, Work folder) and kept: rendering took 1.5 s of every run.
let video: Buffer | null = null;
try {
  const work = join(process.env.WB_WORK_ROOT || join(dirname(fileURLToPath(import.meta.url)), '../../build'), 'remote-e2e');
  const file = join(work, 'clip-640x360-30s.mp4');
  if (!existsSync(file)) {
    mkdirSync(work, { recursive: true });
    const partial = `${file}.${process.pid}.mp4`;
    execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=size=640x360:rate=25:duration=30',
      '-pix_fmt', 'yuv420p', '-movflags', '+faststart', partial]);
    renameSync(partial, file);
  }
  video = readFileSync(file);
} catch {}
const videoPage = `<!doctype html><html><head><meta charset="utf-8"><title>video</title></head>
<body style="margin:0;background:#000"><video src="/clip.mp4" muted playsinline preload="auto"
style="width:100vw;height:100vh"></video></body></html>`;
// The same clip inside a web component's shadow root, open or closed, as players built as web
// components hold their video (docs/bugs/2026-12-18-now-playing-misses-shadow-root-videos.md).
const shadowVideoPage = (mode: 'open' | 'closed') => `<!doctype html><html><head><meta charset="utf-8">
<title>shadow ${mode}</title></head><body style="margin:0;background:#000"><x-clip></x-clip><script>
customElements.define('x-clip', class extends HTMLElement { constructor() { super();
this.attachShadow({mode: '${mode}'}).innerHTML = '<video src="/clip.mp4" muted playsinline preload="auto"'
+ ' style="width:100vw;height:100vh"></video>'; } });</script></body></html>`;
// A page for a private tab: its title must never reach a paired phone.
const secretTitle = 'Secret ' + randomBytes(4).toString('hex');
const secretPage = `<!doctype html><html><head><meta charset="utf-8"><title>${secretTitle}</title></head><body></body></html>`;
// A bar fixed to the screen's lower half over a tall page. Once a scroll has rested for 0.8 s the
// title says where the page is and what its own hit test finds on the bar, again and again.
const fixedPage = `<!doctype html><html><head><meta charset="utf-8"><title>fixed</title>
<style>body{margin:0;height:400vh} #bar{position:fixed;left:0;top:50%;width:100%;height:50%;background:#533}</style>
</head><body><div id="bar"></div><script>var moved=0;addEventListener('scroll',function(){moved=Date.now()});
addEventListener('click',function(){document.title='clicked'});
setInterval(function(){if(!moved||Date.now()-moved<800)return;
var hit=document.elementFromPoint(innerWidth*.2,innerHeight*.75);
document.title='at '+Math.round(scrollY)+' '+(hit&&hit.id||'not the bar')},200);</script></body></html>`;
// The Referer of each request for the clip that Play Stream Address sent (`?from=phone`).
const phoneStreamReferers: string[] = [];
/** Every path the page server was asked for, so a check can say a page never left the TV. */
const pageHits: string[] = [];
const pageServer = createServer((req, res) => {
  const url = req.url ?? '/';
  pageHits.push(url);
  if (url === '/clip.mp4?from=phone') phoneStreamReferers.push(String(req.headers.referer ?? ''));
  if (url.split('?')[0] === '/clip.mp4' && video) {
    const match = /bytes=(\d+)-(\d*)/.exec(req.headers.range || '');
    const start = match ? Number(match[1]) : 0;
    const end = match && match[2] ? Number(match[2]) : video.length - 1;
    res.writeHead(match ? 206 : 200, { 'Content-Type': 'video/mp4', 'Accept-Ranges': 'bytes',
      'Content-Length': end - start + 1, ...(match ? { 'Content-Range': `bytes ${start}-${end}/${video.length}` } : {}) });
    res.end(video.subarray(start, end + 1));
    return;
  }
  res.writeHead(200, { 'Content-Type': 'text/html' });
  if (url.startsWith('/secret')) { res.end(secretPage); return; }
  if (url.startsWith('/fixed')) { res.end(fixedPage); return; }
  const shadow = /^\/video-shadow\?mode=(open|closed)$/.exec(url);
  if (shadow) { res.end(shadowVideoPage(shadow[1] as 'open' | 'closed')); return; }
  res.end(url.startsWith('/video') ? videoPage : page);
});
await new Promise<void>((resolve) => pageServer.listen(0, '0.0.0.0', resolve));
const macAddress = sim ? '127.0.0.1'
  : Object.values(networkInterfaces()).flat().find((a) => a?.family === 'IPv4' && !a.internal)?.address;
const pageURL = `http://${macAddress}:${(pageServer.address() as AddressInfo).port}/test`;

timing.section('page');
const phone = new Phone();
try {
  await phone.open();
  check('the WebSocket opens with the token and says hello', !!phone.challenge);
} catch (error) {
  check('the WebSocket opens with the token and says hello', false, String(error));
  finish(true);
}
const first = await phone.until(() => true);
check('the TV publishes its state', !!first && Array.isArray(first.tabs), first ? `${first.tabs.length} tabs` : 'none');
if (first?.profile?.id === 'default' && !first.phoneLocked) startTabs = first.tabs.map((tab) => tab.id);

// An ordinary pairing must not read the screen or press anything: agent requests need a launch
// with -WBAgentAccess. Both would answer at once with agent access (`ui`, and a press that asks
// for no settle). The TV's log must say it refused both, and no answer may come before the state
// of the page opened after them: the TV handles a phone's messages in order, and an agent answer
// goes out a main-thread turn after its message, long before that page has loaded. A wait of 1 s
// for no answer passed whenever the answer was later
// (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md).
const agentMark = logMark();
const agentAnswers: Message[] = [];
const collectAnswers = (m: Message) => { if (m.t === 'ui') agentAnswers.push(m); };
phone.listeners.push(collectAnswers);
phone.send({ t: 'ui' });
phone.send({ t: 'press', id: 'toolbar.allTabs', settle: 0 });

// Open the page in a tab of the test's own: on the owner's Apple TV, the tabs already there are
// theirs (docs/testing.md). The test closes it at the end.
phone.send({ t: 'open', text: pageURL, newTab: true });
let state = await phone.until((s) => s.page && s.page.url.startsWith(pageURL) && s.page.title === 'ready', 15000);
phone.listeners = phone.listeners.filter((listener) => listener !== collectAnswers);
const agentRefused = await refusedInLog(agentMark, 'agent command without agent access', 2);
check('without agent access, ui and press are refused', !!state && agentAnswers.length === 0 && agentRefused !== false,
  `${agentAnswers.length} answers before the page's state${state ? '' : ' (no page state came)'}; ${logWord(agentRefused)}`);
check('an opened address loads on the TV', !!state, state ? state.page!.url : JSON.stringify(phone.state?.page));
const testTab = phone.state?.tabs.find((tab) => tab.active);
await sleep(800);

timing.section('pointer');
// The pointer: to the top-left corner, then into quadrant A, click; across into B, click, then the
// second click of a double click. The title proves where the TV clicked and with which detail.
async function moveBy(dx: number, dy: number) {
  const steps = Math.ceil(Math.max(Math.abs(dx), Math.abs(dy)) / 400);
  for (let i = 0; i < steps; i++) { phone.send({ t: 'm', dx: dx / steps, dy: dy / steps }); await sleep(20); }
}
/** The quadrant, detail and click count in the test page's title (`A 1 #3`), or null. */
const clicked = (s: State | null) => {
  const match = /^([AB]) (\d) #(\d+)$/.exec(s?.page?.title || '');
  return match ? { where: match[1], detail: Number(match[2]), count: Number(match[3]) } : null;
};
await moveBy(-2400, -1400);
await moveBy(300, 250);
await sleep(300);
phone.send({ t: 'c' });
state = await phone.until((s) => clicked(s)?.where === 'A' && clicked(s)?.detail === 1);
check('the pointer moved and the click landed in A', !!state, phone.state?.page?.title);
await moveBy(1100, 0);
await sleep(300);
phone.send({ t: 'c' });
phone.send({ t: 'd' });
state = await phone.until((s) => clicked(s)?.where === 'B' && clicked(s)?.detail === 2);
check('a double tap is a double click in B (detail 2)', !!state, phone.state?.page?.title);

// Replays: the recorded double click again, byte for byte, must do nothing (that the same message,
// fresh, clicks is the check above). The page counts every click it gets, so an accepted replay
// shows in the count however late it lands. After the replay, a fresh click in B on the same
// connection is the barrier: the TV handles a phone's messages in order, so once that click's
// title is there, the replay was handled before it. In a simulator the TV's log must also say it
// refused it. A wait of 1 s for the title to stay passed whenever an accepted replay was slower
// (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md).
const replayed = phone.recorded.at(-1);
await moveBy(-1100, 0);
await sleep(500);
phone.send({ t: 'c' });
state = await phone.until((s) => clicked(s)?.where === 'A' && clicked(s)?.detail === 1);
const clicksBefore = clicked(state)?.count ?? NaN;
const replayMark = logMark();
phone.sendRaw(replayed!);
await moveBy(1100, 0);
phone.send({ t: 'c' });
state = await phone.until((s) => clicked(s)?.where === 'B' && (clicked(s)?.count ?? 0) > clicksBefore);
const replayRefused = await refusedInLog(replayMark, 'message refused: replay');
check('a replayed message is refused', !!state && clicked(state)?.count === clicksBefore + 1 && replayRefused !== false,
  `${phone.state?.page?.title} after #${clicksBefore}, the barrier's click ${state ? 'came' : 'never came'}; ${logWord(replayRefused)}`);
await moveBy(-1100, 0);

// Scroll with two fingers.
phone.send({ t: 's', dx: 0, dy: 300 });
state = await phone.until((s) => /^scrolled [1-9]/.test(s.page?.title || ''));
check('a two-finger scroll scrolls the page', !!state, phone.state?.page?.title);
phone.send({ t: 's', dx: 0, dy: -2000 });
await phone.until((s) => s.page?.title === 'scrolled 0', 3000);

// Scroll at Screen Edges (on by default): the pointer pushed past the bottom edge from the phone
// scrolls the page down while the pushes go on, as the remote's resting finger does; moved away
// from the edge, it stops. The pointer goes back to where it was (304, 254) for the checks below.
const scrolledBy = (s: State) => Number((s.page?.title || '').match(/^scrolled (\d+)/)?.[1] ?? 0);
await moveBy(0, 1400);
for (let i = 0; i < 20; i++) { phone.send({ t: 'm', dx: 0, dy: 25 }); await sleep(40); }
state = await phone.until((s) => scrolledBy(s) > 100, 5000);
check('pushing the pointer past the bottom edge scrolls the page down', !!state, phone.state?.page?.title);
await moveBy(0, -300);
await sleep(600);
const stopped = phone.state ? scrolledBy(phone.state) : 0;
// The scroll also ends 0.3 s after the last push (EdgePush.holdTime), so this sees only that
// nothing scrolls on; EdgePushTests hold the rule that a move away ends it.
const edgeWait = await fixedWait(800, 'no answer marks the end of a scroll');
check('moved away from the edge, the page stops', !!phone.state && scrolledBy(phone.state) === stopped,
  `${stopped} then ${phone.state?.page?.title}; ${edgeWait}`);
await moveBy(0, -1400);
phone.send({ t: 's', dx: 0, dy: -20000 });
await phone.until((s) => s.page?.title === 'scrolled 0', 5000);
await moveBy(0, 250);

// Type: click the field, which opens the TV's prompt, then fill and submit it from the phone.
await moveBy(0, 500);
await sleep(400);
phone.send({ t: 'c' });
state = await phone.until((s) => s.prompt);
check('clicking a field announces a prompt, without a value', !!state && !('value' in (state.prompt || {})),
  JSON.stringify(phone.state?.prompt));
phone.send({ t: 'type', text: 'hello remote', submit: true });
state = await phone.until((s) => s.page?.title === 'typed hello remote');
check('text typed on the phone fills the field and submits it', !!state, phone.state?.page?.title);

// After a click by WebKit, a page kept its fixed elements where they were before the next scroll:
// the screen showed the bar, and a click on it went to what lies behind
// (docs/bugs/2027-01-01-fixed-elements-missed-after-a-click.md). A scroll that came in one step
// showed it, by the second at the latest. The page says itself what lies on its bar after each.
const opener = phone.state?.tabs.find((tab) => tab.active);
phone.send({ t: 'open', text: pageURL.replace('/test', '/fixed'), newTab: true });
await phone.until((s) => s.page?.title === 'fixed');
const fixedTab = phone.state?.tabs.find((tab) => tab.active);
await sleep(800);
phone.send({ t: 'c' });
state = await phone.until((s) => s.page?.title === 'clicked');
const rests: string[] = [];
for (const dy of state ? [500, -500, 500] : []) {
  const from = phone.state?.page?.title;
  phone.send({ t: 's', dx: 0, dy });
  await phone.until((s) => /^at \d+ /.test(s.page?.title ?? '') && s.page?.title !== from);
  state = await phone.until((s) => (dy > 0 ? /^at [1-9]\d* bar$/ : /^at 0 bar$/).test(s.page?.title ?? ''), 3000);
  rests.push(`${phone.state?.page?.title}`);
  if (!state) break;
}
check('after a click, a bar fixed to the screen stays where it shows when the page scrolls', !!state, rests.join(', '));
if (fixedTab && fixedTab.id !== opener?.id) phone.send({ t: 'tab', op: 'close', id: fixedTab.id });
await phone.until((s) => !s.tabs.some((tab) => tab.id === fixedTab?.id));

timing.section('tabs');
// Tabs: a new tab with an address, listed, then closed by id.
const before = phone.state!.tabs.length;
phone.send({ t: 'open', text: pageURL + '?second', newTab: true });
state = await phone.until((s) => s.tabs.length === before + 1 && s.page?.url.endsWith('?second'));
check('Open in New Tab adds a tab and shows it', !!state, `${phone.state?.tabs.length} tabs`);
const added = phone.state!.tabs.find((tab) => tab.active);
// The phone drew tab tiles from its own colours after the favourites took the TV's (2026-12-17).
check('a tab carries the TV\'s tile: the test server\'s address gets the globe on the neutral colour, as a favourite does',
  added?.letter === undefined && added?.color === '#48484A' && added?.darkInk === false, JSON.stringify(added));
phone.send({ t: 'tab', op: 'close', id: added!.id });
state = await phone.until((s) => s.tabs.length === before && !s.tabs.some((tab) => tab.id === added!.id));
check('a tab closes by its id', !!state, `${phone.state?.tabs.length} tabs`);

// Open on TV (docs/design/open-on-tv.md): a shared link opens in a new tab and the phone hears
// `opened`; one that is not an address is refused before the app sees it. Settings' Ask Before
// Opening Shared Links is off in a test launch, so nothing asks.
const invalid = phone.next((m) => m.t === 'notice' && m.code === 'share-invalid');
phone.send({ t: 'open', share: true, text: 'javascript:alert(1)' });
check('a shared link that is not an address is refused with share-invalid', !!(await invalid));
const opened = phone.next((m) => m.t === 'notice' && m.code === 'opened' && m.warn === false);
phone.send({ t: 'open', share: true, text: pageURL + '?shared', newTab: true });
state = await phone.until((s) => s.tabs.length === before + 1 && !!s.page?.url.endsWith('?shared'));
check('a shared link opens in a new tab and the phone hears opened', !!state && !!(await opened),
  `${phone.state?.tabs.length} tabs`);
const shared = phone.state!.tabs.find((tab) => tab.active);
if (state && shared) {
  phone.send({ t: 'tab', op: 'close', id: shared.id });
  await phone.until((s) => s.tabs.length === before);
}
if (testTab) {
  phone.send({ t: 'tab', op: 'select', id: testTab.id });
  await phone.until((s) => s.tabs.some((tab) => tab.id === testTab.id && tab.active));
}

timing.section('now playing');
// Now Playing: the page's video shows up, plays and pauses, and skips and seeks from the phone.
if (video) {
  phone.send({ t: 'open', text: pageURL.replace('/test', '/video'), newTab: false });
  state = await phone.until((s) => s.page?.title === 'video' && s.media, 15000);
  check('a page video appears in Now Playing', !!state, JSON.stringify(phone.state?.media));
  phone.send({ t: 'media', op: 'toggle' });
  state = await phone.until((s) => s.media?.playing === true);
  check('play from the phone plays it', !!state, JSON.stringify(phone.state?.media));
  phone.send({ t: 'media', op: 'seek', to: 20 });
  state = await phone.until((s) => s.media && s.media.time >= 19.5);
  check('a seek from the phone moves the playhead', !!state, `time ${phone.state?.media?.time}`);
  phone.send({ t: 'media', op: 'skip', by: -10 });
  state = await phone.until((s) => s.media && s.media.time >= 9 && s.media.time < 15);
  check('-10 s from the phone skips back', !!state, `time ${phone.state?.media?.time}`);
  phone.send({ t: 'media', op: 'toggle' });
  state = await phone.until((s) => s.media?.playing === false);
  check('pause from the phone pauses it', !!state, JSON.stringify(phone.state?.media));
  // Play Stream Address (C22): an address that is no web address is refused before the app; a
  // video's address opens in the TV's player, asked for as the page on screen (`/video`) would ask: with its
  // address as the Referer (the same origin), through the loader of Check Video Streams.
  const refused = phone.next((m) => m.t === 'notice' && m.code === 'stream-invalid' && m.warn === true);
  phone.send({ t: 'media', op: 'play', url: 'javascript:alert(1)' });
  check('Play Stream Address refuses what is not a web address with stream-invalid', !!(await refused));
  const videoPageURL = pageURL.replace('/test', '/video');
  phone.send({ t: 'media', op: 'play', url: new URL('/clip.mp4?from=phone', pageURL).href });
  state = await phone.until((s) => s.media?.native === true, 15000);
  check('Play Stream Address opens the address in the TV\'s player', !!state, JSON.stringify(phone.state?.media));
  check('the TV\'s player asks for it with the page on screen as the Referer',
    phoneStreamReferers.length > 0 && phoneStreamReferers.every((referer) => referer === videoPageURL),
    JSON.stringify(phoneStreamReferers.slice(0, 3)));
  phone.send({ t: 'btn', b: 'back' });
  state = await phone.until((s) => !s.media?.native, 8000);
  check('Back closes the player Play Stream Address opened', !!state, JSON.stringify(phone.state?.media));
  // A video in a web component's shadow root: the phone finds it as the native player does
  // (PageFunctions.deepVideos, closed roots where the bridge's world reads them). Until
  // 2026-12-18 the phone asked the document only and had no video here.
  for (const mode of ['open', 'closed'] as const) {
    phone.send({ t: 'open', text: pageURL.replace('/test', `/video-shadow?mode=${mode}`), newTab: false });
    // The media's own title, not the page's: the page's comes first, with the last page's media.
    state = await phone.until((s) => s.media?.title === `shadow ${mode}`, 15000);
    check(`a video in a ${mode} shadow root appears in Now Playing`, !!state, JSON.stringify(phone.state?.media));
    phone.send({ t: 'media', op: 'toggle' });
    state = await phone.until((s) => s.media?.title === `shadow ${mode}` && s.media?.playing === true);
    check(`play from the phone plays the ${mode} shadow root's video`, !!state, JSON.stringify(phone.state?.media));
    phone.send({ t: 'media', op: 'toggle' });
    state = await phone.until((s) => s.media?.title === `shadow ${mode}` && s.media?.playing === false);
    check(`pause from the phone pauses the ${mode} shadow root's video`, !!state, JSON.stringify(phone.state?.media));
  }
} else {
  check('Now Playing (needs ffmpeg for the test clip)', false, 'skipped: no ffmpeg');
}

// ---- Round 2: the Page tab, the remote's buttons and the screen list --------------------------

timing.section('page tab');
const site = () => phone.state?.site;
const setting = (key: string) => site()?.settings.find((entry) => entry.key === key);
phone.send({ t: 'open', text: pageURL, newTab: false });
state = await phone.until((s) => s.page?.url === pageURL && s.site && s.page.title === 'ready', 15000);
check('the Page tab names the page\'s site, with its zoom and This Site\'s choices',
  !!state && state.site!.name === macAddress && state.site!.settings.length === 14 && state.site!.zoom > 0,
  JSON.stringify(phone.state?.site)?.slice(0, 160));
// Pages open at Default Page Zoom, 175% since design stage 1; this page fits the screen, so the
// automatic fit leaves it there. Zoom In goes one level up, and Default puts it back.
const zoomBefore = site()?.zoom ?? NaN;
check('the page opens at Default Page Zoom (175%)', Math.abs(zoomBefore - 1.75) < 0.01, `${zoomBefore}`);
phone.send({ t: 'zoom', op: 'in' });
state = await phone.until((s) => (s.site?.zoom ?? NaN) > zoomBefore + 0.01);
check('Zoom In from the phone goes to the next zoom level on the TV', !!state, `${zoomBefore} -> ${site()?.zoom}`);
phone.send({ t: 'zoom', op: 'reset' });
state = await phone.until((s) => Math.abs((s.site?.zoom ?? NaN) - zoomBefore) < 0.01);
check('the zoom level resets to Default (175%)', !!state, `${site()?.zoom}`);
phone.send({ t: 'site', key: 'dark', value: 'automatic' });
phone.send({ t: 'site', key: 'requestAs', value: 'iPad' });
phone.send({ t: 'site', key: 'textSize', value: '75' });
state = await phone.until(() => setting('dark')?.value === 'automatic' && setting('requestAs')?.value === 'iPad'
  && setting('textSize')?.value === '75');
check('a choice from the phone is written for the site, as This Site writes it, a reading one too', !!state,
  JSON.stringify([setting('dark'), setting('requestAs'), setting('textSize')]));
const textChoices = setting('textSize')?.choices ?? [];
const minimumChoices = setting('minimumFontSize')?.choices ?? [];
check('the TV sends the reading sizes it offers, up to 800% and 96 px, so the panel holds no list',
  textChoices[0] === '50' && textChoices.at(-1) === '800' && minimumChoices[0] === '0' && minimumChoices.at(-1) === '96',
  JSON.stringify([textChoices, minimumChoices]));
// The TV takes a phone's messages in order: once the change sent after a refused one shows, the
// refused one would have shown too. Each refusal also has the TV's own answer: a size it does not
// offer is answered `dimmed`, and a value no setting has is refused before the app sees it (the log).
const dimmed = phone.next((m) => m.t === 'notice' && m.code === 'dimmed', 8000);
phone.send({ t: 'site', key: 'textSize', value: '60' });
phone.send({ t: 'site', key: 'minimumFontSize', value: '96' });
state = await phone.until(() => setting('minimumFontSize')?.value === '96');
const dimmedNotice = await dimmed;
check('a size the TV offers is written and one it does not (60%) is refused', !!state && setting('textSize')?.value === '75'
  && !!dimmedNotice, `${JSON.stringify([setting('minimumFontSize')?.value, setting('textSize')?.value])}, `
  + `${dimmedNotice ? 'answered dimmed' : 'no dimmed notice'}`);
const toasterMark = logMark();
phone.send({ t: 'site', key: 'requestAs', value: 'toaster' });
phone.send({ t: 'site', key: 'textSize', value: '90' });
state = await phone.until(() => setting('textSize')?.value === '90');
const toasterRefused = await refusedInLog(toasterMark, 'unknown command');
check('a value This Site does not offer is refused', !!state && setting('requestAs')?.value === 'iPad'
  && toasterRefused !== false, `${setting('requestAs')?.value}; ${logWord(toasterRefused)}`);
const resetNotice = phone.next((m) => m.t === 'notice' && m.code === 'reset', 5000);
phone.send({ t: 'site', op: 'reset' });
state = await phone.until(() => !setting('dark')?.value && !setting('requestAs')?.value && !setting('textSize')?.value && !setting('minimumFontSize')?.value);
check('Reset This Site puts every choice back to Default', !!state && !!(await resetNotice),
  JSON.stringify([setting('dark'), setting('requestAs'), setting('textSize')]));

timing.section('allowed websites');
// Allowed Websites Only (C36): with only this server's address on the list, the phone's Open of a
// listed page loads and one of another site (localhost, the same server under another name) gets
// the TV's blocked screen and never reaches the server. A simulator only: on the owner's TV the
// switch is theirs, and turning it off again may need their PIN.
if (sim) {
  const port = (pageServer.address() as AddressInfo).port;
  // The setting's value as the Settings page reads it, asked again until it shows `value`.
  const saved = async (id: string, value: unknown): Promise<boolean> => {
    for (const start = Date.now(); Date.now() - start < 8000; await sleep(250)) {
      const answer = phone.next((m) => m.t === 'set' && m.op === 'get', 3000);
      phone.send({ t: 'set', op: 'get' });
      const sections = ((await answer)?.sections ?? []) as { items: { id: string; value: unknown }[] }[];
      const item = sections.flatMap((section) => section.items).find((entry) => entry.id === id);
      if (item && JSON.stringify(item.value) === JSON.stringify(value)) return true;
    }
    return false;
  };
  phone.send({ t: 'set', op: 'set', id: 'allowedSites', value: '127.0.0.1' });
  phone.send({ t: 'set', op: 'set', id: 'allowedSitesOnly', value: true });
  const on = await saved('allowedSitesOnly', true);
  check('the phone turns on Allowed Websites Only with a list', !!on && !!(await saved('allowedSites', '127.0.0.1')));
  const listed = pageURL + '?listed';
  phone.send({ t: 'open', text: listed, newTab: false });
  state = await phone.until((s) => s.page?.url === listed && s.page.title === 'ready', 15000);
  check('a listed site opens from the phone', !!state, JSON.stringify(phone.state?.page));
  const refusedMark = logMark();
  const outside = `http://localhost:${port}/notallowed`;
  phone.send({ t: 'open', text: outside, newTab: false });
  // The barrier: a listed page opened after it. Once it has loaded, the refused one would have.
  const after = pageURL + '?after-refused';
  phone.send({ t: 'open', text: after, newTab: false });
  state = await phone.until((s) => s.page?.url === after && s.page.title === 'ready', 15000);
  const refused = linesSince(appLog(), refusedMark, 'Allowed Websites Only: refused').length > 0;
  check('the phone\'s Open of a site not on the list never reaches it', !!state
    && !pageHits.some((path) => path.startsWith('/notallowed')) && refused,
    `${pageHits.filter((path) => path.startsWith('/notallowed')).length} requests; ${refused ? 'the TV logged the refusal' : 'no refusal in the TV\'s log'}`);
  phone.send({ t: 'set', op: 'set', id: 'allowedSitesOnly', value: false });
  phone.send({ t: 'set', op: 'set', id: 'allowedSites', value: '' });
  const off = await saved('allowedSitesOnly', false);
  check('the phone turns it off again (no PIN on the test profile)', !!off && !!(await saved('allowedSites', '')));
} else {
  console.log('NOTE  Allowed Websites Only: checked in a simulator only (the switch on a TV is the owner\'s)');
}

timing.section('buttons');
// Not in the quick tier: these wait on the app's own screen updates (about 15 s).
if (!quick) {
  // Back on the tab's first page does nothing: the Siri Remote would close the tab there, and at the
  // last one let tvOS leave the app.
  phone.send({ t: 'open', text: pageURL + '?first', newTab: true });
  state = await phone.until((s) => s.page?.url.endsWith('?first') && s.page.title === 'ready', 15000);
  const firstTab = phone.state!.tabs.find((tab) => tab.active);
  const tabCount = phone.state!.tabs.length;
  // The barrier, after the two Backs (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md):
  // an address opened in the tab on screen, which the TV handles after them. Once it has loaded,
  // the Backs are done: the same tab must be on screen, with as many tabs as before, the socket
  // open, and in a simulator no "App in the background" in the log. A wait of 1.5 s passed
  // whenever a closed tab or a left app came later.
  let backMark = logMark();
  phone.send({ t: 'btn', b: 'back' });
  phone.send({ t: 'btn', b: 'back' });
  const afterBack = pageURL + '?first&after-back';
  phone.send({ t: 'open', text: afterBack, newTab: false });
  state = await phone.until((s) => s.page?.url === afterBack && s.page.title === 'ready', 15000);
  const leftApp = () => appLog().slice(backMark).some((line) => line.includes('App in the background'));
  check('the phone\'s Back on a tab\'s first page leaves the tab and the app alone',
    !!state && phone.state!.tabs.length === tabCount && phone.state!.tabs.find((tab) => tab.active)?.id === firstTab?.id
      && phone.closed === null && !leftApp(),
    `${phone.state!.tabs.length} tabs, ${tabCount} before; the address opened after the Backs ${state ? 'loaded' : 'did not load'}`);

  // Menu raises the toolbar (design stage 6a); the phone then lists its controls, focus marked.
  const controls = () => (phone.state?.screen?.sections || []).flatMap((section) => section.controls);
  // What the phone last saw of the screen, for a check that timed out: on 2026-11-08 these three
  // checks failed once on a Mac busy with other builds, with nothing to say what the list held.
  const screenSeen = (since: number) => {
    const screen = phone.state?.screen;
    if (!screen) return `no screen list after ${Date.now() - since} ms`;
    const focused = controls().find((c) => c.f);
    return `after ${Date.now() - since} ms: screen ${screen.id}, ${screen.sections.length} sections, `
      + `${controls().length} controls, focused ${focused ? `${focused.k} "${focused.l}"` : 'none'}`;
  };
  // Focus lands a moment after a screen appears, later on a loaded Mac; wait up to this long.
  const focusWait = 20000;
  let since = Date.now();
  phone.send({ t: 'btn', b: 'menu' });
  // Focus reaches the address a moment after the toolbar appears; the list follows it. Its
  // controls: Sidebar, Back, Forward, the page menu, the address, Reload, Share, New Tab and All
  // Tabs, the dimmed ones listed as dimmed: Forward, on a tab's first page. (Sidebar was the dimmed
  // one until the sidebar came in design stage 6b.)
  state = await phone.until((s) => s.screen && controls().length >= 9 && controls().some((c) => c.f), focusWait);
  check('Menu raises the toolbar, and the phone lists its controls with the address focused',
    !!state && controls().some((c) => c.l === 'All Tabs') && controls().some((c) => c.l === 'Sidebar' && !c.d)
      && controls().some((c) => c.l === 'Forward' && c.d)
      && /, (Not )?Secure$/.test(controls().find((c) => c.f)?.l || ''),
    screenSeen(since));
  const stale = phone.next((m) => m.t === 'notice' && m.code === 'screen-changed', 4000);
  phone.send({ t: 'ctl', id: phone.state!.screen!.id + 1000, i: 0 });
  check('a press on a list the TV no longer shows is refused', !!(await stale));
  // The focused control is the address: pressing it from the list opens the search screen.
  let menuID: number | undefined = phone.state!.screen!.id;
  since = Date.now();
  phone.send({ t: 'ctl', id: menuID, i: controls().findIndex((c) => c.f) });
  state = await phone.until((s) => s.screen && s.screen.id !== menuID && s.screen.sections.flatMap((x) => x.controls)
    .some((c) => c.k === 'field'), focusWait);
  check('a tap on a listed control presses it on the TV (the search screen opens)', !!state, screenSeen(since));
  check('a field is listed without what it holds', controls().filter((c) => c.k === 'field').every((c) => !('v' in c)));
  phone.send({ t: 'btn', b: 'back' });
  state = await phone.until((s) => s.screen && !controls().some((c) => c.k === 'field') && controls().some((c) => c.f),
    focusWait);
  check('Back closes the search screen onto the toolbar it opened from', !!state, screenSeen(since));
  phone.send({ t: 'btn', b: 'back' });
  state = await phone.until((s) => !s.screen);
  check('Back again lowers the toolbar and the pointer is back', !!state);
  since = Date.now();
  phone.send({ t: 'btn', b: 'menu' });
  state = await phone.until((s) => s.screen && controls().some((c) => c.f), focusWait);
  const menuSeen = screenSeen(since);
  menuID = phone.state?.screen?.id;
  since = Date.now();
  phone.send({ t: 'btn', b: 'select' });
  state = await phone.until((s) => s.screen && s.screen.id !== menuID && controls().some((c) => c.k === 'field'),
    focusWait);
  check('Select presses the focused control on the TV', !!state, `toolbar ${menuSeen}; then ${screenSeen(since)}`);
  phone.send({ t: 'btn', b: 'back' });
  await phone.until((s) => s.screen && !controls().some((c) => c.k === 'field'), focusWait);
  phone.send({ t: 'btn', b: 'back' });
  state = await phone.until((s) => !s.screen);
  phone.send({ t: 'btn', b: 'home' });
  state = await phone.until((s) => s.page?.url !== afterBack);
  check('Home leaves the page for the start page (or the home page)', !!state, phone.state?.page?.url || 'start page');
  if (state && !state.page) {
    phone.send({ t: 'btn', b: 'back' });
    state = await phone.until((s) => s.page?.url === afterBack);
    check('Back on the start page goes back to the page it covered', !!state);
  }
  phone.send({ t: 'tab', op: 'close', id: firstTab!.id });
  await phone.until((s) => !s.tabs.some((tab) => tab.id === firstTab!.id));
  phone.send({ t: 'tab', op: 'new' });
  state = await phone.until((s) => s.tabs.length === tabCount);
  const emptyTab = phone.state!.tabs.find((tab) => tab.active);
  if (!phone.state!.page) {
    // The same barrier: an address opened in the tab on screen after the Back.
    backMark = logMark();
    phone.send({ t: 'btn', b: 'back' });
    const afterStartBack = pageURL + '?after-start-back';
    phone.send({ t: 'open', text: afterStartBack, newTab: false });
    state = await phone.until((s) => s.page?.url === afterStartBack && s.page.title === 'ready', 15000);
    check('Back on a new tab\'s start page does nothing (the remote\'s would leave the app)',
      !!state && phone.state!.tabs.length === tabCount && phone.state!.tabs.find((tab) => tab.active)?.id === emptyTab?.id
        && phone.closed === null && !leftApp(),
      `${phone.state!.tabs.length} tabs, ${tabCount} before; the address opened after the Back ${state ? 'loaded' : 'did not load'}`);
  }
  phone.send({ t: 'tab', op: 'close', id: emptyTab!.id });
  await phone.until((s) => !s.tabs.some((tab) => tab.id === emptyTab!.id));
  if (testTab) {
    phone.send({ t: 'tab', op: 'select', id: testTab.id });
    await phone.until((s) => s.tabs.some((tab) => tab.id === testTab.id && tab.active));
  }
}

// Close the test's own tab. The store writes the session two seconds after a change, and the
// relaunch below comes sooner: the closed tab came back with it, and every run left one more test
// page open (docs/bugs/2026-11-14-held-menu-rows-missing.md).
if (testTab) {
  phone.send({ t: 'tab', op: 'close', id: testTab.id });
  await phone.until((s) => !s.tabs.some((tab) => tab.id === testTab.id));
  await sleep(3000);
}
const tabIDs = (s: State | null) => (s?.tabs || []).map((tab) => tab.id).sort().join();
check('the test leaves the tabs as it found them', tabIDs(phone.state) === tabIDs(first),
  `${phone.state?.tabs.length} tabs, ${first!.tabs.length} before`);

// A message under the wrong key ends the connection (1008).
phone.ws.onclose = (event) => { phone.closed = event.code; };
phone.sendRaw(phone.seal({ t: 'c' }, new Uint8Array(32).fill(7)));
for (let i = 0; i < 30 && phone.closed === null; i++) await sleep(100);
check('a message under a wrong key closes the socket', phone.closed === 1008, `close ${phone.closed}`);

// Agent access (wb.mts): the same secret, relaunched with -WBAgentAccess YES.
timing.section('relaunch');
launch(['-WBAgentAccess', 'YES']);
port = await findPort(tvHost, 20000, token);
check('the TV serves the panel again after the relaunch', !!port, port ? `port ${port}` : `no answer on ${ports.join('/')}`);
if (!port) finish(true);

// ---- Add to Home Screen: a one-time transfer secret from a paired phone ------------------------
// After the relaunch, so its failed pairings do not add up with the refusals above (5 lock an
// address out).

timing.section('transfer');
if (!quick) {
  const tester = new Channel({ host: tvHost, port, key, token });
  await tester.open();
  const ask = async () => {
    const answer = tester.next((m) => m.t === 'transfer');
    tester.send({ t: 'transfer' });
    const message = await answer;
    return typeof message?.secret === 'string' ? new Uint8Array(Buffer.from(message.secret, 'base64url')) : null;
  };
  const transfer = await ask();
  check('a paired phone gets a transfer secret for its Home Screen copy', transfer?.length === 32);
  if (transfer) {
    const home = await enrol(tvHost, port, transfer, 'e2e Home Screen');
    check('the transfer secret pairs the Home Screen copy as a phone of its own, with no approval',
      home?.length === 32 && b64url(home) !== b64url(transfer));
    const again = await closeCode(tvHost, port, pairingKeys(transfer).token);
    check('a transfer secret works once: then it is refused as used (4410)', again === 4410, `closed with ${again}`);
  }
  // This launch's transfer secrets last 4 s (-WBPhoneRemoteTransferSeconds); the TV checks every 2 s.
  // Asked until it is refused: at first it still opens an enrolment (no close code), after at most
  // 6 s nothing. Opening one without enrolling uses nothing up.
  const unused = await ask();
  const issued = Date.now();
  const fresh = unused ? await closeCode(tvHost, port!, pairingKeys(unused).token) : 0;
  let expired: number | null = null;
  while (unused && expired !== 4401 && Date.now() - issued < 10000) {
    await sleep(500);
    expired = await closeCode(tvHost, port!, pairingKeys(unused).token);
  }
  const after = ((Date.now() - issued) / 1000).toFixed(1);
  check('an unused transfer secret expires: then it opens nothing (4401)', fresh === null && expired === 4401,
    `at first ${fresh === null ? 'open' : `closed with ${fresh}`}, after ${after} s closed with ${expired}`);
  tester.close();
}
timing.section('agent access');
const agent = new Phone();
await agent.open();
/** The agent socket's messages since it opened, kinds and times, for `explainSilence`. */
const agentHeard: string[] = [];
agent.listeners.push((m) => agentHeard.push(`${new Date().toISOString().slice(11, 23)} ${m.t}${m.t === 'notice' ? ` ${m.code}` : ''}`));
async function ask(message: Record<string, unknown>): Promise<Message> {
  const asked = Date.now();
  const answer = agent.next((m) => m.t === 'ui', 15000);
  agent.send(message);
  const reply = await answer;
  if (!reply) explainSilence(asked, message);
  return reply || { t: 'ui', text: '', error: 'no answer' };
}
/** After the first agent request with no answer, once: what the TV did since the relaunch. The
 *  quick tier failed every agent check this way, and on 2026-12-01 twice after a first answer,
 *  when nothing printed (docs/bugs/2026-11-16-e2e-quick-agent-access-no-answer.md). It tells a
 *  closed socket from an open one, an app that died (no process) or went to the background (its
 *  log, tvOS's PineBoard) from one that runs in front and does not answer. */
let explained = false;
function explainSilence(asked: number, message: Record<string, unknown>) {
  if (explained) return;
  explained = true;
  console.log(`NOTE  no answer in 15 s to ${JSON.stringify(message)}, asked at ${iso(asked)}; `
    + `the socket is ${agent.closed === null ? 'open' : `closed with ${agent.closed}`}`);
  console.log(`NOTE  the agent socket heard, last 15: ${agentHeard.slice(-15).join(' | ') || 'nothing'}`);
  explainRelaunch(asked);
  if (!sim) return;
  try {
    const running = execFileSync('xcrun', ['simctl', 'spawn', sim, 'launchctl', 'list'], { timeout: 30000 }).toString()
      .split('\n').find((line) => line.includes(bundle));
    console.log(`NOTE  the app's process: ${running ? running.trim() : 'none (not running)'}`);
  } catch (error) {
    console.log(`NOTE  the app's process: launchctl failed (${String(error).slice(0, 80)})`);
  }
  try {
    const seconds = Math.ceil((Date.now() - (lastLaunch?.began ?? asked)) / 1000) + 5;
    const lines = execFileSync('xcrun', ['simctl', 'spawn', sim, 'log', 'show', '--style', 'compact', '--last', `${seconds}s`,
      '--predicate', `process == "PineBoard" AND (eventMessage CONTAINS "${bundle}" OR eventMessage CONTAINS "kiosk")`],
    { timeout: 90000, maxBuffer: 64 * 1024 * 1024 }).toString().split('\n').filter((line) => /^\d{4}-/.test(line));
    console.log(`NOTE  tvOS (PineBoard) on the app and the Home screen since the relaunch, ${lines.length} lines${lines.length > 25 ? ' (the last 25)' : ''}:`);
    for (const line of lines.slice(-25)) console.log(`        ${line.slice(0, 240)}`);
  } catch (error) {
    console.log(`NOTE  tvOS's log could not be read (${String(error).slice(0, 80)})`);
  }
}
/** A press or key answered at once (`settle: 0`), then `ui` until `ready` holds for the screen, for
 *  at most `ms`: as long as the app needs, where the default answer waits a fixed 1.5 s. The answer
 *  carries the press's result or error and the last screen read. */
async function act(message: Record<string, unknown>, ready?: (text: string) => boolean, ms = 8000): Promise<Message> {
  const answer = await ask({ ...message, settle: 0 });
  if (!ready || answer.error) return answer;
  let text: string = answer.text;
  for (const start = Date.now(); !ready(text) && Date.now() - start < ms;) {
    await sleep(100);
    text = (await ask({ t: 'ui' })).text;
  }
  return { ...answer, text };
}
const inToolbar = (text: string) => text.includes('focus: [toolbar.');
/** The sidebar beside the toolbar: its pinned rows are listed. */
const inSidebar = (text: string) => text.includes('[sidebar.settings]') && text.includes('[sidebar.newTab]');
/** Play/Pause raises the toolbar (design stage 6a); a screen opened from it closes back onto it. */
async function raiseToolbar(): Promise<Message> {
  const now = await ask({ t: 'ui' });
  if (inToolbar(now.text)) return now;
  return act({ t: 'key', key: 'playpause' }, inToolbar);
}
/** All Tabs, from the toolbar. */
async function openAllTabs(): Promise<Message> {
  const raised = await raiseToolbar();
  if (raised.error) return raised;
  return act({ t: 'press', id: 'toolbar.allTabs' }, inTabs);
}
const inTabs = (text: string) => text.includes('TabSwitcherView');
const onPage = (text: string) => /^screen: BrowserViewController\n/.test(text);
let reply = await ask({ t: 'ui' });
check('with agent access, ui describes the screen', /^screen: BrowserViewController/.test(reply.text),
  reply.error ? `${reply.error}${agent.closed === null ? ', socket open' : `, socket closed with ${agent.closed}`}`
    : reply.text.split('\n')[0]);
// The Play/Pause checks start from a page, in a tab of the test's own (closed with the held-menu
// check's tabs). Over the start page the toolbar is already up, so Play/Pause went on to the
// sidebar and both checks failed whenever an earlier run had left only a start page open
// (docs/bugs/2026-11-15-e2e-fails-under-heavy-load.md).
agent.send({ t: 'open', text: pageURL, newTab: true });
await agent.until((s) => s.page?.url === pageURL && s.page.title === 'ready', 15000);
await act({ t: 'ui' }, (text) => text.includes(`page: "ready" ${pageURL}`) && !inToolbar(text));
reply = await act({ t: 'key', key: 'playpause' }, inToolbar);
check('key playpause raises the toolbar, and its controls are listed by identifier',
  inToolbar(reply.text) && reply.text.includes('[toolbar.allTabs] button'), reply.error || reply.text.split('\n')[0]);
check('the toolbar has no More since the old menu went (stage 6d)', !reply.text.includes('toolbar.more'),
  reply.text.split('\n')[0]);
reply = await act({ t: 'key', key: 'playpause' }, inSidebar);
check('key playpause again opens the sidebar beside the toolbar', inSidebar(reply.text),
  reply.error || reply.text.split('\n')[0]);
// A page the phone opens is what the viewer looks at next: the sidebar and the toolbar close over
// it. The sidebar stayed open over the new page (first-time walkthrough, 2026-12-16).
agent.send({ t: 'open', text: `${pageURL}#phone`, newTab: false });
reply = await act({ t: 'ui' }, (text) => onPage(text) && !inSidebar(text) && !inToolbar(text));
check('a page the phone opens closes the sidebar and the toolbar over it',
  onPage(reply.text) && !inSidebar(reply.text) && !inToolbar(reply.text), reply.error || reply.text.split('\n')[0]);
reply = await openAllTabs();
check('press by identifier opens All Tabs', !!reply.result && inTabs(reply.text),
  reply.error || reply.text.split('\n')[0]);
reply = await act({ t: 'press', label: 'no such button' });
check('press on something not on screen says so', /^nothing on screen/.test(reply.error || ''), reply.error);
reply = await act({ t: 'key', key: 'menu' }, onPage);
check('key menu closes the panel', onPage(reply.text), reply.text.split('\n')[0]);

timing.section('search screen');
// The TV's search screen takes the phone's text as a page's field does (C61; new-user walkthrough,
// 2026-12-17, finding 7). It said "Type on your phone" while the phone had no prompt and its text
// reached the field only through Open, which closed the screen. Now the state calls it a search
// prompt, Fill puts the text in its field, and Fill and Go opens it as Return on the TV would.
const inSearch = (text: string) => text.includes('AddressSearchController');
await raiseToolbar();
reply = await act({ t: 'press', id: 'toolbar.address' }, inSearch);
state = await agent.until((s) => !!s.prompt?.search, 5000);
check('the search screen reaches the phone as a search prompt, with no title',
  inSearch(reply.text) && !!state && !state.prompt?.title && !state.prompt?.secure,
  `${reply.error || reply.text.split('\n')[0]}; ${JSON.stringify(agent.state?.prompt)}`);
const searched = `${pageURL}#searched`;
agent.send({ t: 'type', text: searched, submit: false });
reply = await act({ t: 'ui', all: true }, (text) => text.includes(searched));
check('Fill from the phone puts its text in the search field, and the screen stays open',
  inSearch(reply.text) && reply.text.includes(searched), reply.error || reply.text.split('\n')[0]);
agent.send({ t: 'type', text: searched, submit: true });
state = await agent.until((s) => s.page?.url === searched && !s.prompt, 10000);
reply = await act({ t: 'ui' }, onPage);
check('Fill and Go from the phone opens it and closes the search screen', !!state && onPage(reply.text),
  `${agent.state?.page?.url}; ${reply.text.split('\n')[0]}`);
// Address completion (C35) follows the field's text however it got there: a part of a visited
// page's address filled from the phone shows the completion row, as typing it on the TV does. Fill
// and Go then acts on the phone's text, as Return does, not on the completion the field cannot show.
const partial = `${new URL(pageURL).host}/te`;
await raiseToolbar();
reply = await act({ t: 'press', id: 'toolbar.address' }, inSearch);
state = await agent.until((s) => !!s.prompt?.search, 5000);
agent.send({ t: 'type', text: partial, submit: false });
reply = await act({ t: 'ui', all: true }, (text) => text.includes('search.completion'));
check('a visited page\'s address filled in part from the phone shows its completion row',
  inSearch(reply.text) && reply.text.includes('search.completion'), reply.error || reply.text.split('\n')[0]);
agent.send({ t: 'type', text: partial, submit: true });
state = await agent.until((s) => !!s.page?.url?.endsWith(`${partial}`) && !s.prompt, 10000);
check('Fill and Go opens the phone\'s text, not the completion', !!state, agent.state?.page?.url);

timing.section('held menu');
// All Tabs closes a tab through a held Select's menu, which a phone cannot do: it lists each card's
// actions as rows under it (docs/remote.md, The screen list) and presses one by its place. With 20
// tabs, more than the grid shows at once: the new tab's card, the last, was off screen and missing
// from the list past 12 (docs/bugs/2026-11-14-held-menu-rows-missing.md). The grid is lazy and
// opens scrolled to it, so the phone lists the cards around it, not all 20.
{
  const heldTabs = 20;
  const before = agent.state!.tabs.length;
  for (let count = before; count < heldTabs - 1; count++) agent.send({ t: 'tab', op: 'new' });
  await agent.until((s) => s.tabs.length >= heldTabs - 1, 15000);
  const filled = agent.state!.tabs.length;
  agent.send({ t: 'tab', op: 'new' });
  await agent.until((s) => s.tabs.length === filled + 1, 8000);
  await openAllTabs();
  const rows = () => (agent.state?.screen?.sections || []).flatMap((section) => section.controls);
  // The current tab's card is marked selected; its Close Tab is the row right under it.
  const closeOfNewTab = () => {
    const card = rows().findIndex((c) => c.s && c.l === 'Start Page');
    return card >= 0 && rows()[card + 1]?.l === 'Close Tab' ? card + 1 : -1;
  };
  // The grid as it is with the new tab in it: a list sent before the grid caught up names one tab
  // fewer, and a press on it is refused once the TV replaces it (`screen-changed`).
  const listsEveryTab = () => rows().some((c) => c.l === `${filled + 1} Tabs`);
  await agent.until(() => listsEveryTab() && closeOfNewTab() >= 0, 8000);
  // A card is a row with its own Close Tab under it: those the lazy grid has made.
  const cards = rows().filter((c, i) => rows()[i + 1]?.l === 'Close Tab' && rows()[i + 1]?.h === c.l).length;
  check(`with ${filled + 1} tabs the phone lists the new tab's card, last in the grid, with its held-menu actions (Close Tab first) as rows`,
    closeOfNewTab() >= 0 && rows()[closeOfNewTab() + 1]?.l === 'Close Other Tabs',
    `${agent.state?.tabs.length} tabs, ${cards} cards: ${rows().map((c) => (c.h ? `${c.l}/${c.h}` : c.l)).join(' | ')}`);
  // The system's More menu cannot be pressed from the phone, so its items are actions under More.
  check('the phone lists More\'s items (Close All) as rows under it',
    rows().some((c) => c.l.startsWith('Close All') && c.h === 'More'), rows().map((c) => `${c.l}/${c.h}`).join(' | '));
  if (closeOfNewTab() >= 0) agent.send({ t: 'ctl', id: agent.state!.screen!.id, i: closeOfNewTab() });
  state = await agent.until((s) => s.tabs.length === filled, 8000);
  check('pressing a listed Close Tab on the phone closes that tab on the TV', !!state,
    `${agent.state!.tabs.length} tabs, ${filled} before`);
  await act({ t: 'key', key: 'menu' }, onPage);
  // The tabs this check opened, and the new one if the press did not close it.
  const opened = agent.state!.tabs.filter((tab) => !first!.tabs.some((old) => old.id === tab.id));
  for (const tab of opened) agent.send({ t: 'tab', op: 'close', id: tab.id });
  await agent.until((s) => s.tabs.length <= before, 8000);
}

timing.section('private tab');
// A private tab's title and address never reach a paired phone: not in the state, not in the
// screen list, whether the private tab is on screen or only in the tab grid.
const secretURL = pageURL.replace('/test', '/secret');
const tabsBefore = agent.state?.tabs.length;
const privatePage = (text: string) => /^page: .*\(private\)/m.test(text);
/** Presses a held Select's item that the phone lists as a row under its control (docs/remote.md,
 *  The screen list): `label` under the control named `under`. The list the phone has can be the
 *  one from before the last screen change (All Tabs closing onto the toolbar reaches the phone a
 *  moment later): the TV refuses a press on it with `screen-changed` and sends the new list, so
 *  the press is made again on that one (docs/bugs/2026-11-16-e2e-held-press-on-stale-list.md). */
let staleLists = 0;
async function pressHeldItem(label: string, under: string): Promise<boolean> {
  const rows = () => (agent.state?.screen?.sections || []).flatMap((section) => section.controls);
  const index = () => rows().findIndex((c) => c.l === label && c.h === under);
  for (let attempt = 0; attempt < 3; attempt++) {
    if (!(await agent.until(() => index() >= 0, 8000))) return false;
    const list = agent.state!.screen!.id;
    // A refusal comes back at once, before the new list; a press that landed gets no answer of
    // its own, only the screen it opened (no list over a page).
    const refused = agent.next((m) => m.t === 'notice' && m.code === 'screen-changed', 3000);
    agent.send({ t: 'ctl', id: list, i: index() });
    const moved = agent.until((s) => s.screen?.id !== list, 3000).then(() => null);
    if (!(await Promise.race([refused, moved]))) return true;
    staleLists++;
    await agent.until((s) => !!s.screen && s.screen.id !== list, 3000);
  }
  return false;
}
// New Private Tab: New Tab held in the toolbar (the old menu's Private Tab went in stage 6d).
await raiseToolbar();
check('the phone lists New Tab\'s held item New Private Tab, and pressing it opens a private tab',
  await pressHeldItem('New Private Tab', 'New Tab')
    && privatePage((await act({ t: 'ui' }, privatePage)).text),
  `${agent.state?.screen ? 'listed' : 'no screen list'}, ${staleLists} presses refused as screen-changed`);
agent.send({ t: 'open', text: secretURL, newTab: false });
reply = await ask({ t: 'ui' });
for (const start = Date.now(); !reply.text.includes(secretTitle) && Date.now() - start < 15000;) {
  await sleep(100);
  reply = await ask({ t: 'ui' });
}
const seen: string[] = [];
agent.listeners.push((message) => { if (message.t === 'state') seen.push(JSON.stringify(message)); });
// Every state while the toolbar, the sidebar, then the tab grid, is up: wait until the phone has
// the screen list of each, rather than a fixed time.
await raiseToolbar();
const privateToolbar = await agent.until((s) => !!s.screen && seen.length > 0, 5000).then(() => agent.state?.screen);
await act({ t: 'key', key: 'playpause' }, inSidebar);
const privateSidebar = await agent.until((s) => !!s.screen && s.screen.id !== privateToolbar?.id, 5000)
  .then(() => agent.state?.screen);
await act({ t: 'key', key: 'playpause' }, onPage);
await openAllTabs();
await agent.until((s) => !!s.screen && s.screen.id !== privateSidebar?.id, 5000);
const leaks = seen.filter((text) => text.includes(secretTitle) || text.includes('/secret'));
check('a private tab\'s title and address are never sent to the phone (state, toolbar, sidebar, tab grid)',
  reply.text.includes(secretTitle) && seen.length > 0 && leaks.length === 0 && !!privateToolbar && !!privateSidebar,
  `${seen.length} states, ${leaks.length} with the private page`);
check('over a private tab the Page tab has no site name, and its choices are dimmed',
  agent.state?.site?.isPrivate === true && !('name' in agent.state.site)
    && agent.state.site.settings.filter((entry) => !entry.enabled).every((entry) => !('value' in entry)));
await act({ t: 'key', key: 'menu' }, onPage);
// Close This Tab: All Tabs held in the toolbar.
await raiseToolbar();
await pressHeldItem('Close This Tab', 'All Tabs');
await act({ t: 'ui' }, (text) => onPage(text) && !privatePage(text));
check('the private test tab is closed again', agent.state?.tabs.length === tabsBefore
  && !(agent.state?.tabs || []).some((tab) => tab.url.includes('/secret')), `${agent.state?.tabs.length} tabs`);
agent.close();

// ---- Profiles from the phone (a simulator only: it adds and deletes a profile) ----------------

if (sim && !quick) {
  timing.section('profiles');
  const testProfile = 'e2e0e2e0';
  const testName = `Test ${testProfile}`;
  // `-WBProfilePIN none`: a run that stopped halfway may have left the test profile with its PIN.
  const appArgs = ['-WBAgentAccess', 'YES', '-WBProfile', testProfile, '-WBProfilePIN', 'none', '-WBProfileLockSeconds', '2'];
  launch(appArgs);
  port = await findPort(tvHost, 20000, token);
  check('the TV serves the panel in a test profile', !!port);
  if (!port) finish(true);
  let p = new Phone();
  await p.open();
  const askOn = async (message: Record<string, unknown>): Promise<Message> => {
    const answer = p.next((m) => m.t === 'ui', 15000);
    p.send(message);
    return (await answer) || { t: 'ui', text: '', error: 'no answer' };
  };
  /** As `act` above, on this phone. */
  const actOn = async (message: Record<string, unknown>, ready?: (text: string) => boolean, ms = 8000): Promise<Message> => {
    const answer = await askOn({ ...message, settle: 0 });
    if (!ready || answer.error) return answer;
    let text: string = answer.text;
    for (const start = Date.now(); !ready(text) && Date.now() - start < ms;) {
      await sleep(100);
      text = (await askOn({ t: 'ui' })).text;
    }
    return { ...answer, text };
  };
  const topScreen = (text: string) => text.split('\n')[0];
  /** Menu until the page is on screen again, each press after the last one's screen went. */
  async function backToPage() {
    for (let i = 0; i < 4; i++) {
      const top = topScreen((await askOn({ t: 'ui' })).text);
      if (top === 'screen: BrowserViewController') return;
      await actOn({ t: 'key', key: 'menu' }, (text) => topScreen(text) !== top, 3000);
    }
  }
  const listed = () => (p.state?.screen?.sections || []).flatMap((section) => section.controls);
  const axe = (...keys: string[]) => execFileSync('axe', ['key', ...keys, '--udid', sim], { stdio: 'ignore' });
  // Edit Profile for `id`, from the picker over the page: the sidebar's profile row, focus on the card
  // (axe arrows), a long press, Edit Profile. Settings > Profiles would be the other way in, but
  // its row closed Settings in the simulator on 2026-11-08 instead of opening Edit Profile.
  async function openEdit(id: string): Promise<boolean> {
    // Play/Pause right after a screen went can be dropped (as in FocusTransitions): again if the
    // toolbar did not come. The next Play/Pause opens the sidebar, whose profile row shows from the
    // second profile on, as here.
    for (let i = 0; i < 3; i++) {
      if ((await actOn({ t: 'key', key: 'playpause' }, (text) => text.includes('focus: [toolbar.'), 3000)).text
        .includes('focus: [toolbar.')) break;
    }
    await actOn({ t: 'key', key: 'playpause' }, (text) => text.includes('[sidebar.profile]'));
    await actOn({ t: 'press', id: 'sidebar.profile' }, (text) => text.includes('focus: [profiles.card.'));
    for (let i = 0; i < 8 && !(await askOn({ t: 'ui' })).text.includes(`focus: [profiles.card.${id}]`); i++) {
      axe('79');
      await sleep(300);
    }
    axe('40', '--duration', '1.2');
    await sleep(1500);
    axe('40');
    for (let i = 0; i < 10; i++) {
      await sleep(500);
      if ((await askOn({ t: 'ui' })).text.includes('[profiles.edit.')) return true;
    }
    return false;
  }
  const notices = () => p.messages.filter((m) => m.t === 'notice').length;
  const typePIN = (pin: string) => { for (const digit of pin) p.send({ t: 'pin', digit: Number(digit) }); };

  let s = await p.until((x) => x.profile?.id === testProfile);
  const ids = (p.state?.profiles || []).map((entry) => entry.id);
  const keys = new Set((p.state?.profiles || []).flatMap((entry) => Object.keys(entry)));
  check('the state names the active profile and lists the profiles, Guest last, by name and picture only',
    !!s && s.profile?.name === testName && ids.includes('default') && ids.includes(testProfile) && ids.at(-1) === 'guest'
      && p.state?.profiles?.at(-1)?.guest === true && [...keys].every((k) => ['id', 'name', 'symbol', 'color', 'guest'].includes(k)),
    JSON.stringify(p.state?.profiles));

  // A PIN for the test profile, typed on the phone's pad: Edit Profile > Set PIN, then the four
  // digits twice.
  const edit = await openEdit(testProfile);
  const setPIN = edit && !!(await askOn({ t: 'press', id: 'profiles.edit.setPIN' })).result;
  s = await p.until((x) => x.pin?.step === 'new' && x.pin.digits === 0, 10000);
  check('Set PIN on the TV shows its pad on the phone, with no digits', !!s && setPIN,
    `edit ${edit}, set ${setPIN}, ${JSON.stringify(p.state?.pin)}`);
  p.send({ t: 'pin', digit: 1 });
  p.send({ t: 'pin', digit: 2 });
  s = await p.until((x) => x.pin?.digits === 2);
  check('each digit from the phone fills a dot, and the state carries only the count',
    !!s && Object.keys(s.pin || {}).every((k) => ['profile', 'digits', 'step', 'msg'].includes(k)), JSON.stringify(p.state?.pin));
  p.send({ t: 'pin', delete: true });
  s = await p.until((x) => x.pin?.digits === 1);
  check('delete from the phone takes the last digit off', !!s, JSON.stringify(p.state?.pin));
  typePIN('234');
  s = await p.until((x) => x.pin?.step === 'confirm' && x.pin.digits === 0);
  typePIN('1234');
  // The TV's pad goes; the phone's own session pad comes, as the new PIN locks the session.
  s = await p.until((x) => !x.pin || (x.phoneLocked === true && x.pin.step === 'current'));
  check('the new PIN, typed twice on the phone, is set', !!s, JSON.stringify(p.state?.pin));

  // A new PIN on the open profile locks every phone's session, this one too (owner, 2026-11-08):
  // the locked state only, a command answers `locked`, and the PIN typed on this phone unlocks
  // this session alone; another session stays locked.
  s = await p.until((x) => x.phoneLocked === true);
  const lockedNow = JSON.stringify(p.state);
  check('a new PIN locks the phone\'s session: its pad, and no tabs, page, screen or profiles',
    !!s && p.state?.tabs.length === 0 && !p.state?.page && !p.state?.screen && (p.state?.profiles || []).length === 0
      && p.state?.pin?.digits === 0 && !lockedNow.includes(pageURL), lockedNow.slice(0, 240));
  let lockedNotice = p.next((m) => m.t === 'notice' && m.code === 'locked', 4000);
  p.send({ t: 'tab', op: 'new' });
  check('a locked session\'s command answers locked', !!(await lockedNotice));
  typePIN('9999');
  s = await p.until((x) => x.phoneLocked === true && x.pin?.msg === 'wrong' && x.pin.digits === 0);
  check('a wrong PIN on the phone says so and its session stays locked', !!s, JSON.stringify(p.state?.pin));
  typePIN('1234');
  s = await p.until((x) => !x.phoneLocked && (x.profiles || []).length > 0);
  check('the right PIN on the phone unlocks its session', !!s, JSON.stringify(p.state).slice(0, 200));
  const other = new Phone();
  await other.open();
  const otherState = await other.until((x) => x.phoneLocked === true);
  lockedNotice = other.next((m) => m.t === 'notice' && m.code === 'locked', 4000);
  other.send({ t: 'tab', op: 'new' });
  check('another session stays locked while this one is unlocked', !!otherState && otherState.tabs.length === 0
    && !!(await lockedNotice), JSON.stringify(otherState).slice(0, 200));
  other.close();
  // Edit Profile, then the picker.
  await backToPage();

  // Switching from the phone: the phone stays connected and gets the new profile.
  p.send({ t: 'profile', id: 'default' });
  s = await p.until((x) => x.profile?.id === 'default', 15000);
  check('a profile without a PIN opens at once from the phone, which stays connected through the switch',
    !!s && p.closed === null && !p.state?.pin, JSON.stringify(p.state?.profile));

  let before = notices();
  p.send({ t: 'profile', id: testProfile });
  s = await p.until((x) => x.pin?.step === 'current' && x.pin.profile === testName && x.pin.digits === 0);
  check('a profile with a PIN puts the TV\'s pad on the phone, and the TV stays on its profile',
    !!s && p.state?.profile?.id === 'default' && notices() === before, JSON.stringify(p.state?.pin));
  typePIN('0000');
  s = await p.until((x) => x.pin?.msg === 'wrong' && x.pin.digits === 0);
  check('a wrong PIN says so and switches nothing', !!s && p.state?.profile?.id === 'default', JSON.stringify(p.state?.pin));
  p.send({ t: 'pin', cancel: true });
  s = await p.until((x) => !x.pin);
  // The barrier for the stray key: the next switch's pad, asked for after it on the same
  // connection. Every state until that pad shows must have no pad and the default profile, and
  // the pad must open empty (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md; a wait of
  // 0.8 s before).
  const strayStates: State[] = [];
  const keepStates = (m: Message) => { if (m.t === 'state') strayStates.push(m as State); };
  p.listeners.push(keepStates);
  p.send({ t: 'pin', digit: 1 });
  // While the cancelled pad is still closing, the TV answers a switch `busy` (`switchProfile`): ask
  // again then. The first ask already came after the stray key, so the order holds.
  let pad: State | null = null;
  let busyAnswers = 0;
  for (let tries = 0; tries < 10 && !pad; tries++) {
    const busy = p.next((m) => m.t === 'notice' && m.code === 'busy', 8000);
    p.send({ t: 'profile', id: testProfile });
    const shown = p.until((x) => x.pin?.step === 'current');
    if ((await Promise.race([shown, busy.then((m) => (m ? 'busy' : null))])) === 'busy') {
      busyAnswers++;
      await sleep(300);
    } else {
      pad = await shown;
    }
  }
  p.listeners = p.listeners.filter((listener) => listener !== keepStates);
  const beforePad = strayStates.slice(0, strayStates.findIndex((x) => !!x.pin));
  check('cancel closes the pad; a key with no pad up does nothing', !!s && !!pad && pad.pin?.digits === 0
    && beforePad.every((x) => !x.pin && x.profile?.id === 'default'),
    `${beforePad.length} states before the next pad, which has ${pad?.pin?.digits ?? 'no'} digits; `
      + `the switch was answered busy ${busyAnswers} time${busyAnswers === 1 ? '' : 's'}`);
  typePIN('1234');
  s = await p.until((x) => x.profile?.id === testProfile && !x.pin, 15000);
  check('the right PIN from the phone switches to the profile, and that phone, which typed it, stays unlocked',
    !!s && p.closed === null && !p.state?.phoneLocked, JSON.stringify(p.state?.profile));
  // The PIN typed at the TV unlocks no phone (a count of the phone's digits was enough before
  // docs/bugs/2026-11-15-tv-pin-unlocks-asking-phone.md): this phone asks for the switch and sends four
  // wrong digits, then the right PIN comes from the TV's own pad (agent access presses its keys, as
  // the Siri Remote does). The switch happens, and this phone's session is locked in the new
  // profile until it types the PIN: two PINs, not one (owner, 2026-12-17, reverting c6b49d8d).
  p.send({ t: 'profile', id: 'default' });
  await p.until((x) => x.profile?.id === 'default' && !x.pin, 15000);
  p.send({ t: 'profile', id: testProfile });
  await p.until((x) => x.pin?.step === 'current' && x.pin.digits === 0);
  typePIN('0000');
  await p.until((x) => x.pin?.msg === 'wrong' && x.pin.digits === 0);
  for (const digit of '1234') await askOn({ t: 'press', id: `pin.key.${digit}` });
  s = await p.until((x) => x.profile?.id === testProfile && !x.pin?.msg && x.phoneLocked === true, 15000);
  check('after four wrong digits from the phone, the right PIN typed at the TV switches, and that phone stays locked',
    !!s && p.closed === null && p.state?.tabs.length === 0, JSON.stringify(p.state).slice(0, 200));
  typePIN('1234');
  s = await p.until((x) => x.profile?.id === testProfile && !x.phoneLocked, 10000);
  check('that phone unlocks with the PIN typed on it', !!s, JSON.stringify(p.state?.pin));
  before = notices();
  p.send({ t: 'profile', id: 'guest' });
  s = await p.until((x) => x.profile?.guest === true, 15000);
  check('Guest opens from the phone, named by the TV', !!s && !!s.profile?.name && notices() === before,
    JSON.stringify(p.state?.profile));
  p.send({ t: 'profile', id: 'nope0000' });
  const gone = await p.next((m) => m.t === 'notice' && m.code === 'profile-gone', 4000);
  check('a profile the TV does not have is answered as gone', !!gone);

  // A profile locked after the app was away (-WBProfileLockSeconds 2) sends nothing of its pages;
  // a phone's new session is locked too. The PIN typed on the phone's lock screen unlocks that
  // session and the TV with it, whether the TV shows its locked picker or its pad: one PIN, not a
  // second one on the TV's pad (docs/design/profiles.md, From the phone).
  p.send({ t: 'profile', id: testProfile });
  await p.until((x) => x.pin?.step === 'current');
  typePIN('1234');
  await p.until((x) => x.profile?.id === testProfile && !x.pin, 15000);
  p.send({ t: 'open', text: pageURL + '?locked', newTab: false });
  s = await p.until((x) => x.page?.url.endsWith('?locked'), 15000);
  /** Home on the TV, back after the lock's 2 s, and a new phone session. */
  const simulator: string = sim;
  async function awayAndBack() {
    execFileSync('xcrun', ['simctl', 'launch', simulator, 'com.apple.TVSettings'], { stdio: 'ignore' });
    // Away from the moment the app stopped its server (the phone's socket closes), then the lock's
    // 2 s and a margin: a fixed 4 s before.
    for (const start = Date.now(); p.closed === null && Date.now() - start < 10000;) await sleep(100);
    await sleep(2500);
    // Back to the front; were the app not running, a fresh launch still has suggestions off.
    execFileSync('xcrun', ['simctl', 'launch', simulator, bundle, ...testLaunchArgs], { stdio: 'ignore' });
    p.close();
    // Back in front the server starts again, maybe on another of its three ports (the old listener
    // can still hold the first for a moment).
    port = (await findPort(tvHost, 20000, token)) ?? port;
    p = new Phone();
    await p.open();
  }
  /** The app's diagnostics log lines that say how a phone's PIN unlocked the TV. */
  const unlockLines = () => {
    try {
      const data = execFileSync('xcrun', ['simctl', 'get_app_container', simulator, bundle, 'data']).toString().trim();
      return readFileSync(join(data, 'Library/Caches/Diagnostics/wb.log'), 'utf8').split('\n')
        .filter((line) => line.includes('on the TV too'));
    } catch {
      return [];
    }
  };
  await awayAndBack();
  // The phone's new session is locked first: nothing of the profile, every command `locked`.
  s = await p.until((x) => x.phoneLocked === true && x.profile?.id === testProfile);
  const lockedState = JSON.stringify(p.state);
  check('after Lock After a phone\'s new session is locked: no pages, tabs or screen', !!s && p.state?.tabs.length === 0
    && !p.state?.page && !p.state?.screen && !lockedState.includes('?locked'), lockedState.slice(0, 200));
  let refused = p.next((m) => m.t === 'notice' && m.code === 'locked', 4000);
  p.send({ t: 'btn', b: 'back' });
  check('Back from a locked session answers locked', !!(await refused));
  refused = p.next((m) => m.t === 'notice' && m.code === 'locked', 4000);
  p.send({ t: 'btn', b: 'home' });
  check('Home from a locked session answers locked, and the TV keeps its picker', !!(await refused) && !p.state?.page);
  typePIN('0000');
  s = await p.until((x) => x.phoneLocked === true && x.pin?.msg === 'wrong');
  check('a wrong PIN on the phone\'s lock screen unlocks neither the phone nor the TV', !!s && !p.state?.page,
    JSON.stringify(p.state?.pin));
  typePIN('1234');
  s = await p.until((x) => !x.phoneLocked && !!x.page?.url.endsWith('?locked'), 15000);
  check('the PIN on the phone\'s lock screen unlocks the TV too: its page comes back with no second PIN', !!s
    && !p.state?.pin && unlockLines().at(-1)?.includes('its locked picker') === true,
    JSON.stringify(p.state).slice(0, 200));

  // Locked again, and someone at the TV has opened its pad: the phone's PIN finishes that pad.
  await awayAndBack();
  s = await p.until((x) => x.phoneLocked === true && x.profile?.id === testProfile);
  // Select on the TV: the locked picker's focus is on the profile's own card, which opens its pad.
  // The locked session sees nothing of the TV's screen, so the log says which way it unlocked.
  await sleep(1000);
  axe('40');
  await sleep(1500);
  typePIN('1234');
  s = await p.until((x) => !x.phoneLocked && !!x.page?.url.endsWith('?locked'), 15000);
  check('with the TV\'s pad up, the PIN on the phone\'s lock screen finishes that pad and unlocks the TV', !!s
    && !p.state?.pin && unlockLines().at(-1)?.includes('its pad') === true,
    `${unlockLines().at(-1) ?? 'no log line'}; ${JSON.stringify(p.state).slice(0, 160)}`);

  // Delete the test profile again, from the default one: Edit Profile > Delete Profile > Delete.
  p.send({ t: 'profile', id: 'default' });
  await p.until((x) => x.profile?.id === 'default', 15000);
  await actOn({ t: 'ui' }, (text) => topScreen(text) === 'screen: BrowserViewController', 5000);
  const deleting = await openEdit(testProfile);
  let alert = false;
  let pressed = 'not pressed';
  if (deleting) {
    await actOn({ t: 'press', id: 'profiles.edit.delete.destructive' },
      (text) => topScreen(text).includes('AlertController'));
    // The system alert's Delete, listed in red (`alert.delete.destructive`, from its style), and
    // pressed from the phone's list as any other control: the TV chooses the action
    // (SystemAlertPress, docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md).
    alert = !!(await p.until(() => listed().some((c) => c.l === 'Delete' && c.x === true), 5000));
    const screen = p.state?.screen;
    const index = listed().findIndex((c) => c.l === 'Delete' && c.x === true);
    if (screen && index >= 0) {
      const refused = p.next((m) => m.t === 'notice', 3000);
      p.send({ t: 'ctl', id: screen.id, i: index });
      pressed = (await refused)?.code ?? 'pressed';
    }
  }
  s = await p.until((x) => !(x.profiles || []).some((entry) => entry.id === testProfile), 15000);
  check('the test profile is deleted again, from the phone\'s list of its alert, where Delete shows as destructive',
    !!s && alert,
    `edit ${deleting}, alert x ${alert}, ${pressed}, ${JSON.stringify(p.state?.profiles?.map((entry) => entry.id))}`);
  await backToPage();
  p.close();
} else if (!quick) {
  console.log('SKIP  profiles from the phone: simulator only (the checks add and delete a profile)');
}

pageServer.close();
finish();
