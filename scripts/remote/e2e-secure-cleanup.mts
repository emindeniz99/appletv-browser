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
//   (7b gives it one) is gone, and
// - deletes the test profiles a run makes: `Test <id>` for the ids below (`-WBProfile` makes them) and
//   `E2E <n>` (checkManage), a profile with a PIN after the PIN is typed on the phone's pad, and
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

/** The test profiles e2e-secure.mts makes by id (`-WBProfile`), and the PIN each is given. */
export const secureProfiles: Record<string, string | null> = { e2e5ec00: '1234', e2eb4c00: null, e2ede1e0: null };

/** The PIN of the profile if it is one a run of e2e-secure made (null: it has none), or undefined for
 *  a profile that is not. Only these are deleted: the owner's and the UI tests' profiles stay. */
export function ownedProfilePIN(profile: { id: string; name: string }): string | null | undefined {
  if (profile.id in secureProfiles && profile.name === `Test ${profile.id}`) return secureProfiles[profile.id];
  if (/^E2E \d{6}/.test(profile.name)) return null;
  return undefined;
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

/** Launches the app in the default profile without a PIN, deletes the test profiles, closes the
 *  tabs not in `keepTabs` (none without the list), and says what it did. True when the default
 *  profile is free of a PIN, none of the test profiles is left and no other tab is open. */
export async function cleanUp(sim: string, bundle = bundleID, keepTabs: readonly string[] = []): Promise<boolean> {
  usePortBase(simulatorPortBase(sim));
  const secret = new Uint8Array(randomBytes(32));
  const { key, token } = pairingKeys(secret);
  relaunch(sim, bundle, [...portArgs(sim), '-WBPhoneRemoteSecret', b64url(secret),
    // No -WBPhoneRemoteSessionUnlocked: the state's `phoneLocked` below must show a PIN left on the profile.
    '-WBProfile', 'default', '-WBProfilePIN', 'none']);
  const port = await findPort('127.0.0.1', 20000, token);
  if (!port) {
    console.log('CLEANUP  the app did not answer: the default profile may still have a PIN');
    return false;
  }
  const tv = new Watcher({ host: '127.0.0.1', port, key, token });
  for (let tries = 0; ; tries++) {
    try {
      await tv.open();
      break;
    } catch (error) {
      if (tries === 4) throw error;
      await sleep(1000);
    }
  }
  await tv.until(() => true, 15000);
  let removed = 0;
  for (;;) {
    const mine = (tv.state?.profiles ?? []).find((profile) => ownedProfilePIN(profile) !== undefined && profile.id !== tv.state?.profile?.id);
    if (!mine) break;
    const pin = ownedProfilePIN(mine);
    // A profile with a PIN asks for it before it can be deleted: type it as the phone's pad does.
    if (pin) {
      const unlocked = tv.next((m) => m.t === 'prof' && m.op === 'unlocked' && m.id === mine.id, 5000);
      tv.send({ t: 'prof', op: 'unlock', id: mine.id, pin });
      await unlocked;
    }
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
