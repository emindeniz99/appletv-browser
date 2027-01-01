#!/usr/bin/env bun
// Measures the memory of a page drawn at 2, 1.5 and 1 pixels a point (docs/research/2027-01-01-fewer-pixels.md).
// The app must be built with trial.diff, whose `-WBMemoryProbe` scrolls the page and writes what it was drawn
// with. Where the footprints come from:
//   a simulator   WebKit's own account, ten times a second.
//   the TV        WebKit says nothing there, so Instruments' Activity Monitor looks at every process, over and
//                 over from the launch to the path's end (footprints.py). Each recording lost the TV after one
//                 or two samples, so a run has about ten moments of the path, and their highest is its peak.
//   REPORT=1      on the TV: no recording. When the path is over, a second tab opens the server's /grow, whose
//                 process takes memory until tvOS ends it, and the report that tvOS writes of that holds the most
//                 each process ever held (ending.py). A check of the recordings only: tvOS writes few of them.
//   CHECKS=1      on the TV: no memory, but what else a page drawn at 1 changes, against the same at 2: pictures
//                 of each address, where a click lands (the repository's test server on TEST_PORT, 8200),
//                 and a page whose scale changes while it is open.
//
//   WB_ATV_UDID=<udid> WB_ATV_IP=<tv-ip> bun measure.mts <results folder> <rounds> <address>...
//   WB_SIM=<udid> bun measure.mts <results folder> <rounds> <address>...
//
// An address may hold {host}, which becomes this Mac's. SCALES="2 1" measures those only; FLAGS adds launch
// arguments. Each round opens every page at every scale once, in an order drawn from the round's number. One
// file per run, which the next start keeps. On the TV: only while nobody uses it (the appletv lock is the
// caller's), silent, in a profile of its own, and put back at the end as tv-check.mts does.

import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { bundleID } from '../../../scripts/bundle-id.mts';
import { leftovers, plan } from '../../../scripts/device/tv-check-logic.mts';
import { addressToward, run, TV } from '../../../scripts/device/tv-link.mts';
import { sleep } from '../../../scripts/remote/channel.mts';
import { relaunch } from '../../../scripts/sim/relaunch.mts';

const OWN = 'fe3e4100';
const [folder, rounds, ...pages] = process.argv.slice(2);
if (!folder || !rounds || pages.length === 0) throw new Error('usage: measure.mts <results folder> <rounds> <address>...');
const { WB_SIM: sim, WB_ATV_UDID: udid = '', WB_ATV_IP: host = '' } = process.env;
const scales = (process.env.SCALES ?? '2 1.5 1').split(' ').map(Number);
const flags = (process.env.FLAGS ?? '').split(' ').filter(Boolean);
mkdirSync(folder, { recursive: true });

const tv = new TV(udid, host);
const args = (page: string, scale: number) => ['-settings.restoreTabs', 'NO', '-WBTestPrivate', 'YES', '-WBMemoryProbe', 'YES',
  '-WBDeviceScale', String(scale), '-WBOpenURL', page, ...flags];
const FILE = 'Library/Caches/page-memory.tsv';

/** Awake, from sleep or from the screen saver that comes up between two runs, which `wake` does not end. */
async function rouse(on: TV): Promise<void> {
  for (let tries = 0; tries < 4; tries++) {
    const state = await on.attention().catch(() => 'no answer');
    if (state === 'Awake') return;
    if (state !== 'no answer') await (state === 'Asleep' ? on.wake() : on.remote('key:menu')).catch(() => {});
    await sleep(3000);
  }
}

async function launch(page: string, scale: number): Promise<void> {
  if (!sim) await rouse(tv);
  if (sim) relaunch(sim, bundleID, ['-WBMuteMedia', 'YES', '-WBProfile', OWN, ...args(page, scale)]);
  else await tv.launch(OWN, args(page, scale), { agent: false });
}

const here = dirname(new URL(import.meta.url).pathname);
const PATH_MS = 62_000;

