// The pool is only worth having if two agents can never end up in one simulator, and a simulator
// handed out carries nothing of the task before. These tests run the real devlock (in a scratch
// lock folder) against a fake simctl, so the lock logic is the one agents use, including how a
// token is recognised in devlock's status (it shows only the first 8 characters).
//
//   mise run test:scripts

import { afterEach, beforeEach, describe, expect, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pool, Pool, PoolError, portBases, resultOf, slimProfiles, type Result, type Tools } from './pool.mts';

const slimProfile = slimProfiles.tv;

const hasDevlock = spawnSync('devlock', ['status'], { encoding: 'utf8' }).status === 0;
if (!hasDevlock) console.warn('pool.test: devlock is not installed (as on CI), so the tests that run it are skipped');

/** Every devlock call is a new Python process: 0.2 to 0.6 s each at a load average of 60, and the
 * first test below makes about 50 of them (27 s for the file then). Bun's 5 s default failed it
 * whenever the Mac was busy. */
const devlockTimeout = 120_000;
const devlockTest = (name: string, fn: () => void | Promise<unknown>) => test(name, fn, devlockTimeout);

/** How many times a fake Mac's sleep may be called before the test fails: the most a test here
 * sleeps is a few dozen times. The sleep returns at once, so a claim that waits for a simulator
 * which never frees would otherwise spin without end and never reach the test's timeout. */
const sleepBudget = 200;

type FakeSim = {
  name: string; udid: string; state: string; apps: string[]; slim: boolean;
  /** Takes no `axe key` presses until it is shut down (the bug), while the screen still reads. */
  deaf: boolean;
  /** Which row of Settings has the focus, which the screen shows once Settings is in front. */
  focus: number;
  /** `simctl io screenshot` fails for it. */
  blind?: boolean;
};

/** simctl as far as the pool uses it: a device list, create, boot, the installed apps; and simslim:
 * `on` makes a simulator slim, `verify` says whether it is, an erase makes it stock again. */
function fakeMac(lockDir: string, memoryLevel = 30, simslimInstalled = true, axeInstalled = true) {
  const sims: FakeSim[] = [];
  const calls: string[] = [];
  const logs: string[] = [];
  let slept = 0;
  const ok = (stdout = ''): Result => ({ status: 0, stdout, stderr: '' });
  const byUdid = (udid: string) => sims.find((sim) => sim.udid === udid)!;
  const tools: Tools = {
    run: (command, args, options) => {
      if (command === 'devlock') {
        return resultOf(
          spawnSync('devlock', args, {
            encoding: 'utf8',
            env: { ...process.env, ...options?.env, DEVLOCK_DIR: lockDir },
          }),
        );
      }
      if (command === 'plutil') return ok(options?.input); // the fake lists apps as JSON already
      if (command === 'sysctl') return ok(`${memoryLevel}\n`); // kern.memorystatus_level
      if (command === 'simslim') {
        calls.push(`simslim ${args.join(' ')}`);
        if (!simslimInstalled) return { status: 127, stdout: '', stderr: 'simslim: command not found' };
        const [slimVerb, udid] = args;
        if (slimVerb === 'verify') return byUdid(udid).slim ? ok() : { status: 1, stdout: 'drift', stderr: '' };
        if (slimVerb === 'on') byUdid(udid).slim = true;
        return ok();
      }
      if (command === 'axe') {
        calls.push(`axe ${args.join(' ')}`);
        if (!axeInstalled) return { status: 127, stdout: '', stderr: 'axe: command not found' };
        const udid = args[args.indexOf('--udid') + 1];
        const target = sims.find((sim) => sim.udid === udid);
        if (args[0] === 'key' && target && !target.deaf) target.focus += args[1] === '81' ? 1 : -1; // Down, Up
        // axe 2.2 reads no Apple TV screen (docs/bugs/2026-12-16-axe-refuses-tvos-screenshots.md).
        if (args[0] === 'describe-ui' || args[0] === 'screenshot') {
          return { status: 1, stdout: '', stderr: 'Error: This simulator has no built-in touch display, as on Apple TV.' };
        }
        return ok();
      }
      const [, verb, ...rest] = args;
      calls.push(`${verb} ${rest.join(' ')}`);
      switch (verb) {
        case 'list':
          return ok(JSON.stringify({ devices: { runtime: sims } }));
        case 'create': {
          const udid = `UDID-${rest[0]}`;
          sims.push({ name: rest[0], udid, state: 'Shutdown', apps: [], slim: false, deaf: false, focus: 0 });
          return ok(`${udid}\n`);
        }
        case 'bootstatus':
          byUdid(rest[0]).state = 'Booted';
          return ok();
        case 'shutdown':
          byUdid(rest[0]).state = 'Shutdown';
          byUdid(rest[0]).deaf = false; // a reboot cures it
          return ok();
        case 'erase':
          byUdid(rest[0]).apps = [];
          byUdid(rest[0]).slim = false;
          return ok();
        case 'listapps': {
          const apps = byUdid(rest[0]).apps.map((app) => [app, { ApplicationType: 'User' }]);
          return ok(JSON.stringify(Object.fromEntries([...apps, ['com.apple.TVSettings', { ApplicationType: 'System' }]])));
        }
        case 'io': {
          // `simctl io <udid> screenshot <file>`: the focus shows on screen; an idle screen does not change.
          const [udid, , file] = rest;
          if (byUdid(udid).blind) return { status: 1, stdout: '', stderr: 'no screenshot' };
          writeFileSync(file, `Settings, focus on row ${byUdid(udid).focus}`);
          return ok();
        }
        case 'uninstall':
          byUdid(rest[0]).apps = byUdid(rest[0]).apps.filter((app) => app !== rest[1]);
          return ok();
        default:
          return ok(); // terminate, keychain reset, privacy reset
      }
    },
    log: (line) => { logs.push(line); },
    sleep: async () => {
      if (++slept > sleepBudget) {
        throw new Error(`the fake Mac slept ${sleepBudget} times: something waits for a state that never comes`);
      }
    },
  };
  const sim = (name: string) => sims.find((sim) => sim.name === name)!;
  return { sims, sim, calls, logs, tools };
}

