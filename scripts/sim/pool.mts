#!/usr/bin/env bun
// The simulator pool (docs/testing.md#the-simulator-pool): a few named simulators that agents claim
// for a task and release afterwards, instead of creating, booting and deleting one each time.
//
//   mise run sim -- claim tv|ios "<reason>" [ttl_s]   boots a free one, cleans it, prints its UDID
//   mise run sim -- release <udid|name> [--erase]     uninstalls its apps, resets its keychain and
//                                                     privacy grants, shuts it down (--erase: wipes it)
//   mise run sim -- status                            each simulator's state and holder
//
// Each simulator has its own devlock lock, sim-<name>, taken with `devlock acquire` so that it
// outlives this command (default ttl 3 hours). DEVLOCK_TOKEN must name your task: subagents of
// one session share its id, and without a token of their own they would share one simulator.
// A claim waits until a simulator of that kind is free (--no-wait: fail instead). Claiming again
// with the same token renews the lock and returns the same simulator, and a claim takes a booted
// free simulator before a shut-down one.
//
// Release shuts the simulator down, with one exception: one idle Apple TV simulator stays booted
// while the Mac has at least half its memory available (kern.memorystatus_level). Booting a
// shut-down one costs about as much as creating a new one (10 to 20 s to an app that launches);
// a booted one is ready in 1 to 5 s, but holds 1 to 2 GB while idle, so never more than one.
//
// A booted Apple TV simulator sometimes stops taking key presses until it reboots while the
// agent channel still works (docs/bugs/2026-11-15-sim-stops-taking-key-presses.md). A claim of one
// presses Down (then Up) in the Settings app, which needs none of ours, and reboots the simulator
// when the screen did not change. The screen is read with `simctl io screenshot`, the keys are pressed
// with press.sh.

import { spawnSync, type SpawnSyncReturns } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { pressTool } from './press.mts';

export type Kind = 'tv' | 'ios';
export const pool: Record<Kind, string[]> = {
  tv: ['WB-Pool-tv1', 'WB-Pool-tv2', 'WB-Pool-tv3', 'WB-Pool-tv4', 'WB-Pool-tv5'],
  ios: ['WB-Pool-ios1'],
};
/** Each pool simulator's phone-remote ports: n, n + 1 and n + 2 over TCP and UDP (`RemotePorts` in
 * BrowserRemote). Simulators share the Mac's loopback, so an app left running in one simulator
 * would otherwise hold the ports another simulator's test connects to. A claim writes the base into
 * the simulator's global defaults (`WBRemotePortBase`), so every launch there uses its own range,
 * and the scripts pass it as a launch argument too (scripts/sim/ports.mts). */
export const portBases: Record<string, number> = {
  'WB-Pool-tv1': 47811,
  'WB-Pool-tv2': 47821,
  'WB-Pool-ios1': 47831,
  'WB-Pool-tv3': 47841,
  'WB-Pool-tv4': 47851,
  'WB-Pool-tv5': 47861,
};
/** Every pool simulator runs slim (docs/testing.md#slim-simulators): these SimSlim profiles keep off
 * the background services the browser's tests never use, which halves a simulator's memory. */
export const slimProfiles: Record<Kind, string> = {
  tv: new URL('./slim-tv.json', import.meta.url).pathname,
  ios: new URL('./slim-ios.json', import.meta.url).pathname,
};
const device: Record<Kind, [type: string, runtime: string]> = {
  tv: ['Apple TV 4K (2nd generation)', 'com.apple.CoreSimulator.SimRuntime.tvOS-27-2'],
  ios: ['iPhone 17 Pro', 'com.apple.CoreSimulator.SimRuntime.iOS-27-2'],
};
const defaultTtl = 3 * 60 * 60;
/** The least kern.memorystatus_level (percent of memory available) at which a released Apple TV
 * simulator stays booted. */
const keepBootedAtLevel = 50;
/** tvOS's own Settings app: the claim's key check runs in it, so it needs none of ours. */
const settingsBundle = 'com.apple.TVSettings';
/** HID keycodes for press.sh: Down, then Up. */
const keyDown = '81';
const keyUp = '82';

