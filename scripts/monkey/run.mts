#!/usr/bin/env bun
// The monkey test (docs/testing.md#monkey-test): random Siri Remote input from
// BrowserUITests/Monkey and random phone-remote commands from here, at the same time, against the
// app in a simulator, for a set time. Fails on a crash, a hang or a storm of web content process
// ends. Simulator only; never the Apple TV.
//
//   mise run monkey -- --sim <udid> --derived-data <dir> [options]
//
//   --seconds N       how long (default 600)
//   --seed N          the seed for both sides (default random; printed, and in summary.json)
//   --steps N         stop the presses after N inputs (replay up to a failure)
//   --port N          the test server's port (default 8200; started here when nothing answers)
//   --hang N          seconds without an answer that count as a hang (default 20)
//   --storm N         this many "Web content process ended" lines within 60 s fail the run (default 5)
//   --no-phone        remote presses only
//   --mtc-crash       Main Thread Checker crashes the app instead of logging
//   --swift-warn      Swift's executor checks log instead of crashing (to list them all)
//   --out DIR         where the logs go (default build/monkey/<time>)
//
// The app is launched here, not by the test, so its stderr (Thread and Address Sanitizer,
// Main Thread Checker and Swift runtime reports) lands in <out>/app.err; the test attaches to
// it. Build first with `xcodebuild build-for-testing ... -derivedDataPath <dir>`, with
// `-enableThreadSanitizer YES` or `-enableAddressSanitizer YES` for a sanitizer run
// (scripts/sanitizers.sh does both). Runs on the Bun in mise.toml.