describe.skipIf(!hasDevlock)('simulator pool', () => {
  let lockDir = '';
  beforeEach(() => {
    lockDir = mkdtempSync(join(tmpdir(), 'wb-pool-'));
  });
  afterEach(() => rmSync(lockDir, { recursive: true, force: true }));

  devlockTest('each task gets its own simulator, and one task more than the pool holds is told none is free instead of sharing one', async () => {
    const mac = fakeMac(lockDir);
    const claimed: string[] = [];
    for (const [i] of pool.tv.entries()) claimed.push(await new Pool(`agent-task-${i}`, mac.tools).claim('tv', `task ${i}`));
    expect(new Set(claimed).size).toBe(pool.tv.length);
    await expect(new Pool('one-task-too-many', mac.tools).claim('tv', 'extra', undefined, false)).rejects.toThrow(PoolError);
  });

  test('every pool simulator has a port range of its own', () => {
    const names = [...pool.tv, ...pool.ios];
    expect(names.every((name) => portBases[name] !== undefined)).toBe(true);
    const bases = names.map((name) => portBases[name]!);
    // Each range is three ports (n to n + 2), so bases closer than 3 apart would share one.
    const sorted = [...bases].sort((a, b) => a - b);
    expect(sorted.every((base, i) => i === 0 || base - sorted[i - 1]! >= 3)).toBe(true);
  });

  // Slim simulators: half the memory per Apple TV, so more agents fit on the Mac. A claim must never
  // hand out a stock one when simslim is there, never reboot one that is already slim, and never
  // fail because simslim is missing.
  devlockTest('a new Apple TV simulator is slimmed before its first boot', async () => {
    const mac = fakeMac(lockDir);
    const udid = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    const slimmed = mac.calls.indexOf(`simslim on ${udid} --profile ${slimProfile} --preserve-boot-state`);
    expect(slimmed).toBeGreaterThanOrEqual(0);
    expect(slimmed).toBeLessThan(mac.calls.indexOf(`bootstatus ${udid} -b`));
  });

  devlockTest('a booted simulator that is already slim is only checked, not rebooted', async () => {
    const mac = fakeMac(lockDir, 80); // memory to spare: a released simulator stays booted
    const first = new Pool('first-agent-task', mac.tools);
    const udid = await first.claim('tv', 'one');
    first.release(udid);
    mac.calls.length = 0;
    expect(await new Pool('second-agent-task', mac.tools).claim('tv', 'two')).toBe(udid);
    expect(mac.calls).toContain(`simslim verify ${udid} --profile ${slimProfile}`);
    expect(mac.calls.some((call) => call.startsWith('simslim on'))).toBe(false);
  });

  devlockTest('a booted simulator that drifted back to stock is slimmed again', async () => {
    const mac = fakeMac(lockDir, 80);
    const first = new Pool('first-agent-task', mac.tools);
    const udid = await first.claim('tv', 'one');
    first.release(udid);
    mac.sim('WB-Pool-tv1').slim = false; // as after "Erase All Content and Settings"
    mac.calls.length = 0;
    await new Pool('second-agent-task', mac.tools).claim('tv', 'two');
    expect(mac.calls).toContain(`simslim on ${udid} --profile ${slimProfile}`);
    expect(mac.sim('WB-Pool-tv1').slim).toBe(true);
  });

  devlockTest('without simslim a claim still hands out a working stock simulator', async () => {
    const mac = fakeMac(lockDir, 30, false);
    const udid = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    expect(mac.sim('WB-Pool-tv1')).toMatchObject({ udid, state: 'Booted', slim: false });
    expect(mac.calls.some((call) => call.startsWith('simslim on'))).toBe(false);
  });

  devlockTest('the iPhone simulator is slimmed with its own profile, which keeps Safari working', async () => {
    const mac = fakeMac(lockDir);
    const udid = await new Pool('first-agent-task', mac.tools).claim('ios', 'phone');
    expect(mac.calls).toContain(`simslim on ${udid} --profile ${slimProfiles.ios} --preserve-boot-state`);
    expect(mac.calls.some((call) => call.includes(slimProfiles.tv))).toBe(false);
  });

  devlockTest('claiming again with the same token returns the same simulator, so one task never holds two', async () => {
    const mac = fakeMac(lockDir);
    const first = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    const second = await new Pool('second-agent-task', mac.tools).claim('tv', 'two');
    new Pool('first-agent-task', mac.tools).release(first);
    // The first simulator is free now, and comes first in the pool: the second task still gets its own.
    expect(await new Pool('second-agent-task', mac.tools).claim('tv', 'two, later')).toBe(second);
  });

  devlockTest('tokens that share their first 8 characters still get different simulators', async () => {
    const mac = fakeMac(lockDir);
    const first = await new Pool('agent-task-1', mac.tools).claim('tv', 'one');
    expect(await new Pool('agent-task-2', mac.tools).claim('tv', 'two')).not.toBe(first);
  });

  devlockTest("release refuses another task's simulator and leaves its app installed", async () => {
    const mac = fakeMac(lockDir);
    const udid = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    mac.sims[0].apps.push('org.example.tv');
    expect(() => new Pool('second-agent-task', mac.tools).release(udid)).toThrow(/not claimed with your DEVLOCK_TOKEN/);
    expect(mac.sims[0]).toMatchObject({ state: 'Booted', apps: ['org.example.tv'] });
  });

  devlockTest('release removes the apps and shuts the simulator down, and the next task gets it clean', async () => {
    const mac = fakeMac(lockDir);
    const udid = await new Pool('first-agent-task', mac.tools).claim('ios', 'one');
    mac.sims[0].apps.push('org.example.tv');
    new Pool('first-agent-task', mac.tools).release(udid);
    expect(mac.sims[0]).toMatchObject({ state: 'Shutdown', apps: [] });
    expect(mac.calls).toContain(`keychain ${udid} reset`);
    expect(await new Pool('second-agent-task', mac.tools).claim('ios', 'two')).toBe(udid);
  });

  devlockTest('a claim cleans a simulator whose last holder never released it', async () => {
    const mac = fakeMac(lockDir);
    await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    mac.sims[0].apps.push('org.example.tv');
    // The holder's session ended: its slot is gone once devlock clears it (forced here).
    spawnSync('devlock', ['release', 'sim-WB-Pool-tv1', '--force'], { env: { ...process.env, DEVLOCK_DIR: lockDir } });
    await new Pool('second-agent-task', mac.tools).claim('tv', 'two');
    expect(mac.sims[0].apps).toEqual([]);
  });

  devlockTest('with memory to spare, one released Apple TV simulator stays booted, and the next claim takes that one', async () => {
    const mac = fakeMac(lockDir, 60);
    const first = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    const second = await new Pool('second-agent-task', mac.tools).claim('tv', 'two');
    new Pool('second-agent-task', mac.tools).release(second);
    expect(mac.sim('WB-Pool-tv2').state).toBe('Booted');
    // Never two idle ones: the second release shuts its simulator down.
    new Pool('first-agent-task', mac.tools).release(first);
    expect(mac.sim('WB-Pool-tv1').state).toBe('Shutdown');
    expect(await new Pool('third-agent-task', mac.tools).claim('tv', 'three')).toBe(second);
  });

  devlockTest('with less than half the memory available, a released simulator is shut down', async () => {
    const mac = fakeMac(lockDir, 49);
    const udid = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    new Pool('first-agent-task', mac.tools).release(udid);
    expect(mac.sim('WB-Pool-tv1').state).toBe('Shutdown');
  });

  // A simulator that swallows `axe key` presses made a whole round of checks report a stuck ring as
  // an app bug. The claim must notice that before handing it out, reboot it, and say so; and it must
  // not reboot one that works, or touch the app of a holder who claims again.
  devlockTest('a simulator that takes no key presses is rebooted, slimmed again, and the claim says so', async () => {
    const mac = fakeMac(lockDir, 80);
    const first = new Pool('first-agent-task', mac.tools);
    const udid = await first.claim('tv', 'one');
    first.release(udid); // stays booted for the next claim
    mac.sim('WB-Pool-tv1').deaf = true;
    mac.calls.length = 0;
    mac.logs.length = 0;
    expect(await new Pool('second-agent-task', mac.tools).claim('tv', 'two')).toBe(udid);
    expect(mac.logs.some((line) => /does not take key presses: rebooting/.test(line))).toBe(true);
    expect(mac.logs.some((line) => /takes key presses again/.test(line))).toBe(true);
    const shutdown = mac.calls.indexOf(`shutdown ${udid}`);
    const slimmed = mac.calls.indexOf(`simslim on ${udid} --profile ${slimProfile} --preserve-boot-state`);
    const booted = mac.calls.indexOf(`bootstatus ${udid} -b`, shutdown);
    expect(shutdown).toBeGreaterThanOrEqual(0);
    expect(slimmed).toBeGreaterThan(shutdown);
    expect(booted).toBeGreaterThan(slimmed);
    expect(mac.sim('WB-Pool-tv1')).toMatchObject({ state: 'Booted', deaf: false });
    expect(mac.calls).toContain(`terminate ${udid} com.apple.TVSettings`);
  });

  devlockTest('a simulator that still takes no key presses after the reboot is handed out with a warning, not refused', async () => {
    const mac = fakeMac(lockDir);
    // Deaf at every boot: a reboot does not cure this one.
    const run = mac.tools.run;
    mac.tools.run = (command, args, options) => {
      const result = run(command, args, options);
      if (args[1] === 'bootstatus') mac.sim('WB-Pool-tv1').deaf = true;
      return result;
    };
    const udid = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    expect(mac.sim('WB-Pool-tv1')).toMatchObject({ udid, state: 'Booted' });
    expect(mac.logs.some((line) => /still does not take key presses after a reboot/.test(line))).toBe(true);
  });

  devlockTest('a simulator that takes key presses is not rebooted', async () => {
    const mac = fakeMac(lockDir);
    const udid = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    expect(mac.calls).toContain(`axe key 81 --udid ${udid}`);
    expect(mac.calls.some((call) => call.startsWith('shutdown'))).toBe(false);
    expect(mac.logs.filter((line) => /key presses/.test(line))).toEqual([`WB-Pool-tv1 takes key presses`]);
  });

  // axe 2.2 refused to read an Apple TV's screen, and the check then handed out every simulator
  // unchecked while saying it took key presses (docs/bugs/2026-12-16-axe-refuses-tvos-screenshots.md).
  devlockTest('the check reads the screen through simctl, so it still finds a simulator that takes no key presses', async () => {
    const mac = fakeMac(lockDir);
    const udid = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    expect(mac.calls.some((call) => call.startsWith(`io ${udid} screenshot`))).toBe(true);
    expect(mac.calls.some((call) => call.includes('describe-ui'))).toBe(false);
  });

  devlockTest('a screen that cannot be read is said to be unchecked, never to take key presses', async () => {
    const mac = fakeMac(lockDir);
    const run = mac.tools.run;
    mac.tools.run = (command, args, options) => {
      const result = run(command, args, options);
      if (args[1] === 'bootstatus') mac.sim('WB-Pool-tv1').blind = true;
      return result;
    };
    await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    expect(mac.logs.filter((line) => /key presses/.test(line))).toEqual([
      `WB-Pool-tv1's screen could not be read: key presses are not checked`]);
    expect(mac.calls.some((call) => call.startsWith('shutdown'))).toBe(false);
  });

  devlockTest('a holder who claims again keeps its app: no key check, no Settings in front of it', async () => {
    const mac = fakeMac(lockDir);
    await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    mac.calls.length = 0;
    await new Pool('first-agent-task', mac.tools).claim('tv', 'one, again');
    expect(mac.calls.some((call) => call.startsWith('axe') || call.startsWith('io ') || call.includes('com.apple.TVSettings'))).toBe(false);
  });

  devlockTest('the iPhone simulator has no key check, and a Mac without axe still gets its simulator', async () => {
    const ios = fakeMac(lockDir);
    await new Pool('first-agent-task', ios.tools).claim('ios', 'phone');
    expect(ios.calls.some((call) => call.startsWith('axe'))).toBe(false);
    const bare = fakeMac(lockDir, 30, true, false);
    const udid = await new Pool('second-agent-task', bare.tools).claim('tv', 'one');
    expect(bare.sim('WB-Pool-tv1')).toMatchObject({ udid, state: 'Booted' });
    expect(bare.logs.some((line) => /axe is not installed/.test(line))).toBe(true);
    expect(bare.calls.some((call) => call.startsWith('shutdown'))).toBe(false);
  });

  devlockTest('each pool simulator gets its own phone-remote ports at every claim, so two apps never share them', async () => {
    const mac = fakeMac(lockDir);
    const first = await new Pool('first-agent-task', mac.tools).claim('tv', 'one');
    const second = await new Pool('second-agent-task', mac.tools).claim('tv', 'two');
    expect(mac.calls).toContain(`spawn ${first} defaults write -g WBRemotePortBase -int 47811`);
    expect(mac.calls).toContain(`spawn ${second} defaults write -g WBRemotePortBase -int 47821`);
    expect(Object.keys(portBases).sort()).toEqual(Object.values(pool).flat().sort());
    // Three ports each: the ranges must not overlap, nor reach the default range of a TV.
    const ranges = Object.values(portBases).map((base) => [base, base + 2]).sort((a, b) => a[0] - b[0]);
    for (let i = 1; i < ranges.length; i++) expect(ranges[i][0]).toBeGreaterThan(ranges[i - 1][1]);
    expect(ranges[0][0]).toBeGreaterThan(47803);
  });

  devlockTest('an iPhone simulator is always shut down on release', async () => {
    const mac = fakeMac(lockDir, 90);
    const udid = await new Pool('first-agent-task', mac.tools).claim('ios', 'one');
    new Pool('first-agent-task', mac.tools).release(udid);
    expect(mac.sim('WB-Pool-ios1').state).toBe('Shutdown');
  });
});

