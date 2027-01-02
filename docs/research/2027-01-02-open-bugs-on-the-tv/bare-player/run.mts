#!/usr/bin/env bun
// Installs the bare player (build.sh) on the Apple TV, plays it, reads Control Center, and removes it again
// (docs/bugs/2026-11-08-control-center-no-audio.md).
//
//   WB_ATV_UDID=<udid> WB_ATV_IP=<tv-ip> bun run.mts <BarePlayer.app> <folder for the pictures>
//
// A muted player may not count as playing, so the clip has a real, unmuted track that nobody can hear: a tone at
// about -80 dB. Its level is measured here before anything goes to the TV; the TV's own volume is never asked,
// since it says 0 while a tone is heard. It starts only on a TV that sleeps or shows its screen saver, and the
// TV sleeps again at the end. The pictures may show the owner's names: they stay out of the repository.

import { spawnSync } from 'node:child_process';
import { readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { run, TV } from '../../../../scripts/device/tv-link.mts';
import { sleep } from '../../../../scripts/remote/channel.mts';
import { controlCenter } from '../control-center.mts';
import { rouse, say } from '../session.mts';

const [app, folder] = process.argv.slice(2);
if (!app || !folder) throw new Error('usage: run.mts <BarePlayer.app> <folder for the pictures>');
const udid = process.env.WB_ATV_UDID!;
const id = 'local.bareplayer.probe';
const devicectl = (...args: string[]) => run('xcrun', ['devicectl', 'device', ...args, '--device', udid], 120_000);
const launch = (...args: string[]) => run('xcrun', ['devicectl', 'device', 'process', 'launch', '--terminate-existing', '--device', udid, id, '--', ...args]);

// ffmpeg writes what it measured to its error stream.
const level = spawnSync('ffmpeg', ['-hide_banner', '-i', join(app, 'clip.mp4'), '-af', 'volumedetect', '-vn', '-f', 'null', '-'], { encoding: 'utf8' });
const loudest = Number(/max_volume: (-?[\d.]+) dB/.exec(level.stderr)?.[1] ?? NaN);
if (!(loudest <= -75)) throw new Error(`the clip's loudest sample is at ${loudest} dB: not silent enough, nothing was installed`);
say(`the clip's loudest sample is at ${loudest} dB`);

const tv = new TV(udid, process.env.WB_ATV_IP!);
if (await tv.attention() === 'Awake') throw new Error('the TV is awake: somebody may be using it');
await rouse(tv);
try {
  await devicectl('install', 'app', app);
  for (const [name, args] of [['as AVKit sets it up', []], ['session activated by the app', ['-session', 'YES']]] as const) {
    await launch(...args);
    await sleep(8000);
    const keep = join(folder, name.replaceAll(' ', '-'));
    say(`${name}, in front: ${await controlCenter(tv, { stops: args.length === 0 ? 5 : 0, found: 'Bare player', keep })}`);
    await tv.remote('key:home,wait:3');
    say(`${name}, after the TV button: ${await controlCenter(tv, { keep: `${keep}-home` })}`);
    const copy = join(folder, '.bare.log');
    rmSync(copy, { force: true });
    await devicectl('copy', 'from', '--domain-type', 'appDataContainer', '--domain-identifier', id, '--source', 'Library/Caches/bare.log', '--destination', copy);
    const lines = readFileSync(copy, 'utf8').trim().split('\n');
    say(`its log, first and last of ${lines.length}:\n  ${lines[0]}\n  ${lines.at(-1)}`);
    rmSync(copy, { force: true });
  }
} catch (error) {
  say(`stopped: ${error instanceof Error ? error.message : error}`);
  process.exitCode = 1;
} finally {
  await devicectl('uninstall', 'app', id).catch((error) => say(`not removed: ${error.message}`));
  const left = (await devicectl('info', 'apps', '--bundle-id', id).catch(() => '')).includes(id);
  say(left ? 'THE BARE PLAYER IS STILL ON THE TV' : 'the bare player is gone from the TV');
  await tv.remote('key:home,wait:1').catch(() => {});
  await tv.remote('sleep').catch((error) => say(`the TV does not sleep: ${error.message}`));
}
