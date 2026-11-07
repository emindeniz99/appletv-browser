#!/usr/bin/env node
// End-to-end test of the phone remote against the running app (docs/testing.md#phone-remote).
//
//   node scripts/remote/e2e.mjs --sim <udid>              launch the installed app in a simulator
//   node scripts/remote/e2e.mjs --device <udid> --host <tv-ip>
//                                                         launch it on an Apple TV (devicectl)
//
// It launches the app with `-WBPhoneRemoteSecret <random secret>`, which turns the remote on with
// that secret for one launch, then acts as a phone: the same nacl.js the panel loads seals every
// message. It serves a test page from this Mac, opens it on the TV, and checks the effects through
// the state the TV publishes (the page title changes when the TV clicks, scrolls or fills a field).
// The security checks send what an attacker would and expect a refusal. Last, it relaunches the
// app with agent access (`-WBAgentAccess YES`, wb.mjs) and checks `ui`, `key` and `press`, which
// the first launch must have refused.
// Node 22 or later (global WebSocket). Exit status 0 when every check passed.

import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import { readFileSync, existsSync, mkdtempSync } from 'node:fs';
import { networkInterfaces, tmpdir } from 'node:os';
import { join } from 'node:path';
import { b64url, Channel, findPort, pairingKeys, raw as rawRequest, sleep } from './channel.mjs';

const args = Object.fromEntries(process.argv.slice(2).reduce((pairs, arg, i, all) => {
  if (arg.startsWith('--')) pairs.push([arg.slice(2), all[i + 1] && !all[i + 1].startsWith('--') ? all[i + 1] : true]);
  return pairs;
}, []));
const bundle = 'local.appletvbrowser';
const tvHost = args.host || '127.0.0.1';

const results = [];
function check(name, ok, detail = '') {
  results.push({ name, ok });
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? `  (${detail})` : ''}`);
}

// ---- Pairing values, derived as the panel derives them ------------------------------------

const secret = new Uint8Array(randomBytes(32));
const { key, token } = pairingKeys(secret);

// ---- Launch ----------------------------------------------------------------------------------

function launch(extra = []) {
  const appArgs = ['-WBPhoneRemoteSecret', b64url(secret), ...extra];
  if (args.sim) {
    try { execFileSync('xcrun', ['simctl', 'terminate', args.sim, bundle], { stdio: 'ignore' }); } catch {}
    execFileSync('xcrun', ['simctl', 'launch', args.sim, bundle, ...appArgs], { stdio: 'ignore' });
  } else if (args.device) {
    execFileSync('xcrun', ['devicectl', 'device', 'process', 'launch', '--terminate-existing', '--device', args.device,
      bundle, '--', ...appArgs], { stdio: 'ignore' });
  } else {
    console.error('Pass --sim <udid> or --device <udid> --host <tv-ip>.');
    process.exit(2);
  }
}
launch();

// ---- Raw HTTP, for requests a browser would never let a page make ------------------------------

const raw = (port, method, path, headers) => rawRequest(tvHost, port, method, path, headers);

let port = await findPort(tvHost, 20000, token);
check('the TV serves the panel', !!port, port ? `port ${port}` : 'no answer on 47801-47803');
if (!port) process.exit(1);
const origin = `http://${tvHost}:${port}`;

const panel = await raw(port, 'GET', '/', { Host: `${tvHost}:${port}` });
check('the panel has a CSP and no-store', (panel.headers['content-security-policy'] || '').includes("script-src 'self'")
  && panel.headers['cache-control'] === 'no-store');