// A devlock that is killed has no exit status. Read as 1 ("held by another task"), it made a claim
// wait for a free simulator forever: bun kills every child a timed-out test starts, so after one
// timeout under load, the test spun on killed devlocks until it was killed by hand. A claim must
// fail instead and say why. Needs no devlock: the killed command is a real one.
test('a claim whose devlock is killed fails and says so, instead of waiting for a free simulator', async () => {
  let slept = 0;
  const tools: Tools = {
    run: (command) => {
      if (command === 'devlock') return resultOf(spawnSync('sleep', ['5'], { encoding: 'utf8', timeout: 1 }));
      return { status: 0, stdout: JSON.stringify({ devices: {} }), stderr: '' }; // simctl list: none created yet
    },
    log: () => {},
    sleep: async () => {
      if (++slept > sleepBudget) throw new Error('the claim kept waiting');
    },
  };
  await expect(new Pool('agent-task', tools).claim('tv', 'one')).rejects.toThrow(/devlock acquire .* failed: killed by SIGTERM/);
  expect(slept).toBe(0);
});

// Without devlock nothing can say which pool simulator is free, so handing one out could put two
// runs in one simulator. A contributor's machine has no devlock: the pool must refuse every
// command and say what to do instead, not fail on a missing binary or report everything free.
describe('simulator pool without devlock', () => {
  for (const args of [['claim', 'tv', 'a task'], ['release', 'WB-Pool-tv1'], ['status']]) {
    test(`${args[0]} fails and names the UDID route`, () => {
      const r = spawnSync(process.execPath, [new URL('./pool.mts', import.meta.url).pathname, ...args], {
        encoding: 'utf8',
        env: { PATH: '/usr/bin:/bin', HOME: process.env.HOME ?? '', DEVLOCK_TOKEN: 'agent-test' },
      });
      expect(r.status).toBe(1);
      expect(r.stderr).toContain('needs devlock');
      expect(r.stderr).toContain('mise run build:sim -- <udid>');
      expect(r.stderr).toContain('mise run ui:only -- --sim <udid>');
      expect(r.stdout).toBe('');
    });
  }
});