import { execFileSync, spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { createWriteStream, existsSync, mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { b64url, Channel, findPort, pairingKeys, sleep, usePortBase, type Message, type State } from '../remote/channel.mts';
import { simulatorPortBase } from '../sim/ports.mts';
import { bundleID } from '../bundle-id.mts';
import { testLaunchArgs } from '../test-launch.mts';

const repo = join(dirname(fileURLToPath(import.meta.url)), '../..');
const bundle = bundleID;
const argv = process.argv.slice(2);
const opt = (name: string, fallback?: string | number | boolean): string | number | boolean | undefined => {
  const i = argv.indexOf(`--${name}`);
  if (i < 0) return fallback;
  const value = argv[i + 1];
  return value === undefined || value.startsWith('--') ? true : value;
};
const simArg = opt('sim');
const derivedArg = opt('derived-data');
if (typeof simArg !== 'string' || typeof derivedArg !== 'string') {
  console.error('usage: run.mts --sim <udid> --derived-data <dir> [--seconds N] [--seed N] [--steps N] [--port N] '
    + '[--hang N] [--storm N] [--no-phone] [--mtc-crash] [--swift-warn] [--out DIR]');
  process.exit(2);
}
const sim: string = simArg;
const derived: string = derivedArg;
const seconds = Number(opt('seconds', 600));
const seed = Number(opt('seed', 1 + Math.floor(Math.random() * 999999)));
const maxSteps = opt('steps') === undefined ? Infinity : Number(opt('steps'));
const port = Number(opt('port', 8200));
const hang = Number(opt('hang', 20));
const stormLimit = Number(opt('storm', 5));
const usePhone = !opt('no-phone', false);
const mtcCrash = !!opt('mtc-crash', false);
const swiftWarn = !!opt('swift-warn', false);
const out = String(opt('out', join(repo, 'build/monkey', new Date().toISOString().replace(/[:.]/g, '-'))));
mkdirSync(out, { recursive: true });
const server = `http://127.0.0.1:${port}`;
const started = Date.now();
const findings: { kind: string; detail: string; at: number }[] = [];
const finding = (kind: string, detail: string) => {
  findings.push({ kind, detail, at: Math.round((Date.now() - started) / 1000) });
  console.log(`FINDING ${kind}: ${detail}`);
};
console.log(`monkey: seed ${seed}, ${seconds} s, logs in ${out}`);

// ---- The test server -------------------------------------------------------------------------

let serverProcess = null;
async function serverUp() {
  try { return (await fetch(`${server}/find`, { signal: AbortSignal.timeout(2000) })).ok; } catch { return false; }
}
if (!(await serverUp())) {
  serverProcess = spawn('/usr/bin/python3', [join(repo, 'scripts/test-server.py'), '--port', String(port)],
    { stdio: ['ignore', createWriteStream(join(out, 'server.log')), createWriteStream(join(out, 'server.log'))] });
  for (let i = 0; i < 240 && !(await serverUp()); i++) await sleep(500);
  if (!(await serverUp())) { console.error(`The test server did not start on ${port}.`); process.exit(2); }
}

// ---- Crash reports and the diagnostics log ---------------------------------------------------

const reports = join(homedir(), 'Library/Logs/DiagnosticReports');
const seenReports = new Set(existsSync(reports) ? readdirSync(reports) : []);
/** New .ips files from this simulator: the app's own (a crash) and WebKit's processes. */
function newReports() {
  const found: { name: string; app: boolean; text: string }[] = [];
  for (const name of existsSync(reports) ? readdirSync(reports) : []) {
    if (seenReports.has(name) || !name.endsWith('.ips')) continue;
    seenReports.add(name);
    const text = readFileSync(join(reports, name), 'utf8');
    if (!text.includes(sim)) continue;
    found.push({ name, app: name.startsWith('Browser-'), text });
  }
  return found;
}
/** The crashed thread's frames from an .ips report, one line each. */
function crashStack(text: string): string {
  try {
    const body = JSON.parse(text.slice(text.indexOf('\n') + 1));
    const thread = body.threads.find((t: { triggered?: boolean }) => t.triggered) || body.threads[0];
    const lines = [`${body.exception?.type} ${body.exception?.signal ?? ''} ${body.termination?.indicator ?? ''}`];
    for (const f of thread.frames.slice(0, 25)) {
      const image = body.usedImages[f.imageIndex]?.name ?? '?';
      lines.push(`  ${image} ${f.symbol ?? '?'}${f.sourceFile ? ` ${f.sourceFile}:${f.sourceLine}` : ''}`);
    }
    return lines.join('\n');
  } catch {
    return '(unreadable report)';
  }
}

const container = execFileSync('xcrun', ['simctl', 'get_app_container', sim, bundle, 'data']).toString().trim();
const diagnosticsLog = join(container, 'Library/Caches/Diagnostics/wb.log');
let logOffset = existsSync(diagnosticsLog) ? statSync(diagnosticsLog).size : 0;
const processEnds: number[] = [];
let processEndCount = 0;
/** New diagnostics lines: counts web content process ends and fails on a storm. */
function readDiagnostics() {
  if (!existsSync(diagnosticsLog)) return;
  const size = statSync(diagnosticsLog).size;
  if (size < logOffset) logOffset = 0; // trimmed or cleared from Settings
  if (size === logOffset) return;
  const text = readFileSync(diagnosticsLog).subarray(logOffset, size).toString('utf8');
  logOffset = size;
  for (const line of text.split('\n')) {
    if (!line.includes('Web content process ended')) continue;
    processEndCount++;
    const now = Date.now();
    processEnds.push(now);
    while (processEnds.length && now - processEnds[0] > 60000) processEnds.shift();
    if (processEnds.length >= stormLimit) {
      finding('storm', `${processEnds.length} web content process ends within 60 s; last: ${line.trim()}`);
      processEnds.length = 0;
    }
  }
}

// ---- Launch ----------------------------------------------------------------------------------

const secret = new Uint8Array(randomBytes(32));
const { key, token } = pairingKeys(secret);
const appEnv = {
  // Report every race, not only the first.
  TSAN_OPTIONS: 'halt_on_error=0:second_deadlock_stack=1',
  ASAN_OPTIONS: 'halt_on_error=1:detect_stack_use_after_return=1',
  // Main Thread Checker from the simulator's runtime; not passed on to child processes.
  DYLD_INSERT_LIBRARIES: '/usr/lib/libMainThreadChecker.dylib',
  MTC_RESET_INSERT_LIBRARIES: '1',
  MTC_CRASH_ON_REPORT: mtcCrash ? '1' : '0',
  // Swift's executor checks (swift/stdlib/public/runtime/EnvironmentVariables.def and
  // Concurrency/Actor.cpp): Swift 6.2's isolation check, which crashes on a wrong executor as the
  // app does on the TV; with --swift-warn, the legacy check that only prints a warning (level 1).
  SWIFT_IS_CURRENT_EXECUTOR_LEGACY_MODE_OVERRIDE: swiftWarn ? 'legacy' : 'isIsolatingCurrentContext',
  SWIFT_UNEXPECTED_EXECUTOR_LOG_LEVEL: swiftWarn ? '1' : '2',
  // A checked error instead of undefined behaviour when an unchecked continuation resumes twice.
  SWIFT_DEBUG_VALIDATE_UNCHECKED_CONTINUATIONS: '1',
};
const launchArgs = [
  ...testLaunchArgs, '-settings.showHints', 'NO', '-settings.restoreTabs', 'NO',
  '-WBLocalOnly', 'YES', '-WBOpenURL', `${server}/find`,
  '-WBPhoneRemoteSecret', b64url(secret), '-WBAgentAccess', 'YES',
  // The simulator's own phone-remote ports (scripts/sim/ports.mts), which the phone below looks on.
  '-WBRemotePortBase', String(simulatorPortBase(sim)),
];
usePortBase(simulatorPortBase(sim));
try { execFileSync('xcrun', ['simctl', 'terminate', sim, bundle], { stdio: 'ignore' }); } catch {}
execFileSync('xcrun', ['simctl', 'launch', `--stdout=${join(out, 'app.out')}`, `--stderr=${join(out, 'app.err')}`,
  sim, bundle, ...launchArgs], {
  stdio: 'ignore',
  env: { ...process.env, ...Object.fromEntries(Object.entries(appEnv).map(([k, v]) => [`SIMCTL_CHILD_${k}`, v])) },
});
const appPid = () => {
  try {
    const list = execFileSync('xcrun', ['simctl', 'spawn', sim, 'launchctl', 'list']).toString();
    const line = list.split('\n').find((l) => l.includes(`UIKitApplication:${bundle}[`));
    const pid = line ? Number(line.split('\t')[0]) : NaN;
    return Number.isInteger(pid) ? pid : null;
  } catch {
    return null;
  }
};
await sleep(2000);
const firstPid = appPid();
if (!firstPid) { console.error('The app did not start.'); process.exit(1); }
// Simulator apps are Mac processes: their loaded libraries show which checks are really on.
let loaded = '';
try { loaded = execFileSync('lsof', ['-p', String(firstPid)]).toString(); } catch {}
const checksLoaded = {
  mainThreadChecker: loaded.includes('libMainThreadChecker'),
  threadSanitizer: loaded.includes('libclang_rt.tsan'),
  addressSanitizer: loaded.includes('libclang_rt.asan'),
  undefinedBehaviorSanitizer: loaded.includes('libclang_rt.ubsan'),
};
console.log(`checks loaded: ${JSON.stringify(checksLoaded)}`);

// ---- The phone -------------------------------------------------------------------------------

/** mulberry32 on the seed, so the phone side replays too (it interleaves with the presses by
 * time, so the two together replay closely, not exactly). */
function generator(s: number): (n: number) => number {
  let a = (s ^ 0x5eed5eed) >>> 0;
  return (n: number) => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return (((t ^ (t >>> 14)) >>> 0) % n);
  };
}
const pages = ['/find', '/video', '/frame-video', '/blob-video', '/video?autoplay=1', '/audio?autoplay=1', '/heavy',
  '/popups', '/popups?hijack=1', '/dialogs', '/dialogs?kind=prompt', '/forms', '/forms?focus=B', '/signin', '/drag',
  '/dblclick', '/frames', '/late-button', '/storage', '/userscripts', '/extension', '/article', '/narrow',
  '/next?to=/find', '/cookie-banner', '/tracking-links', '/multi-video', '/lazy-video', '/fullscreen', '/stream',
  '/hls/', '/codecs', '/userscripts/sample.user.js', '/extension/sample.crx'];
/** This Site's choices the phone can set (RemoteCommand.SiteSetting); null is Default. */
const siteChoices: [string, string | null][] = [['requestAs', 'iPhone'], ['requestAs', null], ['dark', 'on'], ['dark', null], ['pointer', 'scroll'],
  ['pointer', null], ['autoplay', 'block'], ['autoplay', null], ['popups', 'allow'], ['popups', null],
  ['javaScript', 'off'], ['javaScript', null], ['blocking', 'off'], ['blocking', 'on'], ['cookieBanners', 'off'],
  ['cookieBanners', 'on'], ['trackingParameters', 'off'], ['trackingParameters', 'on']];
const recent: string[] = [];
let phoneSent = 0;
let phoneReconnects = 0;
let phone: Phone | null = null;
let ids: string[] = [];
let lastAnswer = Date.now();
let stopPhone = false;

class Phone extends Channel {
  state?: State;

  receive(message: Message) {
    if (message.t === 'state') this.state = message as State;
    if (message.t === 'ui') {
      lastAnswer = Date.now();
      ids = [...(message.text || '').matchAll(/\[([A-Za-z0-9_.]+)\]/g)].map((m) => m[1]);
    }
  }
}

async function connect(): Promise<Phone | null> {
  const found = await findPort('127.0.0.1', 8000, token);
  if (!found) return null;
  const channel = new Phone({ host: '127.0.0.1', port: found, key, token });
  try { await channel.open(); } catch { return null; }
  channel.ws.addEventListener('close', () => { if (phone === channel) phone = null; });
  return channel;
}

function phoneCommand(next: (n: number) => number): Record<string, unknown> {
  const tabs = phone?.state?.tabs || [];
  const pick = <T,>(list: T[]): T | null => (list.length ? list[next(list.length)]! : null);
  const roll = next(100);
  const page = pages[next(pages.length)];
  const a = next(1000) - 500;
  const b = next(1000) - 500;
  const index = next(64);
  if (roll < 25) return { t: 'm', dx: a * 0.6, dy: b * 0.6 };
  if (roll < 35) return { t: 's', dx: 0, dy: b };
  if (roll < 47) return { t: 'c' };
  if (roll < 50) return { t: 'd' };
  if (roll < 58) return { t: 'open', text: server + page, newTab: a > 200 };
  if (roll < 61) return { t: 'type', text: server + page, submit: b > 0 };
  if (roll < 63) return { t: 'tab', op: 'new' };
  if (roll < 67) { const tab = pick(tabs); return tab ? { t: 'tab', op: 'select', id: tab.id } : { t: 'k' }; }
  if (roll < 70) { const tab = pick(tabs); return tab && tabs.length > 1 ? { t: 'tab', op: 'close', id: tab.id } : { t: 'k' }; }
  if (roll < 73) return { t: 'media', op: 'toggle' };
  if (roll < 75) return { t: 'media', op: 'skip', by: a / 25 };
  if (roll < 76) return { t: 'media', op: 'seek', to: Math.abs(b) / 20 };
  if (roll < 77) { const fav = pick(phone?.state?.favorites || []); return fav ? { t: 'fav', id: fav.id } : { t: 'k' }; }
  // The phone's own buttons, Page tab and screen list (docs/remote.md).
  if (roll < 80) return { t: 'btn', b: ['back', 'menu', 'home', 'select', 'history', 'menuhold'][index % 6] };
  if (roll < 82) return { t: 'zoom', op: ['out', 'in', 'reset'][index % 3] };
  if (roll < 84) {
    const [key, value] = siteChoices[index % siteChoices.length];
    return { t: 'site', key, value };
  }
  if (roll < 85) return { t: 'site', op: ['fit', 'clear', 'reset'][index % 3] };
  if (roll < 89) {
    const screen = phone?.state?.screen;
    const count = (screen?.sections || []).reduce((sum, section) => sum + section.controls.length, 0);
    return screen && count ? { t: 'ctl', id: screen.id, i: index % count } : { t: 'k' };
  }
  if (roll < 96) return ids.length ? { t: 'press', id: ids[index % ids.length] } : { t: 'ui' };
  return { t: 'key', key: a > 0 ? 'playpause' : 'menu' };
}

async function phoneLoop(until: number) {
  const next = generator(seed);
  let lastUi = 0;
  let asked = 0;
  while (Date.now() < until && !stopPhone) {
    if (!phone) {
      phone = await connect();
      if (!phone) { await sleep(1000); continue; }
      phoneReconnects++;
      lastAnswer = Date.now();
      asked = 0;
    }
    // A `ui` every 2 s is the heartbeat: the app answers it on its main thread.
    if (Date.now() - lastUi > 2000) {
      if (asked > lastAnswer && Date.now() - asked > hang * 1000 && appPid()) {
        finding('hang', `no answer to ui for ${Math.round((Date.now() - asked) / 1000)} s while the app runs`);
        asked = 0;
      }
      phone.send({ t: 'ui' });
      if (!asked || asked < lastAnswer) asked = Date.now();
      lastUi = Date.now();
    }
    const command = phoneCommand(next);
    const pause = 150 + next(450);
    phoneSent++;
    const line = `${phoneSent} +${Math.round((Date.now() - started) / 1000)}s ${JSON.stringify(command)}`;
    recent.push(line);
    if (recent.length > 50) recent.shift();
    phoneLog.write(line + '\n');
    try { phone.send(command); } catch { phone = null; }
    await sleep(pause);
  }
}
const phoneLog = createWriteStream(join(out, 'phone.log'));

// ---- The remote presses (XCUITest) -----------------------------------------------------------

const xctestrun = readdirSync(join(derived, 'Build/Products')).filter((n) => n.endsWith('.xctestrun'))
  .map((n) => join(derived, 'Build/Products', n)).sort((x, y) => statSync(y).mtimeMs - statSync(x).mtimeMs)[0];
if (!xctestrun) { console.error(`No .xctestrun in ${derived}/Build/Products: build-for-testing first.`); process.exit(2); }
const testLog = createWriteStream(join(out, 'xcodebuild.log'));
let testText = '';
let pidChecked = false;
let harnessRestarts = 0;
/** One test run from step `first` for `remaining` seconds; resolves with its exit status and output. */
function runTest(first: number, remaining: number, round: number): Promise<{ status: number | null; text: string }> {
  const test = spawn('xcrun', ['xcodebuild', 'test-without-building', '-xctestrun', xctestrun,
    '-destination', `id=${sim}`, '-only-testing:BrowserUITests/Monkey/testMonkey',
    '-resultBundlePath', join(out, `result-${round}.xcresult`)], {
    env: {
      ...process.env, TEST_RUNNER_WB_MONKEY_SECONDS: String(remaining), TEST_RUNNER_WB_MONKEY_SEED: String(seed),
      TEST_RUNNER_WB_MONKEY_FIRST: String(first), TEST_RUNNER_WB_MONKEY_HANG: String(hang),
      TEST_RUNNER_WB_MONKEY_ATTACH: '1', TEST_RUNNER_WB_SERVER: server,
      ...(Number.isFinite(maxSteps) ? { TEST_RUNNER_WB_MONKEY_STEPS: String(maxSteps) } : {}),
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let text = '';
  for (const stream of [test.stdout, test.stderr]) {
    stream.on('data', (chunk) => {
      testLog.write(chunk);
      text += chunk;
      testText += chunk;
      // The test attaches to the app launched above; a relaunch would drop the checks' environment.
      if (!pidChecked && testText.includes('WB-MONKEY-SEED')) {
        pidChecked = true;
        const pid = appPid();
        if (pid !== firstPid) finding('setup', `the test run relaunched the app (pid ${firstPid} -> ${pid})`);
      }
    });
  }
  return new Promise((resolve) => test.on('exit', (status) => resolve({ status, text })));
}
/** Runs the test until the time is up. XCUITest ends a test method when an element it acts on
 * is gone (a phone command closed the screen first); that is the harness, not the app, so the
 * test starts again at the next step. An unexpected failure ends the run. */
async function runTests() {
  let first = 1;
  for (let round = 1; ; round++) {
    const remaining = seconds - (Date.now() - started) / 1000;
    if (remaining < 5 || crashed) return 0;
    const { status, text } = await runTest(first, Math.round(remaining), round);
    const failures = [...text.matchAll(/error: -\[BrowserUITests\.Monkey testMonkey\] : (.*)$/gm)].map((m) => m[1]);
    const unexpected = failures.filter((line) => !/expected failure/i.test(line)
      && !/No matches found|Neither element nor any descendant has keyboard focus|Failed to synthesize event/.test(line));
    for (const line of unexpected) finding('test', line);
    if (text.includes('WB-MONKEY-DONE') || unexpected.length) return status;
    if (!appPid()) return status;
    const last = Math.max(first - 1, ...[...text.matchAll(/^WB-MONKEY (\d+) /gm)].map((m) => Number(m[1])));
    if (Number.isFinite(maxSteps) && last >= maxSteps) return status;
    harnessRestarts++;
    console.log(`harness: the test stopped at step ${last} (${failures.at(-1) || `exit ${status}`}); going on`);
    first = last + 1;
  }
}


// ---- Watch -----------------------------------------------------------------------------------

let crashed = false;
const watcher = (async () => {
  while (!crashed) {
    readDiagnostics();
    for (const report of newReports()) {
      if (report.app) {
        crashed = true;
        finding('crash', `${report.name}\n${crashStack(report.text)}`);
      } else {
        finding('process-crash', `${report.name} (${report.name.split('-')[0]})`);
      }
    }
    await sleep(2000);
  }
})();
const phoneDone = usePhone ? phoneLoop(started + seconds * 1000 + 30000) : Promise.resolve();
const status = await runTests();
const endedAt = Date.now();
await sleep(3000); // a crash report lands a moment after the process ends
readDiagnostics();
for (const report of newReports()) {
  if (report.app) finding('crash', `${report.name}\n${crashStack(report.text)}`);
  else finding('process-crash', report.name);
}
crashed = true;
await watcher;
// Stop the phone side with the presses.
stopPhone = true;
await phoneDone;
// The phone loop assigns `phone` in callbacks, which the checker does not follow.
(phone as Phone | null)?.close();
try { execFileSync('xcrun', ['simctl', 'terminate', sim, bundle], { stdio: 'ignore' }); } catch {}
serverProcess?.kill();

// ---- Summary ---------------------------------------------------------------------------------

const steps = [...testText.matchAll(/^WB-MONKEY (\d+) /gm)].map((m) => Number(m[1]));
const backgrounds = [...testText.matchAll(/^WB-MONKEY \d+ background/gm)].length;
if (status !== 0 && !findings.some((f) => f.kind === 'test')) finding('test', `xcodebuild exited ${status}; see xcodebuild.log`);
const err = existsSync(join(out, 'app.err')) ? readFileSync(join(out, 'app.err'), 'utf8') : '';
/** Each report's first frame in the app's own code, so repeats of one race count once. */
const sites = (pattern: RegExp) => {
  const found = new Map<string, number>();
  for (const block of err.split(pattern).slice(1)) {
    const frame = block.split('\n').find((l) => /Browser|BrowserCore|BrowserBlocking|BrowserRemote/.test(l)
      && /\.swift:\d+/.test(l)) || block.split('\n').find((l) => /#\d/.test(l)) || block.split('\n')[0];
    const site = frame.trim().replace(/^#\d+\s+0x[0-9a-f]+\s+/, '');
    found.set(site, (found.get(site) || 0) + 1);
  }
  return Object.fromEntries(found);
};
const summary = {
  seed, seconds, ranSeconds: Math.round((endedAt - started) / 1000), xctestrun, checksLoaded,
  presses: steps.length ? Math.max(...steps) : 0, backgrounds, harnessRestarts,
  phoneCommands: phoneSent,
  phoneConnections: phoneReconnects, webContentProcessEnds: processEndCount,
  threadSanitizer: sites(/WARNING: ThreadSanitizer: /), addressSanitizer: sites(/ERROR: AddressSanitizer: /),
  mainThreadChecker: sites(/Main Thread Checker: /), swiftExecutor: sites(/data race detected|Incorrect actor executor/),
  findings,
};
writeFileSync(join(out, 'summary.json'), JSON.stringify(summary, null, 2) + '\n');
writeFileSync(join(out, 'phone-last.log'), recent.join('\n') + '\n');
console.log(JSON.stringify({ ...summary, findings: findings.map((f) => `${f.kind} @${f.at}s`) }, null, 2));
const failed = findings.some((f) => f.kind !== 'process-crash');
if (failed) {
  console.log('Last presses:');
  for (const line of testText.split('\n').filter((l) => l.startsWith('WB-MONKEY ')).slice(-50)) console.log(`  ${line}`);
  console.log(`Last phone commands: ${join(out, 'phone-last.log')}`);
  console.log(`Replay: mise run monkey -- --sim ${sim} --derived-data ${derived} --seed ${seed} `
    + `--seconds ${seconds}${steps.length ? ` --steps ${Math.max(...steps)}` : ''}`);
}
process.exit(failed ? 1 : 0);