const upgrade = (extra) => ({
  Host: `${tvHost}:${port}`, Upgrade: 'websocket', Connection: 'Upgrade', 'Sec-WebSocket-Version': '13',
  'Sec-WebSocket-Key': randomBytes(16).toString('base64'), ...extra,
});
const refusals = [
  ['a wrong Host (DNS rebinding) is refused', 'GET', '/', { Host: `attacker.example:${port}` }, 421],
  ['a GET that tries to act is refused', 'GET', '/api/open?url=https%3A%2F%2Fevil.example', { Host: `${tvHost}:${port}` }, 404],
  ['a POST is refused', 'POST', '/ws', { Host: `${tvHost}:${port}`, 'Content-Length': '0' }, 405],
  ['a request from another origin is refused, even with the token', 'GET', '/ws',
    upgrade({ Origin: 'http://attacker.example', 'Sec-WebSocket-Protocol': `tvremote.v1, tvremote.token.${token}` }), 403],
  ['a cross-site fetch is refused', 'GET', '/', { Host: `${tvHost}:${port}`, 'Sec-Fetch-Site': 'cross-site' }, 403],
  ['a wrong token is refused', 'GET', '/ws',
    upgrade({ 'Sec-WebSocket-Protocol': 'tvremote.v1, tvremote.token.AAAAAAAAAAAAAAAAAAAAAAAA' }), 401],
  ['no token is refused', 'GET', '/ws', upgrade({}), 401],
];
for (const [name, method, path, headers, status] of refusals) {
  const response = await raw(port, method, path, headers);
  check(name, response.status === status, `got ${response.status}`);
}

// ---- The phone -----------------------------------------------------------------------------

class Phone extends Channel {
  constructor() {
    super({ host: tvHost, port, key, token });
    this.messages = [];
    this.state = null;
    this.recorded = [];
  }

  receive(message) {
    this.messages.push(message);
    if (message.t === 'state') this.state = message;
  }

  send(message) { const frame = super.send(message); this.recorded.push(frame); return frame; }
  sendRaw(frame) { this.ws.send(frame); }

  async until(predicate, ms = 8000) {
    for (let waited = 0; waited < ms; waited += 100) {
      if (this.state && predicate(this.state)) return this.state;
      await sleep(100);
    }
    return null;
  }
}

// A test page from this Mac: four quadrants that name themselves in the title when clicked (with
// the click's detail), a field whose submitted value goes to the title, and a tall body that
// reports its scroll position. The field fills its quadrant: the page's place on screen depends
// on Settings > Page Margins, and a smaller field, placed for the Safe Area margins, ended up
// above the click once pages filled the screen.
const page = `<!doctype html><html><head><meta charset="utf-8"><title>ready</title>
<style>body{margin:0;height:400vh} div,form{position:fixed;width:50vw;height:50vh}
#a{left:0;top:0;background:#335} #b{left:50vw;top:0;background:#353} #c{left:0;top:50vh;background:#533}
input{font-size:40px;position:absolute;left:0;top:0;width:100%;height:100%;margin:0;box-sizing:border-box}
</style></head><body>
<div id="a" onclick="document.title='A '+event.detail"></div>
<div id="b" onclick="document.title='B '+event.detail"></div>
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
// WebKit can play it.
let video = null;
try {
  const file = join(mkdtempSync(join(tmpdir(), 'remote-e2e-')), 'clip.mp4');
  execFileSync('ffmpeg', ['-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=size=640x360:rate=25:duration=30',
    '-pix_fmt', 'yuv420p', '-movflags', '+faststart', file]);
  if (existsSync(file)) video = readFileSync(file);
} catch {}
const videoPage = `<!doctype html><html><head><meta charset="utf-8"><title>video</title></head>
<body style="margin:0;background:#000"><video src="/clip.mp4" muted playsinline preload="auto"
style="width:100vw;height:100vh"></video></body></html>`;
const pageServer = createServer((req, res) => {
  if (req.url === '/clip.mp4' && video) {
    const match = /bytes=(\d+)-(\d*)/.exec(req.headers.range || '');
    const start = match ? Number(match[1]) : 0;
    const end = match && match[2] ? Number(match[2]) : video.length - 1;
    res.writeHead(match ? 206 : 200, { 'Content-Type': 'video/mp4', 'Accept-Ranges': 'bytes',
      'Content-Length': end - start + 1, ...(match ? { 'Content-Range': `bytes ${start}-${end}/${video.length}` } : {}) });
    res.end(video.subarray(start, end + 1));
    return;
  }
  res.writeHead(200, { 'Content-Type': 'text/html' });
  res.end(req.url.startsWith('/video') ? videoPage : page);
});
await new Promise((resolve) => pageServer.listen(0, '0.0.0.0', resolve));
const macAddress = args.sim ? '127.0.0.1'
  : Object.values(networkInterfaces()).flat().find((a) => a.family === 'IPv4' && !a.internal)?.address;
const pageURL = `http://${macAddress}:${pageServer.address().port}/test`;

