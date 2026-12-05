#!/usr/bin/env bun
// The README's screenshots, regenerated with one command (docs/testing.md#readme-screenshots):
//
//   mise run screenshots [-- --sim <tv-udid>] [--phone <iphone-udid> | --no-phone] [--build]
//
// 1. Starts this checkout's test server with one extra port per demo site, so each favourite has an
//    origin and an icon of its own (scripts/test-server.py --also-port, docs/test-pages.md).
// 2. Runs the ReadmeScreenshots UI test class (scripts/ui/only.sh: a fresh install, the
//    native-tests lock) in a pool Apple TV simulator; it saves each screen in Dark and Light.
//    The app and the tests are built again only when the checkout changed since the last build
//    this script made (or with --build).
// 3. Pairs the iPhone simulator's Safari with the app as a phone remote and puts the two screens
//    side by side (the phone remote panel).
// 4. Scales every capture to 1280 x 720 and keeps the smallest WebP or AVIF whose SSIMULACRA2
//    score is at least 85 (compress.mts) as docs/images/readme/<name>-<dark|light>.<webp|avif>,
//    with docs/images/readme/manifest.json listing each file's format, quality, score and bytes.
//
// Simulators come from the pool (DEVLOCK_TOKEN, default "screenshots"), or --sim/--phone name your
// own. Captures and logs go to $WB_WORK_ROOT/screenshots/<checkout folder>.

import { execFileSync, spawn, spawnSync, type ChildProcess } from 'node:child_process';
import { randomBytes, createHash } from 'node:crypto';
import { existsSync, mkdirSync, openSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:net';
import { basename, dirname, join } from 'node:path';
import { compress, scale, toolVersions, minScore, type Choice } from './compress.mts';
import { b64url } from '../remote/channel.mts';
import { bundleID } from '../bundle-id.mts';

const root = join(dirname(new URL(import.meta.url).pathname), '../..');
const work = process.env.WB_WORK_ROOT || join(root, 'build');
const folder = join(work, 'screenshots', basename(root));
const captures = join(folder, 'png');
const derived = join(work, 'DerivedData', basename(root));
const output = join(root, 'docs/images/readme');
const sites = ['sky', 'garden', 'kitchen', 'trails', 'film', 'weather'];

const args = process.argv.slice(2);
const option = (name: string) => {
  const index = args.indexOf(`--${name}`);
  return index >= 0 ? args[index + 1] : undefined;
};
const started = Date.now();
const elapsed = () => `${Math.round((Date.now() - started) / 1000)} s`;
const log = (line: string) => console.log(`[screenshots ${elapsed()}] ${line}`);

function fail(message: string): never {
  console.error(message);
  process.exit(1);
}

// ---- tools ---------------------------------------------------------------------------------------

const missing = ['cwebp', 'dwebp', 'avifenc', 'avifdec', 'ssimulacra2', 'ffmpeg'].filter((tool) => !Bun.which(tool));
if (missing.length) {
  fail(`Missing ${missing.join(', ')}: brew install webp libavif jpeg-xl ffmpeg (docs/testing.md#readme-screenshots).`);
}

// ---- simulators ----------------------------------------------------------------------------------

const token = process.env.DEVLOCK_TOKEN || 'screenshots';
const claimed: string[] = [];

function claim(kind: 'tv' | 'ios'): string {
  const result = spawnSync('bun', [join(root, 'scripts/sim/pool.mts'), 'claim', kind, 'mise run screenshots'], {
    env: { ...process.env, DEVLOCK_TOKEN: token },
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'inherit'],
  });
  const udid = result.stdout.trim().split('\n').at(-1) ?? '';
  if (result.status !== 0 || !/^[0-9A-F-]{36}$/i.test(udid)) fail(`Could not claim a ${kind} simulator.`);
  claimed.push(udid);
  return udid;
}

function releaseAll() {
  for (const udid of claimed.splice(0)) {
    spawnSync('bun', [join(root, 'scripts/sim/pool.mts'), 'release', udid], {
      env: { ...process.env, DEVLOCK_TOKEN: token },
      stdio: 'inherit',
    });
  }
}

// ---- the test server -----------------------------------------------------------------------------

/** A free TCP port at or above `from`, not in `taken`. */
async function freePort(from: number, taken: Set<number>): Promise<number> {
  for (let port = from; port < from + 200; port += 1) {
    if (taken.has(port)) continue;
    const free = await new Promise<boolean>((resolve) => {
      const probe = createServer().once('error', () => resolve(false));
      probe.listen(port, '0.0.0.0', () => probe.close(() => resolve(true)));
    });
    if (free) return port;
  }
  fail(`No free port from ${from}.`);
}

