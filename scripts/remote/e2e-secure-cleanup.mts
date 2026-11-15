#!/usr/bin/env bun
// What e2e-secure.mts leaves in the simulator's app, taken away again
// (docs/bugs/2026-11-15-e2e-secure-leaves-profile-pin.md):
//
//   bun scripts/remote/e2e-secure-cleanup.mts --sim <udid> [--keep-tabs <id,id,…>]
//
// e2e-secure.mts runs this when it ends, passed or failed, from its exit handler, which cannot wait
// for anything itself; e2e.mts runs it when its run left a tab open. It is also the way back after
// a run that was killed. It
//
// - launches the app in the default profile with `-WBProfilePIN none`, so the PIN a check set on it
//   (7b gives it one) is gone,
// - takes the lock off each test profile a run locks, whatever it is now, by launching that profile
//   with `-WBProfilePIN none`: the run gives `Test e2e5ec00` the PIN 1234 and later the pattern
//   U L D R U, and a cleanup that typed 1234 was refused once the pattern had replaced it
//   (docs/bugs/2026-11-15-e2e-cleanup-profile-pin-refused.md),
// - deletes the test profiles a run makes: `Test <id>` for the ids below (`-WBProfile` makes them) and
//   `E2E <n>` (checkManage), and
// - with `--keep-tabs`, the default profile's tabs when the run started, closes every other tab
//   (e2e-tabs.mts, docs/bugs/2026-11-14-held-menu-rows-missing.md).
//
// A deleted profile stays under Recently Deleted for 30 days: the phone's panel has no Delete Now,
// and the app drops the oldest entries itself when it needs room (docs/storage.md).
// Exit status 0 when the default profile is free of a PIN, no test profile is left and, with
// `--keep-tabs`, no tab the run opened.

import { randomBytes } from 'node:crypto';
import { b64url, Channel, findPort, pairingKeys, sleep, usePortBase, type Message, type State } from './channel.mts';
import { portArgs, simulatorPortBase } from '../sim/ports.mts';
import { relaunch } from '../sim/relaunch.mts';
import { bundleID } from '../bundle-id.mts';
import { closeLeftBehind } from './e2e-tabs.mts';

/** The test profiles e2e-secure.mts makes by id (`-WBProfile`), and whether a run locks it (a PIN, then
 *  a pattern, for e2e5ec00). */
export const secureProfiles: Record<string, { locked: boolean }> = {
  e2e5ec00: { locked: true }, e2eb4c00: { locked: false }, e2ede1e0: { locked: false },
};

/** Whether the profile is one a run of e2e-secure made, and if so whether the run may have locked it;
 *  undefined for a profile that is not. Only these are deleted: the owner's and the UI tests'
 *  profiles stay. */
export function ownedProfile(profile: { id: string; name: string }): { locked: boolean } | undefined {
  if (profile.id in secureProfiles && profile.name === `Test ${profile.id}`) return secureProfiles[profile.id];
  if (/^E2E \d{6}/.test(profile.name)) return { locked: false };
  return undefined;
}

/** The launches the cleanup makes, in order, given the profiles the app listed in the default
 *  profile: one into each owned profile a run locks, with `-WBProfilePIN none` (that takes off a PIN
 *  and a pattern alike, so the cleanup need not know which the run left), then the default profile
 *  again, from which they are deleted. None when nothing is locked. */
export function unlockLaunches(profiles: readonly { id: string; name: string }[]): string[][] {
  const locked = profiles.filter((profile) => ownedProfile(profile)?.locked).map((profile) => profile.id);
  if (locked.length === 0) return [];
  return [...locked.map((id) => ['-WBProfile', id, '-WBProfilePIN', 'none']), ['-WBProfile', 'default', '-WBProfilePIN', 'none']];
}

class Watcher extends Channel {
  state: State | null = null;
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

/** Launches the app in the default profile without a PIN, takes the locks off the test profiles,
 *  deletes them, closes the tabs not in `keepTabs` (none without the list), and says what it did.
 *  True when the default profile is free of a PIN, none of the test profiles is left and no other
 *  tab is open. */
export async function cleanUp(sim: string, bundle = bundleID, keepTabs: readonly string[] = []): Promise<boolean> {
  usePortBase(simulatorPortBase(sim));
  const secret = new Uint8Array(randomBytes(32));
  const { key, token } = pairingKeys(secret);
  /** Launches with `extra` and connects to the app; null when it did not answer. */
  const launch = async (extra: string[]): Promise<Watcher | null> => {
    // No -WBPhoneRemoteSessionUnlocked: the state's `phoneLocked` below must show a PIN left on the profile.
    relaunch(sim, bundle, [...portArgs(sim), '-WBPhoneRemoteSecret', b64url(secret), ...extra]);
    const port = await findPort('127.0.0.1', 20000, token);
    if (!port) return null;
    const watcher = new Watcher({ host: '127.0.0.1', port, key, token });
    for (let tries = 0; ; tries++) {
      try {
        await watcher.open();
        break;
      } catch (error) {
        if (tries === 4) throw error;
        await sleep(1000);
      }
    }
    await watcher.until(() => true, 15000);
    return watcher;
  };
  let tv = await launch(['-WBProfile', 'default', '-WBProfilePIN', 'none']);
  if (!tv) {
    console.log('CLEANUP  the app did not answer: the default profile may still have a PIN');
    return false;
  }
  const unlocks = unlockLaunches(tv.state?.profiles ?? []);
  if (unlocks.length > 0) {
    for (const extra of unlocks) {
      tv.close();
      tv = await launch(extra);
      if (!tv) {
        console.log(`CLEANUP  the app did not answer when launched with ${extra.join(' ')}`);
        return false;
      }
    }
    console.log(`CLEANUP  took the lock off ${unlocks.length - 1} test profile${unlocks.length === 2 ? '' : 's'}`);
  }
  let removed = 0;
  for (;;) {
    const state = tv.state;
    const mine = (state?.profiles ?? []).find((profile) => ownedProfile(profile) !== undefined && profile.id !== state?.profile?.id);
    if (!mine) break;
    tv.send({ t: 'prof', op: 'delete', id: mine.id });
    const gone = await tv.until((s) => !(s.profiles ?? []).some((profile) => profile.id === mine.id), 10000);
    if (!gone) {
      console.log(`CLEANUP  a test profile (${mine.name}) could not be deleted`);
      tv.close();
      return false;
    }
    removed++;
  }
  const state = tv.state;
  const free = state?.profile?.id === 'default' && !state.phoneLocked;
  console.log(`CLEANUP  ${removed} test profile${removed === 1 ? '' : 's'} deleted; the default profile ${free ? 'has no PIN' : 'is still locked'}`);
  const tabsClosed = await closeLeftBehind(tv, keepTabs);
  tv.close();
  return free && tabsClosed;
}

if (import.meta.main) {
  const at = process.argv.indexOf('--sim');
  const sim = at > 0 ? process.argv[at + 1] : undefined;
  const keepAt = process.argv.indexOf('--keep-tabs');
  const keepTabs = keepAt > 0 ? (process.argv[keepAt + 1] ?? '').split(',').filter(Boolean) : [];
  if (!sim) {
    console.error('Pass --sim <udid> (the app installed in that simulator).');
    process.exit(2);
  }
  // The run that started this one ends on Ctrl-C too: its signal reaches this process as well, and
  // a cleanup stopped halfway would leave what it is there to remove.
  process.on('SIGINT', () => {});
  process.exit((await cleanUp(sim, bundleID, keepTabs)) ? 0 : 1);
}