const phone = new Phone();
try {
  await phone.open();
  check('the WebSocket opens with the token and says hello', !!phone.challenge);
} catch (error) {
  check('the WebSocket opens with the token and says hello', false, String(error));
  process.exit(1);
}
const first = await phone.until(() => true);
check('the TV publishes its state', !!first && Array.isArray(first.tabs), first ? `${first.tabs.length} tabs` : 'none');

// An ordinary pairing must not read the screen or press anything: agent requests need a launch
// with -WBAgentAccess.
const unanswered = phone.next((m) => m.t === 'ui', 2000);
phone.send({ t: 'ui' });
phone.send({ t: 'press', id: 'menu.settings' });
check('without agent access, ui and press are refused', (await unanswered) === null);

// Open the page in a tab of the test's own: on the owner's Apple TV, the tabs already there are
// theirs (docs/testing.md). The test closes it at the end.
phone.send({ t: 'open', text: pageURL, newTab: true });
let state = await phone.until((s) => s.page && s.page.url.startsWith(pageURL) && s.page.title === 'ready', 15000);
check('an opened address loads on the TV', !!state, state ? state.page.url : JSON.stringify(phone.state?.page));
const testTab = phone.state?.tabs.find((tab) => tab.active);
await sleep(800);

// The pointer: to the top-left corner, then into quadrant A, click; across into B, click, then the
// second click of a double click. The title proves where the TV clicked and with which detail.
async function moveBy(dx, dy) {
  const steps = Math.ceil(Math.max(Math.abs(dx), Math.abs(dy)) / 400);
  for (let i = 0; i < steps; i++) { phone.send({ t: 'm', dx: dx / steps, dy: dy / steps }); await sleep(20); }
}
await moveBy(-2400, -1400);
await moveBy(300, 250);
await sleep(300);
phone.send({ t: 'c' });
state = await phone.until((s) => s.page?.title === 'A 1');
check('the pointer moved and the click landed in A', !!state, phone.state?.page?.title);
await moveBy(1100, 0);
await sleep(300);
phone.send({ t: 'c' });
phone.send({ t: 'd' });
state = await phone.until((s) => s.page?.title === 'B 2');
check('a double tap is a double click in B (detail 2)', !!state, phone.state?.page?.title);

// Replays: the recorded double click again, byte for byte, must do nothing. A fresh single click
// in A first, so an accepted replay would turn "A 1" into "A 2".
const replayed = phone.recorded.at(-1);
await moveBy(-1100, 0);
await sleep(500);
phone.send({ t: 'c' });
await phone.until((s) => s.page?.title === 'A 1');
await sleep(400);
phone.sendRaw(replayed);
await sleep(1000);
check('a replayed message is refused', phone.state?.page?.title === 'A 1', phone.state?.page?.title);

// Scroll with two fingers.
phone.send({ t: 's', dx: 0, dy: 300 });
state = await phone.until((s) => /^scrolled [1-9]/.test(s.page?.title || ''));
check('a two-finger scroll scrolls the page', !!state, phone.state?.page?.title);
phone.send({ t: 's', dx: 0, dy: -2000 });
await sleep(500);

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