async function startServer(): Promise<{ server: ChildProcess; main: string; demo: string[] }> {
  const taken = new Set<number>();
  const ports: number[] = [];
  for (let i = 0; i <= sites.length; i += 1) {
    const port = await freePort(8500, taken);
    taken.add(port);
    ports.push(port);
  }
  const serverArgs = ['-I', join(root, 'scripts/test-server.py'), '--port', String(ports[0]), '--https-port', '0'];
  for (const port of ports.slice(1)) serverArgs.push('--also-port', String(port));
  const logFile = openSync(join(folder, 'screenshots-test-server.log'), 'w');
  const server = spawn('/usr/bin/python3', serverArgs, { stdio: ['ignore', logFile, logFile] });
  const main = `http://127.0.0.1:${ports[0]}`;
  // The first start renders the test videos, which takes a while.
  for (let i = 0; i < 240; i += 1) {
    try {
      if ((await fetch(`${main}/`)).ok) break;
    } catch {}
    await Bun.sleep(500);
  }
  return { server, main, demo: ports.slice(1).map((port) => `http://127.0.0.1:${port}`) };
}

// ---- the build -----------------------------------------------------------------------------------

/** What the app and the tests are built from: HEAD and the uncommitted changes outside docs/. */
function sourceStamp(): string {
  const git = (...gitArgs: string[]) => execFileSync('git', ['-C', root, ...gitArgs]).toString();
  return createHash('sha256')
    .update(git('rev-parse', 'HEAD'))
    .update(git('diff', 'HEAD', '--', '.', ':(exclude)docs'))
    .update(git('ls-files', '--others', '--exclude-standard', '--', 'Browser', 'BrowserUITests', 'Packages', 'TopShelf'))
    .digest('hex');
}

// ---- the phone remote panel ----------------------------------------------------------------------

/** Pixels per point on the pool's iPhone 17 Pro (1206 x 2622 for 402 x 874). */
const phoneScale = 3;

/** The phone screen's mean colour, [r, g, b], in a 12-point square around `point` (device points). */
function colourAt(phone: string, point: { x: number; y: number }): number[] {
  const file = join(captures, 'phone-ios-probe.png');
  execFileSync('xcrun', ['simctl', 'io', phone, 'screenshot', file], { stdio: 'ignore' });
  const side = 12 * phoneScale;
  const crop = `crop=${side}:${side}:${point.x * phoneScale - side / 2}:${point.y * phoneScale - side / 2}`;
  const pixel = execFileSync('ffmpeg', ['-loglevel', 'error', '-i', file, '-vf', `${crop},scale=1:1:flags=area`,
    '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-']);
  rmSync(file, { force: true });
  return [...pixel.subarray(0, 3)];
}

/** Polls `done` every half second until it holds or `ms` pass; returns whether it held. */
async function waitFor(done: () => boolean, ms: number): Promise<boolean> {
  for (let waited = 0; waited < ms; waited += 500) {
    if (done()) return true;
    await Bun.sleep(500);
  }
  return done();
}

/** Taps `point` on the phone until `done` holds, at most four times; throws when it never does. */
async function tapUntil(phone: string, point: { x: number; y: number }, done: () => boolean, what: string) {
  for (let attempt = 1; attempt <= 4; attempt += 1) {
    spawnSync('axe', ['tap', '-x', String(point.x), '-y', String(point.y), '--tap-style', 'physical', '--udid', phone],
      { stdio: 'ignore' });
    if (await waitFor(done, 2000)) return;
    log(`a tap on ${what} changed nothing (try ${attempt} of 4)`);
  }
  throw new Error(`four taps on ${what} at (${point.x}, ${point.y}) changed nothing`);
}

/** The app in the TV simulator on a demo page, paired with the iPhone simulator's Safari through a
 *  one-time code; returns the two screenshots put side by side, 1280 x 720. */