/** Every process's footprint at as many moments of the path as Instruments gets to. */
async function record(): Promise<string> {
  const traces: string[] = [];
  // Asking the TV something every second keeps the Mac's connection to it up.
  let over = false;
  const asking = (async () => { while (!over) { await tv.copies().catch(() => []); await sleep(1000); } })();
  try {
    for (const end = Date.now() + PATH_MS; Date.now() < end; ) {
      const trace = join(folder!, `.look${traces.length}.trace`);
      rmSync(trace, { recursive: true, force: true });
      traces.push(trace);
      await run('xcrun', ['xctrace', 'record', '--template', 'Activity Monitor', '--device', udid, '--all-processes', '--time-limit', '3s',
        '--no-prompt', '--output', trace], 60_000).catch(() => '');
    }
  } finally {
    over = true;
    await asking;
  }
  let lines = '';
  for (const trace of traces) {
    lines += await run('python3', [join(here, 'footprints.py'), trace], 60_000).catch(() => '');
    rmSync(trace, { recursive: true, force: true });
  }
  // A hole in the looks may hide the peak.
  const at = lines.split('\n').filter(Boolean).map((line) => Number(line.split('\t')[1]));
  return at.length > 5 && at.every((time, i) => i === 0 || time - at[i - 1]! < 15) ? lines : '';
}

async function reports(): Promise<string[]> {
  const list = await run('xcrun', ['devicectl', 'device', 'info', 'files', '--device', udid, '--domain-type', 'systemCrashLogs']);
  return [...list.matchAll(/(?:Retired\/)?JetsamEvent[\w.-]*\.ips/g)].map((match) => match[0]);
}

/** Ends a page for memory in a second tab and returns what tvOS's report says of the first. */
async function ending(): Promise<string> {
  const before = await reports();
  const grow = `appletvbrowser://open?url=${encodeURIComponent(`http://${mac}:${process.env.PORT ?? 8391}/grow`)}`;
  await run('xcrun', ['devicectl', 'device', 'process', 'launch', '--device', udid, '--payload-url', grow, bundleID]);
  for (const end = Date.now() + 90_000; Date.now() < end; ) {
    await sleep(4000);
    const made = (await reports()).find((file) => !before.includes(file));
    if (!made) continue;
    const to = join(folder!, '.report.ips');
    rmSync(to, { force: true });
    await run('xcrun', ['devicectl', 'device', 'copy', 'from', '--device', udid, '--domain-type', 'systemCrashLogs', '--source', made,
      '--destination', to]);
    return await run('python3', [join(here, 'ending.py'), to]);
  }
  console.log('tvOS wrote no report of the ending; the run is not counted');
  return '';
}

async function read(): Promise<string> {
  if (sim) return readFileSync(join(execFileSync('xcrun', ['simctl', 'get_app_container', sim, bundleID, 'data']).toString().trim(), FILE), 'utf8');
  const to = join(folder!, '.copy');
  await run('xcrun', ['devicectl', 'device', 'copy', 'from', '--device', udid, '--domain-type', 'appDataContainer',
    '--domain-identifier', bundleID, '--source', FILE, '--destination', to]);
  return readFileSync(to, 'utf8');
}

/** The rounds' order: every pair once, shuffled by a fixed rule, so that a run can be continued. */
function order(round: number): { page: string; scale: number }[] {
  const all = pages.flatMap((page) => scales.map((scale) => ({ page, scale })));
  let seed = round * 7919 + 1;
  for (let i = all.length - 1; i > 0; i--) {
    seed = (seed * 48271) % 2147483647;
    const j = seed % (i + 1);
    [all[i], all[j]] = [all[j]!, all[i]!];
  }
  return all;
}

