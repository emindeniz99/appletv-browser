#!/usr/bin/env bun
// What a script can prove of device checklist item 80 on the Apple TV
// (docs/bugs/2026-12-01-profile-switch-old-audio.md): between Guest and a profile of its own, whether the old
// profile's page plays on, whether WebKit's GPU process ends, whether the next profile finds the old one's
// WebGL program compiled.
//
//   WB_ATV_UDID=<udid> WB_ATV_IP=<tv-ip> bun profile-switch.mts [link]
//
// With `link` it does only the last part: a link that comes while a profile is being left.
//
// Muted (`-WBMuteMedia YES`). The page (/audio?report=) reports every play and
// pause at once and its position four times a second, with a request that outlives the page.

import { spawn } from 'node:child_process';
import { createServer } from 'node:net';
import { join } from 'node:path';
import { addressToward, run, type TV } from '../../../scripts/device/tv-link.mts';
import { sleep } from '../../../scripts/remote/channel.mts';
import { say, session } from './session.mts';

const OWN = 'b0950001';
const repo = join(new URL(import.meta.url).pathname, '../../../..');
const udid = process.env.WB_ATV_UDID!;

const port = await new Promise<number>((done) => {
  const server = createServer().listen(0, () => { const at = (server.address() as { port: number }).port; server.close(() => done(at)); });
});
const server = spawn('/usr/bin/python3', [join(repo, 'scripts/test-server.py'), '--port', String(port), '--https-port', '0'], { stdio: 'ignore' });
const pages = `http://${await addressToward(process.env.WB_ATV_IP!)}:${port}`;
const state = async (): Promise<any> => (await fetch(`http://127.0.0.1:${port}/test-state`)).json();
for (let tries = 0; tries < 240 && !await state().then(() => true, () => false); tries++) await sleep(500);

interface Report { id: string; e: string; t: string; at: number }
const audio = async (id: string): Promise<Report | undefined> => { const last = (await state()).audio; return last?.id === id ? last : undefined; };
async function playing(id: string): Promise<Report> {
  for (let tries = 0; tries < 100; tries++) { const last = await audio(id); if (last?.e === 'playing') return last; await sleep(200); }
  throw new Error('the page did not play');
}
/** The compile times the program of this mark took, in ms. */
async function compiled(mark: string, count: number): Promise<number[]> {
  for (let tries = 0; tries < 60; tries++) {
    const all = ((await state())['shader-cache'] ?? []).filter((r: any) => r.mark === mark).map((r: any) => Number(r.total));
    if (all.length >= count) return all;
    await sleep(500);
  }
  throw new Error('the program did not compile');
}
async function processes(): Promise<{ gpu: number[]; pages: number[] }> {
  const all = JSON.parse(await run('xcrun', ['devicectl', 'device', 'info', 'processes', '--device', udid, '--json-output', '-'])).result
    .runningProcesses as { executable?: string; processIdentifier: number }[];
  const of = (name: string) => all.filter((p) => p.executable?.includes(name)).map((p) => p.processIdentifier);
  return { gpu: of('com.apple.WebKit.GPU'), pages: of('com.apple.WebKit.WebContent') };
}