async function phonePanel(tv: string, phone: string, appearance: string, page: string): Promise<string> {
  const code = randomBytes(32);
  const agentFile = join(folder, 'screenshots-agent.json');
  const container = () =>
    execFileSync('xcrun', ['simctl', 'get_app_container', tv, bundleID, 'data']).toString().trim();
  const log = () => {
    try {
      return readFileSync(join(container(), 'Library/Caches/Diagnostics/wb.log'), 'utf8');
    } catch {
      return '';
    }
  };
  // `wb launch` starts the app with a remote secret of its own and writes the port it listens on.
  // Right after the UI tests the new copy once went to the background a second after it started,
  // and its server stopped (2026-11-16): launch again until the server answers.
  let port = 0;
  for (let attempt = 0; attempt < 3 && !port; attempt += 1) {
    const launched = spawnSync(
      'bun',
      [join(root, 'scripts/remote/wb.mts'), 'launch', '--sim', tv, '--', '-WBPhoneRemoteCode', b64url(code),
        '-WBAppearance', appearance, '-AppleLanguages', '(en)', '-AppleLocale', 'en_US', '-settings.showHints', 'NO',
        '-settings.restoreTabs', 'NO', '-library.seeded', 'YES', '-settings.showSuggestedSites', 'NO',
        '-WBOpenURL', page],
      { env: { ...process.env, WB_AGENT_REMOTE: agentFile }, encoding: 'utf8' },
    );
    if (launched.status !== 0) continue;
    const found = (JSON.parse(readFileSync(agentFile, 'utf8')) as { port: number }).port;
    await Bun.sleep(4000);
    try {
      if ((await fetch(`http://127.0.0.1:${found}/`)).ok) port = found;
    } catch {}
  }
  rmSync(agentFile, { force: true });
  if (!port) throw new Error('the app in the TV simulator did not keep its phone remote server running');
  execFileSync('xcrun', ['simctl', 'bootstatus', phone, '-b'], { stdio: 'ignore' });
  execFileSync('xcrun', ['simctl', 'ui', phone, 'appearance', appearance]);
  execFileSync('xcrun', ['simctl', 'status_bar', phone, 'override', '--time', '9:41', '--batteryState', 'charged',
    '--batteryLevel', '100', '--wifiBars', '3']);
  // A Safari left open from the other appearance would keep its old page in front.
  spawnSync('xcrun', ['simctl', 'terminate', phone, 'com.apple.mobilesafari'], { stdio: 'ignore' });
  const paired = () => (log().match(/Phone paired/g) ?? []).length;
  const before = paired();
  execFileSync('xcrun', ['simctl', 'openurl', phone, `http://127.0.0.1:${port}/#v=2&a=127.0.0.1&w=${port}&s=${b64url(code)}`]);
  // Safari's first load and the enrolment took about 20 s in the simulator.
  for (let waited = 0; waited < 60000 && paired() === before; waited += 1000) await Bun.sleep(1000);
  if (paired() === before) throw new Error('the iPhone did not pair within 60 s');
  // A new pairing shows two things a first-time reader should not meet: the "Name this phone" card
  // and the "Not protected against others on this network" banner. Both are closed here, at points
  // on the pool's iPhone 17 Pro: Safari's page content is not in the accessibility tree axe reads,
  // so `axe tap --label` finds nothing (checked 2026-12-04). axe's default tap (the simulator's
  // tapAt) reaches the panel's buttons only now and then: on 2026-12-04 four of them on "Not now"
  // left the card open, and one touch down and up (`--tap-style physical`) closed it at once, in
  // Dark and Light, and closed the banner too. So the card is awaited, and each close is checked
  // on the screen and tried again; a retry happens only while the control is still there.
  const saveButton = { x: 337, y: 261 };
  const warningIcon = { x: 39, y: 156 };
  // The card's Save button: (84, 169, 255) in Dark, (77, 162, 255) in Light.
  const isBlue = ([r, , b]: number[]) => b > 180 && r < 120;
  // The icon on the banner's tint averages to (109, 101, 63) in Dark and (191, 172, 128) in Light;
  // the panel's own surfaces are grey or bluish.
  const isYellow = ([r, g, b]: number[]) => r - b > 30 && g - b > 25;
  if (!(await waitFor(() => isBlue(colourAt(phone, saveButton)), 20000))) {
    throw new Error('the panel did not show its "Name this phone" card within 20 s');
  }
  await tapUntil(phone, { x: 341, y: 217 }, () => !isBlue(colourAt(phone, saveButton)), '"Not now"');
  if (isYellow(colourAt(phone, warningIcon))) {
    await tapUntil(phone, { x: 363, y: 156 }, () => !isYellow(colourAt(phone, warningIcon)), "the banner's close");
  }
  await Bun.sleep(1500);
  const tvShot = join(captures, `phone-tv-${appearance}.png`);
  const phoneShot = join(captures, `phone-ios-${appearance}.png`);
  execFileSync('xcrun', ['simctl', 'io', tv, 'screenshot', tvShot], { stdio: 'ignore' });
  execFileSync('xcrun', ['simctl', 'io', phone, 'screenshot', '--mask=alpha', phoneShot], { stdio: 'ignore' });
  const combined = join(captures, `phone-remote-${appearance}.png`);
  const background = appearance === 'dark' ? '0x101010' : '0xf2f2f7';
  // The TV at 856 x 482 on the left, the phone 660 pixels tall on the right, 40-pixel margins.
  execFileSync('ffmpeg', [
    '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', `color=c=${background}:s=1280x720`, '-i', tvShot, '-i', phoneShot,
    '-filter_complex',
    '[1:v]scale=856:-2:flags=lanczos[tv];[2:v]scale=-2:660:flags=lanczos[ph];'
      + '[0:v][tv]overlay=40:(H-h)/2[a];[a][ph]overlay=W-w-40:(H-h)/2,format=rgb24',
    '-frames:v', '1', combined,
  ]);
  return combined;
}

