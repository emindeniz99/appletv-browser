#!/usr/bin/env bun
// Leaves one page open in a normal tab on the Apple TV for a long visit, scrolls it now and then, and reads
// the memory of every process of the browser every third minute
// (docs/bugs/2026-11-07-page-process-keeps-ending.md).
//
//   WB_ATV_UDID=<udid> WB_ATV_IP=<tv-ip> bun long-visit.mts <results folder> <minutes> <address> [<app flag>...]
//
// It stops when the log has a touch on the remote's surface, which the script never makes: somebody has the TV.
// Writes memory.tsv (the lines of footprints.py, in MB: when, app, GPU process, network process, DTServiceHub,
// <pid>:<page process>), the app's log every ten minutes, and the names of the JetsamEvent
// reports that tvOS added. A page process with a new pid is one that ended or a navigation that got a new one;
// the log tells them apart.
//
// Each look is a recording by Instruments, whose service on the TV (DTServiceHub) can keep memory afterwards:
// 1.9 GB of it once left the page so little that its process ended early. Check its column before a result counts.

import { appendFileSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { run } from '../../../scripts/device/tv-link.mts';
import { sleep } from '../../../scripts/remote/channel.mts';
import { say, session } from './session.mts';

const [folder, minutes, address, ...flags] = process.argv.slice(2);
if (!folder || !minutes || !address) throw new Error('usage: long-visit.mts <results folder> <minutes> <address> [<app flag>...]');
mkdirSync(folder, { recursive: true });
const udid = process.env.WB_ATV_UDID!;
const footprints = join(dirname(new URL(import.meta.url).pathname), 'footprints.py');

async function look(): Promise<string> {
  const trace = join(folder!, '.look.trace');
  rmSync(trace, { recursive: true, force: true });
  await run('xcrun', ['xctrace', 'record', '--template', 'Activity Monitor', '--device', udid, '--all-processes', '--time-limit', '3s',
    '--no-prompt', '--output', trace], 60_000).catch(() => '');
  const lines = await run('python3', [footprints, trace], 60_000).catch(() => '');
  rmSync(trace, { recursive: true, force: true });
  return lines.trim().split('\n').at(-1) ?? '';
}

async function jetsams(): Promise<string[]> {
  const list = await run('xcrun', ['devicectl', 'device', 'info', 'files', '--device', udid, '--domain-type', 'systemCrashLogs']);
  return [...new Set([...list.matchAll(/JetsamEvent[\w.-]*\.ips/g)].map((match) => match[0]))];
}

await session('b0950001', async (tv) => {
  const before = await jetsams();
  await tv.launch('b0950001', ['-settings.restoreTabs', 'NO', ...flags]);
  tv.send({ t: 'open', text: address });
  const host = new URL(address).hostname;
  if (!await tv.until((s) => s.page?.url.includes(host) && s.page.title, 40_000)) throw new Error('the page did not open');
  say(`open: ${tv.state!.page!.title}`);
  const began = Date.now();
  const memory = join(folder!, 'memory.tsv');
  writeFileSync(memory, '');
  let shown = '', endings = 0;
  for (let turn = 0; Date.now() - began < Number(minutes) * 60_000; turn++) {
    const next = Date.now() + 60_000;
    // A press of Down once a minute keeps the screen saver away and moves a little down the page (Up would
    // bring the toolbar). Every third minute down three screens, the next time to the top again.
    await tv.remote('key:down').catch((error) => say(`press: ${error.message}`));
    if (turn % 3 === 2) {
      const dy = turn % 6 === 2 ? 500 : -500;
      for (let step = 0; step < (dy > 0 ? 6 : 24); step++) { tv.send({ t: 's', dx: 0, dy }); await sleep(dy > 0 ? 700 : 100); }
    }
    if (turn % 3 === 0) {
      const line = await look();
      appendFileSync(memory, `${line || `m\t${(Date.now() / 1000).toFixed(1)}\tno look`}\n`);
      say(`${Math.round((Date.now() - began) / 1000)} s: ${line.split('\t').slice(2).join(' ') || 'no look'}`);
    }
    const page = tv.state?.page;
    if (!page?.url.includes(host)) throw new Error('the tab shows another page: somebody may be using the TV');
    // What a viewer would see: the page may have put something else in its place.
    const seen = await tv.pageText().catch((error) => `no text: ${error.message}`);
    const words = ([...seen.matchAll(/^\s*"(.*)" @/gm)].map((match) => match[1]).join(' | ') || seen).slice(0, 160);
    if (words !== shown) say(`  the page reads: ${words}`);
    shown = words;
    const log = await tv.log();
    for (const line of log.filter((l) => l.includes('Web content process ended')).slice(endings)) { say(`  log: ${line}`); endings++; }
    const touches = log.filter((l) => / input Touch /.test(l));
    if (touches.length > 0) throw new Error(`somebody touched the remote at ${touches[0]!.slice(0, 20)}`);
    if (turn % 10 === 9) writeFileSync(join(folder!, `log-${turn + 1}.txt`), log.join('\n'));
    await sleep(Math.max(0, next - Date.now()));
  }
  const log = await tv.log();
  writeFileSync(join(folder!, 'log-end.txt'), log.join('\n'));
  say(`endings in the log: ${log.filter((line) => line.includes('Web content process ended')).length}`);
  say(`new JetsamEvent reports: ${(await jetsams()).filter((file) => !before.includes(file)).join(' ') || 'none'}`);
  say(`at the end the tab shows: ${tv.state?.page?.title}`);
});