export type Result = { status: number; stdout: string; stderr: string };
export type Tools = {
  run: (command: string, args: string[], options?: { input?: string; env?: Record<string, string> }) => Result;
  log: (line: string) => void;
  sleep: (ms: number) => Promise<void>;
};
type Simulator = { name: string; udid: string; state: string };

export class PoolError extends Error {}

/** A finished command as the pool reads it. A command that was killed (bun test kills every child a
 * timed-out test starts) or never started has no exit status. It must not read as status 1, which
 * `devlock acquire` uses for "held by another task": a claim would then wait for a free simulator
 * forever, and with the tests' instant sleep it spun until it was killed by hand. */
export function resultOf(r: SpawnSyncReturns<string>): Result {
  const failure = r.signal ? `killed by ${r.signal}` : r.error ? String(r.error) : '';
  return {
    status: r.status ?? -1,
    stdout: r.stdout ?? '',
    stderr: r.status === null ? [r.stderr, failure].filter(Boolean).join('\n') : (r.stderr ?? ''),
  };
}

const lock = (name: string) => `sim-${name}`;

/** What `mise run sim` says on a machine without devlock (docs/testing.md#the-simulator-pool). */
export const noDevlock =
  'the simulator pool needs devlock, which is not installed. Use a simulator of your own instead: ' +
  'pass its UDID to `mise run build:sim -- <udid>` and `mise run ui:only -- --sim <udid> <Class>` ' +
  '(xcrun simctl list devices tvOS lists them)';

export class Pool {
  constructor(
    private readonly token: string,
    private readonly tools: Tools,
  ) {}

  /** Boots a free simulator of `kind`, or the one this token already holds, and returns its UDID. A
   * simulator that does not take key presses is rebooted first (see the top). */
  async claim(kind: Kind, reason: string, ttl = defaultTtl, wait = true): Promise<string> {
    for (const name of pool[kind]) {
      if (this.mine(name, reason, ttl)) return this.ready(kind, name, true);
    }
    for (let first = true; ; first = false) {
      const booted = new Set(this.simulators().filter((sim) => sim.state === 'Booted').map((sim) => sim.name));
      const names = [...pool[kind]].sort((a, b) => Number(booted.has(b)) - Number(booted.has(a)));
      for (const name of names) {
        const taken = this.devlock('acquire', lock(name), reason, String(ttl));
        if (taken.status === 0) return this.ready(kind, name, false);
        // 3: the holder is past its ttl but still running. Ask it (devlock printed where); never
        // break its lock.
        if (taken.status === 3 && first) this.tools.log(`${name}: ${(taken.stdout + taken.stderr).trim()}`);
        if (taken.status !== 1 && taken.status !== 3) {
          throw new PoolError(`devlock acquire ${lock(name)} failed: ${(taken.stderr || taken.stdout).trim()}`);
        }
      }
      if (!wait) throw new PoolError(`every ${kind} simulator is claimed (mise run sim -- status)`);
      if (first) this.tools.log(`every ${kind} simulator is claimed; waiting for one (mise run sim -- status)`);
      await this.tools.sleep(5000);
    }
  }

  /** Cleans a simulator this token holds, shuts it down (or keeps it booted, see the top), then
   * frees its lock. */
  release(nameOrUdid: string, erase = false): void {
    const sim = this.findPoolSimulator(nameOrUdid);
    if (!this.mine(sim.name, 'releasing', 120)) {
      throw new PoolError(`${sim.name} is not claimed with your DEVLOCK_TOKEN; never release another agent's simulator`);
    }
    if (sim.state === 'Booted' && !erase) {
      this.clean(sim.udid);
      if (this.keepBooted(sim.name)) {
        this.tools.log(`${sim.name} stays booted for the next claim`);
      } else {
        this.xcrun('simctl', 'shutdown', sim.udid);
      }
    } else {
      // Apps can only be listed on a booted simulator; a shut-down one is wiped instead.
      this.tools.run('xcrun', ['simctl', 'shutdown', sim.udid]);
      this.xcrun('simctl', 'erase', sim.udid);
    }
    const freed = this.devlock('release', lock(sim.name));
    if (freed.status !== 0) throw new PoolError(`devlock release ${lock(sim.name)} failed: ${freed.stderr.trim()}`);
    this.tools.log(`released ${sim.name}`);
  }