// ---- main ----------------------------------------------------------------------------------------

mkdirSync(captures, { recursive: true });
for (const file of readdirSync(captures)) rmSync(join(captures, file), { force: true });
let server: ChildProcess | undefined;
const cleanup = () => {
  server?.kill();
  releaseAll();
};
process.on('SIGINT', () => {
  cleanup();
  process.exit(130);
});

try {
  const tv = option('sim') ?? claim('tv');
  log(`Apple TV simulator ${tv}`);
  const pages = await startServer();
  server = pages.server;
  log(`test server ${pages.main}, demo sites on ${pages.demo.map((d) => d.split(':').at(-1)).join(', ')}`);

  const stampFile = join(derived, 'screenshots-source.txt');
  const stamp = sourceStamp();
  const fresh = !args.includes('--build') && existsSync(stampFile) && readFileSync(stampFile, 'utf8') === stamp;
  log(fresh ? 'the app and the tests are fresh: no build' : 'building the app and the tests');
  const uiLog = openSync(join(folder, 'screenshots-ui.log'), 'w');
  const ui = spawnSync(
    join(root, 'scripts/ui/only.sh'),
    ['--sim', tv, ...(fresh ? [] : ['--build']), 'ReadmeScreenshots'],
    {
      stdio: ['ignore', uiLog, uiLog],
      env: {
        ...process.env,
        WB_WORK_ROOT: work,
        DEVLOCK_TOKEN: token,
        TEST_RUNNER_WB_SERVER: pages.main,
        TEST_RUNNER_WB_DEMO: pages.demo.join(' '),
        TEST_RUNNER_WB_SHOTS: captures,
      },
    },
  );
  if (!fresh && existsSync(join(derived, 'Build/Products/Debug-appletvsimulator/BrowserUITests-Runner.app'))) {
    writeFileSync(stampFile, stamp);
  }
  log(`UI tests ${ui.status === 0 ? 'passed' : 'FAILED (log: ' + join(folder, 'screenshots-ui.log') + ')'}`);

  if (!args.includes('--no-phone')) {
    const phone = option('phone') ?? claim('ios');
    try {
      for (const appearance of ['dark', 'light']) {
        await phonePanel(tv, phone, appearance, `${pages.demo[0]}/demo/home?site=sky`);
      }
      log('phone remote panel captured');
    } catch (error) {
      log(`phone remote panel FAILED: ${error}`);
      process.exitCode = 1;
    } finally {
      spawnSync('xcrun', ['simctl', 'ui', phone, 'appearance', 'light'], { stdio: 'ignore' });
      spawnSync('xcrun', ['simctl', 'status_bar', phone, 'clear'], { stdio: 'ignore' });
    }
  }

  // Compress what was captured; the phone's raw screens were only parts of its picture.
  const names = readdirSync(captures)
    .filter((file) => file.endsWith('.png') && !/^phone-(tv|ios)-/.test(file))
    .sort();
  mkdirSync(output, { recursive: true });
  const scratch = join(folder, 'encode');
  mkdirSync(scratch, { recursive: true });
  const images: Array<Choice & { file: string }> = [];
  for (const name of names) {
    const reference = join(scratch, name);
    scale(join(captures, name), reference);
    const { choice, data } = compress(reference, scratch);
    const file = name.replace(/\.png$/, `.${choice.format}`);
    for (const old of readdirSync(output)) {
      if (old.replace(/\.(webp|avif)$/, '.png') === name) rmSync(join(output, old));
    }
    writeFileSync(join(output, file), data);
    images.push({ file, ...choice });
    rmSync(reference);
    log(`${file}: ${choice.format} q${choice.quality}, SSIMULACRA2 ${choice.score.toFixed(1)}, ${choice.bytes} bytes`);
  }
  const total = images.reduce((sum, image) => sum + image.bytes, 0);
  const manifest = {
    about: `1280 x 720; the smallest WebP or AVIF with SSIMULACRA2 >= ${minScore} against the scaled capture (mise run screenshots)`,
    tools: toolVersions(),
    totalBytes: total,
    images: images.map(({ file, format, quality, score, bytes }) => ({
      file,
      format,
      quality,
      score: Math.round(score * 100) / 100,
      bytes,
    })),
  };
  writeFileSync(join(output, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
  log(`${images.length} images, ${total} bytes, in ${output}`);
  const failed = images.filter((image) => image.score < minScore).map((image) => image.file);
  if (failed.length) log(`under ${minScore} at every quality tried: ${failed.join(', ')}`);
  if (ui.status !== 0 || failed.length) process.exitCode = 1;
} finally {
  cleanup();
}