async function oneSwitch(tv: TV, from: string, to: string, by: 'picker' | 'phone'): Promise<void> {
  const name = `${from === OWN ? 'own' : from} to ${to === OWN ? 'own' : to}, ${by}`;
  const id = `s${Date.now()}`;
  await tv.launch(from, ['-settings.restoreTabs', 'NO']);
  tv.send({ t: 'open', text: `${pages}/shader-cache?mark=${id}` });
  const [cold] = await compiled(id, 1);
  tv.send({ t: 'open', text: `${pages}/audio?autoplay=1&session=1&report=${id}` });
  const began = await playing(id);
  await sleep(4000);
  const before = await processes();
  await playing(id);
  let under = '';
  if (by === 'picker') {
    // A short press over a page that plays pauses it; a held one brings the toolbar.
    tv.send({ t: 'btn', b: 'menuhold' });
    await tv.press('toolbar.sidebar');
    await tv.press('sidebar.profile');
    await tv.screenWhen((all) => all.some((e) => e.id === `profiles.card.${to}`));
    await sleep(1500);
    const first = (await audio(id))!;
    await sleep(5000);
    const later = (await audio(id))!;
    under = `under the picker ${first.at === later.at ? `still at ${later.t} s for 5 s` : `MOVED from ${first.t} to ${later.t} s`}; `;
  }
  const chosen = Date.now() / 1000;
  if (by === 'picker') await tv.press(`profiles.card.${to}`);
  else tv.send({ t: 'profile', id: to });
  if (!await tv.until((s) => s.profile?.id === to, 15_000)) throw new Error('the other profile did not open');
  await sleep(6000);
  const last = (await audio(id))!;
  const after = await processes();
  const log = await tv.log();
  const lines = log.slice(log.findLastIndex((line) => line.includes('Switched to profile')) - 12)
    .filter((line) => /GPU process|web views still|Page media|made before/.test(line)).map((line) => line.replace(/^\S+ /, ''));
  say(`${name}: played from ${began.t} s; ${under}last heard ${(last.at - chosen).toFixed(2)} s after the choice (${last.e} at ${last.t} s)`);
  say(`  GPU process ${before.gpu} before, ${after.gpu.join(' ') || 'none'} after; page processes ${before.pages} before, ${after.pages.join(' ') || 'none'} after`);
  for (const line of lines) say(`  log: ${line}`);
  tv.send({ t: 'open', text: `${pages}/shader-cache?mark=${id}` });
  const [, warm] = await compiled(id, 2);
  say(`  the same program compiled in ${cold} ms, then ${warm} ms in the next profile`);
  const next = `n${Date.now()}`;
  tv.send({ t: 'open', text: `${pages}/audio?autoplay=1&report=${next}` });
  const a = await playing(next);
  await sleep(2000);
  const b = (await audio(next))!;
  say(`  the next profile's page plays: ${a.t} to ${b.t} s`);
}

/** A link opened while the own profile is left for Guest must open in Guest and not stay with the one left. */
async function linkDuringSwitch(tv: TV): Promise<void> {
  const link = `${pages}/link-actions-target?n=switch`;
  await tv.launch(OWN, ['-WBTestSlowSwitch', '2', '-WBTestSwitchLink', link]);
  tv.send({ t: 'open', text: `${pages}/find` });
  if (!await tv.until((s) => s.page?.title === 'Find on Page', 20_000)) throw new Error('the first page did not open');
  tv.send({ t: 'profile', id: 'guest' });
  if (!await tv.until((s) => s.profile?.id === 'guest', 15_000)) throw new Error('Guest did not open');
  await sleep(4000);
  say(`link during the switch: Guest shows ${(await tv.pageLine()).replace(/http:\/\/[^/ ]+/, '')}`);
  // A new launch without the flags: the switch back would open the link a second time, in the profile it goes to.
  await tv.launch(OWN);
  await sleep(4000);
  say(`  the profile left has the tabs: ${tv.state!.tabs.map((tab) => new URL(tab.url || 'about:blank').pathname).join(' ')}`);
}

try {
  await session(OWN, async (tv) => {
    await tv.launch(OWN, ['-settings.restoreTabs', 'NO']);
    if (process.argv[2] === 'link') return linkDuringSwitch(tv);
    await oneSwitch(tv, 'guest', OWN, 'picker');
    await oneSwitch(tv, 'guest', OWN, 'phone');
    await oneSwitch(tv, OWN, 'guest', 'picker');
    await oneSwitch(tv, OWN, 'guest', 'phone');
    await linkDuringSwitch(tv);
  });
} finally {
  server.kill();
}