  status(): string {
    const lines: string[] = [];
    for (const [kind, names] of Object.entries(pool) as [Kind, string[]][]) {
      for (const name of names) {
        const sim = this.find(name);
        const held = this.devlock('status', lock(name)).stdout.trim();
        lines.push(`${name} (${kind}) ${sim ? `${sim.udid} ${sim.state}` : 'not created yet'}`);
        lines.push(held ? held.replace(/^/gm, '  ') : '  free');
      }
    }
    return lines.join('\n');
  }

  /** Whether the released Apple TV simulator `name` stays booted: the Mac has memory to spare and
   * no other idle pool simulator is booted. */
  private keepBooted(name: string): boolean {
    if (!pool.tv.includes(name)) return false;
    const level = Number(this.tools.run('sysctl', ['-n', 'kern.memorystatus_level']).stdout.trim());
    if (!(level >= keepBootedAtLevel)) return false;
    const idle = this.simulators().filter(
      (sim) => sim.name !== name && sim.state === 'Booted' && !this.devlock('status', lock(sim.name)).stdout.trim(),
    );
    return idle.length === 0;
  }

  /** Holds `name`'s lock with this token. devlock's status shows a token's first 8 characters, so
   * a match there is confirmed by acquiring, which renews only the holder's own slot. */
  private mine(name: string, reason: string, ttl: number): boolean {
    const status = this.devlock('status', lock(name)).stdout;
    if (!status.includes(`(token ${this.token.slice(0, 8)}…`)) return false;
    return this.devlock('acquire', lock(name), reason, String(ttl)).status === 0;
  }

  private async ready(kind: Kind, name: string, renewal: boolean): Promise<string> {
    try {
      let sim = this.find(name);
      if (!sim) {
        const udid = this.xcrun('simctl', 'create', name, ...device[kind]).trim();
        this.tools.log(`created ${name} (${udid})`);
        sim = { name, udid, state: 'Shutdown' };
      }
      this.slim(sim, slimProfiles[kind]);
      this.xcrun('simctl', 'bootstatus', sim.udid, '-b');
      // A holder that never released (its session ended) left its apps behind.
      if (!renewal) this.clean(sim.udid);
      // Its own phone-remote ports for every launch (an erase forgets them, so each claim writes them).
      const writePorts = () =>
        this.xcrun('simctl', 'spawn', sim.udid, 'defaults', 'write', '-g', 'WBRemotePortBase', '-int', String(portBases[name]));
      writePorts();
      // A renewal keeps what its holder is running: the check would put Settings in front of it.
      const keysWork = !renewal && kind === 'tv' ? await this.takesKeyPresses(sim) : null;
      if (keysWork) this.tools.log(`${name} takes key presses`);
      if (keysWork === false) {
        this.tools.log(`${name} does not take key presses: rebooting it (docs/bugs/2026-11-15-sim-stops-taking-key-presses.md)`);
        this.xcrun('simctl', 'shutdown', sim.udid);
        this.slim({ ...sim, state: 'Shutdown' }, slimProfiles[kind]);
        this.xcrun('simctl', 'bootstatus', sim.udid, '-b');
        writePorts();
        this.tools.log(
          (await this.takesKeyPresses(sim))
            ? `${name} takes key presses again`
            : `${name} still does not take key presses after a reboot: \`mise run sim -- release ${name} --erase\` and claim again`,
        );
      }
      this.tools.log(`${renewal ? 'still yours' : 'claimed'}: ${name} (${sim.udid})`);
      return sim.udid;
    } catch (error) {
      if (!renewal) this.devlock('release', lock(name));
      throw error;
    }
  }

