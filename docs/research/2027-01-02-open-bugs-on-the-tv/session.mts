// A silent session on the real Apple TV in profiles of its own, for the measurements beside this file
// (docs/research/2027-01-02-open-bugs-on-the-tv.md). As tv-check.mts: it starts only on a TV that sleeps or
// shows its screen saver, and at the end the owner's profile is back, the session's own are deleted for good,
// the app is ended and the TV sleeps, whatever it did before: a launch that names a profile leaves one with a
// PIN open until then. The appletv lock is the caller's.
//
//   WB_ATV_UDID=<udid> WB_ATV_IP=<tv-ip> [WB_ATV_CREDS=<file>] bun <script>.mts ...

import { existsSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { leftovers, plan } from '../../../scripts/device/tv-check-logic.mts';
import { TV } from '../../../scripts/device/tv-link.mts';
import { sleep } from '../../../scripts/remote/channel.mts';

const { WB_ATV_UDID: udid, WB_ATV_IP: host } = process.env;
if (!udid || !host) throw new Error('set WB_ATV_UDID and WB_ATV_IP');
const note = join(homedir(), 'Library/Caches/appletv-browser/open-bugs-session.json');

/** A TV whose launches keep the session's profile out of iCloud, which would copy it to the owner's other TVs. */
class LocalTV extends TV {
  launch(profile: string, args: string[] = [], options?: { agent?: boolean }): Promise<void> {
    return super.launch(profile, ['-icloud.sync', 'NO', ...args], options);
  }
}

/** Awake, from sleep or from the screen saver. */
export async function rouse(on: TV): Promise<void> {
  for (let tries = 0; tries < 4; tries++) {
    const state = await on.attention().catch(() => 'no answer');
    if (state === 'Awake') return;
    if (state !== 'no answer') await (state === 'Asleep' ? on.wake() : on.remote('key:menu')).catch(() => {});
    await sleep(3000);
  }
  throw new Error('the TV did not wake');
}

export const stamp = (): string => new Date().toISOString().slice(11, 19);
export const say = (text: string): void => console.log(`${stamp()} ${text}`);

/** Runs `work` with the profile `own`, and puts the TV back whatever comes of it. */
export async function session(own: string, work: (tv: TV) => Promise<void>): Promise<void> {
  const tv = new LocalTV(udid!, host!);
  const attention = await tv.attention();
  if (attention === 'Awake') throw new Error('the TV is awake: somebody may be using it');
  const before = await tv.defaults();
  const start = plan(before, own, existsSync(note) ? JSON.parse(readFileSync(note, 'utf8')).owner : undefined);
  if ('refused' in start) throw new Error(start.refused);
  writeFileSync(note, JSON.stringify(start));
  const crashes = await tv.crashFiles();
  for (const signal of ['SIGINT', 'SIGTERM'] as const) process.on(signal, () => { tv.stopped = true; });
  try {
    await rouse(tv);
    await work(tv);
  } catch (error) {
    say(`stopped: ${error instanceof Error ? error.message : error}`);
    process.exitCode = 1;
  }
  tv.disconnect();
  const back = new LocalTV(udid!, host!);
  let wrong = ['not tried'];
  for (let tries = 0; tries < 3 && wrong.length > 0; tries++) {
    try {
      await rouse(back);
      // The flag deletes the named profile for good on the return to the front.
      await back.launch(start.owner, ['-WBTestICloudDelete', own], { agent: false });
      await sleep(3000);
      await back.remote('key:home');
      await sleep(1500);
      await back.activate();
      for (let wait = 0; wait < 8; wait++) {
        await sleep(1500);
        wrong = leftovers(before, await back.defaults(), start.owner, own);
        if (wrong.length === 0) break;
      }
    } catch (error) { wrong = [String(error)]; }
  }
  for (const step of [() => back.remote('key:home,wait:1'), () => back.terminate(), () => back.remote('sleep')]) {
    await step().catch((error) => wrong.push(String(error)));
  }
  if (wrong.length === 0) rmSync(note, { force: true });
  else process.exitCode = 1;
  say(wrong.length ? `NOT PUT BACK: ${wrong.join('; ')}` : 'the TV is as it was, asleep');
  const crashed = (await back.crashFiles()).filter((file) => !crashes.includes(file));
  say(crashed.length ? `new crash reports: ${crashed.join(' ')}` : 'no new crash report of the app');
}