const mac = sim ? '127.0.0.1' : await addressToward(host);
const name = (page: string) => page.replace(/^https?:\/\//, '').replace(/^\{host\}[^/]*/, 'own').replace(/[^\w.-]+/g, '_').slice(0, 60);

async function measure(): Promise<void> {
  // A new profile's first launch gets its block lists ready, which the app's own memory shows: not counted.
  await launch(pages[0]!.replace('{host}', mac), 2);
  await sleep(90_000);
  let misses = 0;
  for (let round = 1; round <= Number(rounds); round++) {
    const turns = order(round);
    for (const { page, scale } of turns) {
      const file = join(folder!, `${name(page)}@${scale}#${round}.tsv`);
      if (existsSync(file)) continue;
      const began = Date.now() / 1000;
      const address = page.replace('{host}', mac);
      // An earlier launch's file says another time.
      const own = (got: string) => {
        const [, , at, drawn, opened] = (got.split('\n')[0] ?? '').split('\t');
        return Number(at) > began - 5 && Number(drawn) === scale && opened === address ? got : 'not yet';
      };
      await launch(address, scale);
      let measured = '';
      if (sim || process.env.REPORT) await sleep(sim ? 30_000 : PATH_MS);
      else measured = await record();
      let text = 'not yet';
      for (const end = Date.now() + (sim ? 120_000 : 20_000); Date.now() < end && !/^end\t/m.test(text); await sleep(3000)) {
        text = own(await read().catch(() => 'not yet'));
      }
      if (process.env.REPORT && !sim) measured = await ending();
      // A page of ours that never loaded says so by its pictures.
      if (!/^end\t/m.test(text) || (!sim && !measured) || /^page\t[^\t]*\t.*"images":0,/m.test(text)) {
        console.log(`not counted: ${name(page)} at ${scale}, round ${round}`);
        if (misses++ < 12) turns.push({ page, scale });
        continue;
      }
      text += measured;
      writeFileSync(file, text);
      console.log(`${name(page)} at ${scale}, round ${round}: ${/^j\t.*$/m.exec(text)?.[0].replaceAll('\t', ' ') ?? 'done'}`);
    }
  }
}

async function checks(): Promise<void> {
  const shot = (to: string) => run('xcrun', ['devicectl', 'device', 'capture', 'screenshot', '--device', udid, '--destination', join(folder!, to)]);
  const open = (page: string, scale: number, more: string[]) => tv.launch(OWN, ['-settings.restoreTabs', 'NO', '-settings.defaultZoom', '1',
    '-WBDeviceScale', String(scale), '-WBOpenURL', page.replace('{host}', mac), ...more]);
  const test = `http://${mac}:${process.env.TEST_PORT ?? 8200}`;
  for (const scale of [2, 1]) {
    for (const page of pages) {
      await rouse(tv);
      await open(page, scale, ['-settings.hideIdlePointer', 'NO']);
      await sleep(10_000);
      await shot(`${name(page)}@${scale}.png`);
    }
    await open(`${test}/small-targets`, scale, ['-settings.snapToLinks', 'NO']);
    await sleep(4000);
    const hits: string[] = [];
    // The buttons t0, t3 and t-5: 14 points wide, 27 apart, t0 in the middle of the screen.
    for (const x of [960, 1041, 825]) {
      await tv.click(x, 540);
      await sleep(1500);
      hits.push((await fetch(`${test}/test-state`).then((answer) => answer.json()))['small-targets']?.hit);
    }
    console.log(`at ${scale} clicks on t0, t3 and t-5 hit ${hits.join(', ')}`);
    // Play/Pause raises the toolbar, and again opens the sidebar beside it.
    for (const wait of [1500, 1500]) { await tv.remote('key:play_pause'); await sleep(wait); }
    await shot(`sidebar@${scale}.png`);
  }
  await rouse(tv);
  await tv.launch(OWN, [...args(pages[0]!.replace('{host}', mac), 1), '-WBDeviceScaleAfter', '20'], { agent: false });
  await sleep(40_000);
  console.log((await read()).split('\n').filter((line) => /^(page|layers)/.test(line)).join('\n'));
}

if (sim) {
  await measure();
} else {
  if (await tv.attention() === 'Awake') throw new Error('the TV is awake');
  const note = join(folder, '.owner.json');
  const before = await tv.defaults();
  const start = plan(before, OWN, existsSync(note) ? JSON.parse(readFileSync(note, 'utf8')).owner : undefined);
  if ('refused' in start) throw new Error(start.refused);
  writeFileSync(note, JSON.stringify(start));
  const crashes = await tv.crashFiles();
  for (const signal of ['SIGINT', 'SIGTERM'] as const) process.on(signal, () => { tv.stopped = true; });
  try {
    await (process.env.CHECKS ? checks() : measure());
  } catch (error) {
    console.error(`stopped: ${error}`);
    process.exitCode = 1;
  }
  // As tv-check.mts: the owner's profile opens, this one is deleted for good on the return to the front.
  const back = new TV(udid, host);
  let wrong = ['not tried'];
  for (let tries = 0; tries < 3 && wrong.length > 0; tries++) {
    try {
      await rouse(back);
      await back.launch(start.owner, ['-WBTestICloudDelete', OWN], { agent: false });
      await sleep(3000);
      await back.remote('key:home');
      await sleep(1500);
      await back.activate();
      for (let wait = 0; wait < 8; wait++) {
        await sleep(1500);
        wrong = leftovers(before, await back.defaults(), start.owner, OWN);
        if (wrong.length === 0) break;
      }
    } catch (error) { wrong = [String(error)]; }
  }
  await back.remote('key:home,wait:1').catch(() => {});
  await back.terminate();
  await back.remote('sleep');
  console.log(wrong.length ? `NOT PUT BACK: ${wrong.join('; ')}` : 'the TV is as it was');
  const crashed = (await back.crashFiles()).filter((file) => !crashes.includes(file));
  console.log(crashed.length ? `new crash reports: ${crashed.join(' ')}` : 'no new crash report');
  if (wrong.length) process.exitCode = 1;
}