  /** Whether key presses reach the simulator: in Settings, Down or Up moves the focus, which
   * changes the screen, and an idle screen does not change. Null when nothing could check it (a
   * press that could not be sent, or a screen that cannot be read): only a press that is seen not to arrive counts as a
   * fault. Leaves Settings closed. */
  private async takesKeyPresses(sim: Simulator): Promise<boolean | null> {
    try {
      this.tools.run('xcrun', ['simctl', 'launch', sim.udid, settingsBundle]);
      let before = await this.settledScreen(sim.udid);
      if (before === null) {
        this.tools.log(`${sim.name}'s screen could not be read: key presses are not checked`);
        return null;
      }
      for (const key of [keyDown, keyUp]) {
        const pressed = this.tools.run(pressTool, [key, '--udid', sim.udid]);
        if (pressed.status !== 0) {
          this.tools.log(`${sim.name}: key presses cannot be sent and are not checked (${pressed.stderr.trim()})`);
          return null;
        }
        const after = await this.settledScreen(sim.udid);
        if (after !== null && after !== before) return true;
        before = after ?? before;
      }
      return false;
    } finally {
      this.tools.run('xcrun', ['simctl', 'terminate', sim.udid, settingsBundle]);
    }
  }

  /** The screen once two screenshots a second apart agree (an app launching or a focus moving is
   * still animating before), as a hash of the picture, or null when no screenshot can be taken.
   * Settings at rest gives the same picture every time (measured on tvOS 27.2, 2026-12-17). */
  private async settledScreen(udid: string): Promise<string | null> {
    let last: string | null = null;
    for (let read = 0; read < 8; read++) {
      const shot = this.screenshot(udid);
      if (shot === null) return null;
      if (shot === last) return last;
      last = shot;
      await this.tools.sleep(1000);
    }
    return last;
  }

  /** A hash of one `simctl io screenshot`, or null when it fails. */
  private screenshot(udid: string): string | null {
    const file = join(tmpdir(), `wb-pool-${udid}-${process.pid}.png`);
    try {
      if (this.tools.run('xcrun', ['simctl', 'io', udid, 'screenshot', file]).status !== 0) return null;
      return createHash('sha256').update(readFileSync(file)).digest('hex');
    } catch {
      return null;
    } finally {
      rmSync(file, { force: true });
    }
  }

  /** Makes a simulator slim with `profile`. A shut-down one gets the profile before it boots, so its
   * first boot already starts none of those services; a booted one is only checked, and slimmed
   * again (a reboot) if it drifted, as after an erase. Without simslim, or if slimming fails, the
   * simulator runs stock: the pool must not stop working over memory. */
  private slim(sim: Simulator, slimProfile: string): void {
    if (this.tools.run('simslim', ['--version']).status !== 0) {
      this.tools.log('simslim is not installed: the simulator runs stock (docs/testing.md#slim-simulators)');
      return;
    }
    const booted = sim.state === 'Booted';
    if (booted && this.tools.run('simslim', ['verify', sim.udid, '--profile', slimProfile]).status === 0) return;
    this.tools.log(`slimming ${sim.name}${booted ? ' (it reboots)' : ''}`);
    const args = ['on', sim.udid, '--profile', slimProfile, ...(booted ? [] : ['--preserve-boot-state'])];
    const result = this.tools.run('simslim', args);
    if (result.status !== 0) {
      this.tools.log(`simslim on failed, the simulator runs stock: ${(result.stderr || result.stdout).trim()}`);
    }
  }