// Tabs: a new tab with an address, listed, then closed by id.
const before = phone.state.tabs.length;
phone.send({ t: 'open', text: pageURL + '?second', newTab: true });
state = await phone.until((s) => s.tabs.length === before + 1 && s.page?.url.endsWith('?second'));
check('Open in New Tab adds a tab and shows it', !!state, `${phone.state?.tabs.length} tabs`);
const added = phone.state.tabs.find((tab) => tab.active);
phone.send({ t: 'tab', op: 'close', id: added.id });
state = await phone.until((s) => s.tabs.length === before && !s.tabs.some((tab) => tab.id === added.id));
check('a tab closes by its id', !!state, `${phone.state?.tabs.length} tabs`);
if (testTab) {
  phone.send({ t: 'tab', op: 'select', id: testTab.id });
  await phone.until((s) => s.tabs.some((tab) => tab.id === testTab.id && tab.active));
}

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
} else {
  check('Now Playing (needs ffmpeg for the test clip)', false, 'skipped: no ffmpeg');
}

// Close the test's own tab.
if (testTab) {
  phone.send({ t: 'tab', op: 'close', id: testTab.id });
  await phone.until((s) => !s.tabs.some((tab) => tab.id === testTab.id));
}
const tabIDs = (s) => (s?.tabs || []).map((tab) => tab.id).sort().join();
check('the test leaves the tabs as it found them', tabIDs(phone.state) === tabIDs(first),
  `${phone.state?.tabs.length} tabs, ${first.tabs.length} before`);

// A message under the wrong key ends the connection (1008).
phone.ws.onclose = (event) => { phone.closed = event.code; };
phone.sendRaw(phone.seal({ t: 'c' }, new Uint8Array(32).fill(7)));
for (let i = 0; i < 30 && phone.closed === null; i++) await sleep(100);
check('a message under a wrong key closes the socket', phone.closed === 1008, `close ${phone.closed}`);

// Agent access (wb.mjs): the same secret, relaunched with -WBAgentAccess YES.
launch(['-WBAgentAccess', 'YES']);
await sleep(1000);
port = await findPort(tvHost, 20000, token);
check('the TV serves the panel again after the relaunch', !!port, port ? `port ${port}` : 'no answer on 47801-47803');
if (!port) process.exit(1);
const agent = new Phone();
await agent.open();
async function ask(message) {
  const answer = agent.next((m) => m.t === 'ui', 15000);
  agent.send(message);
  return (await answer) || { text: '', error: 'no answer' };
}
let reply = await ask({ t: 'ui' });
check('with agent access, ui describes the screen', /^screen: BrowserViewController/.test(reply.text),
  reply.text.split('\n')[0]);
reply = await ask({ t: 'key', key: 'playpause' });
check('key playpause opens the menu, and its buttons are listed by identifier',
  reply.text.includes('BrowserMenuView') && reply.text.includes('[menu.tabs] button'), reply.error || reply.text.split('\n')[0]);
reply = await ask({ t: 'press', id: 'menu.tabs' });
check('press by identifier opens All Tabs', !!reply.result && reply.text.includes('TabSwitcherView'),
  reply.error || reply.text.split('\n')[0]);
reply = await ask({ t: 'press', label: 'no such button' });
check('press on something not on screen says so', /^nothing on screen/.test(reply.error || ''), reply.error);
reply = await ask({ t: 'key', key: 'menu' });
check('key menu closes the panel', /^screen: BrowserViewController\n/.test(reply.text), reply.text.split('\n')[0]);
agent.close();

// The simulators share the Mac's loopback and the remote has only three ports: a test app left
// running holds one of them for every other simulator.
if (args.sim) {
  try { execFileSync('xcrun', ['simctl', 'terminate', args.sim, bundle], { stdio: 'ignore' }); } catch {}
}
pageServer.close();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length ? 1 : 0);
