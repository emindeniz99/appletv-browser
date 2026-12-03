// The gate must not report a check that failed because the Mac got busy during the run as the
// branch's failure, and must not excuse a failure on a quiet Mac as the load's
// (docs/bugs/2026-11-21-e2e-load-rises-during-run.md). These drive watchLoad() with a fake load,
// clock and command, then run the script itself around real commands.
//
//   mise run test:scripts

import { describe, expect, test } from 'bun:test';
import { spawnSync } from 'node:child_process';
import { report, verdict, watchLoad } from './watch-load.mts';

/** A Mac whose load follows `loads`, one value per look (the last one repeats), running a command
 *  that ends with `status` during the sleep number `endsInSleep` (1 = the first). */
function fakeRun(loads: number[], endsInSleep: number, status: number) {
  let looks = 0;
  let sleeps = 0;
  let clock = 0;
  let finish: (status: number) => void = () => {};
  return {
    tools: {
      load: () => loads[Math.min(looks++, loads.length - 1)]!,
      now: () => clock,
      sleep: async (ms: number) => {
        clock += ms;
        if (++sleeps === endsInSleep) finish(status);
      },
      run: () => new Promise<number>((resolve) => { finish = resolve; }),
    },
    looks: () => looks,
  };
}

const limit = 20;

describe('watchLoad', () => {
  test('looks before the command, every poll while it runs, and once after it ends', async () => {
    const mac = fakeRun([12, 14, 15, 13], 3, 0);
    const w = await watchLoad(5_000, mac.tools);
    expect(mac.looks()).toBe(4);
    expect(w).toEqual({ status: 0, start: 12, highest: 15, highestAtMs: 10_000, end: 13, ms: 15_000 });
  });

  test('the 2026-11-21 run: started at 19.99, a build began beside it, one check failed', async () => {
    const mac = fakeRun([19.99, 61, 247, 180, 120.5], 4, 1);
    const w = await watchLoad(5_000, mac.tools);
    expect(verdict(w, limit)).toBe('failed-busy');
    expect(w.highest).toBe(247);
    expect(report(w, limit)).toEqual([
      'the load reached 247.00 during the checks, 10 s in (limit 20): 19.99 at the start, 120.50 at the end (20 s)',
    ]);
  });
});

describe('verdict', () => {
  const run = (status: number, loads: number[]) => watchLoad(5_000, fakeRun(loads, loads.length - 1, status).tools);

  test('a failure with the load under the limit at every look is the branch\'s', async () => {
    expect(verdict(await run(1, [19.7, 15, 10.4]), limit)).toBe('failed');
  });

  test('the limit itself is busy, as wait-for-quiet.mts counts it', async () => {
    expect(verdict(await run(1, [12, 20, 12]), limit)).toBe('failed-busy');
    expect(verdict(await run(1, [12, 19.99, 12]), limit)).toBe('failed');
  });

  test('a run that started busy (the wait ran out) is busy even when the load fell', async () => {
    expect(verdict(await run(1, [95, 15, 10]), limit)).toBe('failed-busy');
  });

  test('the look after the command ends counts: the one-minute average lags a burst', async () => {
    expect(verdict(await run(1, [10, 12, 31]), limit)).toBe('failed-busy');
  });

  test('a pass on a busy Mac is a pass, and says the Mac was busy', async () => {
    const w = await run(0, [15, 90, 40]);
    expect(verdict(w, limit)).toBe('passed');
    expect(report(w, limit)[1]).toStartWith('passed on a busy Mac');
    // Only a check that rests on a fixed wait can pass by mistake there; each says so on its line.
    expect(report(w, limit)[1]).toContain('"a fixed wait"');
  });

  test('a quiet run says so in one line', async () => {
    expect(report(await run(0, [8, 11.25, 9]), limit)).toEqual([
      'under 20 throughout the checks: 8.00 at the start, 11.25 at most, 9.00 at the end (10 s)',
    ]);
  });
});

describe('watch-load.mts', () => {
  const script = new URL('./watch-load.mts', import.meta.url).pathname;
  const cli = (max: string, ...args: string[]) =>
    spawnSync(process.execPath, [script, ...args], { encoding: 'utf8', env: { ...process.env, WB_GATE_LOAD_MAX: max } });

  test('passes the command\'s output through and ends with its [load] line', () => {
    const r = cli('1000000', '--', 'sh', '-c', 'echo "62/62 checks passed"');
    expect(r.status).toBe(0);
    expect(r.stdout).toMatch(/^62\/62 checks passed\n\[load\] under 1000000 throughout the checks: /);
  });

  test('a failure on a quiet Mac exits 1, whatever the command\'s own status', () => {
    expect(cli('1000000', '--', 'sh', '-c', 'exit 4').status).toBe(1);
  });

  test('a failure on a busy Mac exits 3 (a limit of 0 makes every look busy)', () => {
    const r = cli('0', '--', 'sh', '-c', 'exit 1');
    expect(r.status).toBe(3);
    expect(r.stdout).toContain('[load] the load reached');
  });

  test('without a command it is a usage error, not a pass', () => {
    expect(cli('20').status).toBe(2);
    expect(cli('20', '--').status).toBe(2);
  });
});