  /** Removes what a task leaves on a booted simulator: its apps with their data, keychain items
   * and privacy grants. */
  private clean(udid: string): void {
    const listed = this.xcrun('simctl', 'listapps', udid);
    const apps = JSON.parse(this.run('plutil', ['-convert', 'json', '-o', '-', '-'], listed)) as Record<
      string,
      { ApplicationType?: string }
    >;
    for (const [bundle, app] of Object.entries(apps)) {
      if (app.ApplicationType !== 'User') continue;
      this.tools.run('xcrun', ['simctl', 'terminate', udid, bundle]);
      this.xcrun('simctl', 'uninstall', udid, bundle);
      this.tools.log(`uninstalled ${bundle}`);
    }
    this.xcrun('simctl', 'keychain', udid, 'reset');
    this.xcrun('simctl', 'privacy', udid, 'reset', 'all');
  }

  private findPoolSimulator(nameOrUdid: string): Simulator {
    const sim = this.simulators().find((sim) => sim.name === nameOrUdid || sim.udid === nameOrUdid);
    if (!sim) throw new PoolError(`${nameOrUdid} is not a pool simulator (mise run sim -- status)`);
    return sim;
  }

  private find(name: string): Simulator | undefined {
    return this.simulators().find((sim) => sim.name === name);
  }

  /** The pool's simulators that exist. */
  private simulators(): Simulator[] {
    const list = JSON.parse(this.xcrun('simctl', 'list', 'devices', '-j')) as {
      devices: Record<string, Simulator[]>;
    };
    const names = Object.values(pool).flat();
    const found = Object.values(list.devices)
      .flat()
      .filter((sim) => names.includes(sim.name));
    for (const name of names) {
      const count = found.filter((sim) => sim.name === name).length;
      if (count > 1) throw new PoolError(`${count} simulators are named ${name}; delete all but one`);
    }
    return found.map(({ name, udid, state }) => ({ name, udid, state }));
  }

  private devlock(...args: string[]): Result {
    return this.tools.run('devlock', args, { env: { DEVLOCK_TOKEN: this.token } });
  }

  private xcrun(...args: string[]): string {
    return this.run('xcrun', args);
  }

  private run(command: string, args: string[], input?: string): string {
    const result = this.tools.run(command, args, { input });
    if (result.status !== 0) {
      throw new PoolError(`${command} ${args.join(' ')} failed: ${(result.stderr || result.stdout).trim()}`);
    }
    return result.stdout;
  }
}

if (import.meta.main) {
  const [command, ...args] = process.argv.slice(2);
  const tools: Tools = {
    run: (cmd, cmdArgs, options) => {
      return resultOf(
        spawnSync(cmd, cmdArgs, {
          input: options?.input,
          encoding: 'utf8',
          env: { ...process.env, ...options?.env },
          maxBuffer: 64 * 1024 * 1024,
        }),
      );
    },
    log: (line) => console.error(line),
    sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
  };
  const usage = 'usage: mise run sim -- claim tv|ios "<reason>" [ttl_s] [--no-wait] | release <udid|name> [--erase] | status';
  try {
    // The pool's simulators are free or claimed only by their devlock locks; without devlock it
    // cannot tell, so it hands out nothing. Builds and UI tests take a simulator UDID directly.
    if (command && !Bun.which('devlock')) throw new PoolError(noDevlock);
    const token = process.env.DEVLOCK_TOKEN ?? '';
    if (command === 'status') {
      console.log(new Pool(token, tools).status());
    } else if (command === 'claim' || command === 'release') {
      if (!token) throw new PoolError('set DEVLOCK_TOKEN to a name for your task, e.g. DEVLOCK_TOKEN=agent-<task>');
      const flags = args.filter((arg) => arg.startsWith('--'));
      const [first, second, third] = args.filter((arg) => !arg.startsWith('--'));
      const pool = new Pool(token, tools);
      if (command === 'claim') {
        if ((first !== 'tv' && first !== 'ios') || !second) throw new PoolError(usage);
        const ttl = third ? Number(third) : undefined;
        console.log(await pool.claim(first, second, ttl, !flags.includes('--no-wait')));
      } else {
        if (!first) throw new PoolError(usage);
        pool.release(first, flags.includes('--erase'));
      }
    } else {
      throw new PoolError(usage);
    }
  } catch (error) {
    console.error(error instanceof PoolError ? error.message : error);
    process.exit(1);
  }
}
