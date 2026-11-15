// The gate must not start the phone e2e checks on a Mac whose load makes their timeouts fire, and
// must not hang for ever when the Mac never calms down (docs/bugs/2026-11-15-e2e-fails-under-heavy-load.md).
// These drive waitForQuiet() with a fake load and a fake clock.
//
//   mise run test:scripts

import { describe, expect, test } from 'bun:test';
import { quietLimit, waitForQuiet } from './wait-for-quiet.mts';

/** A Mac whose load follows `loads`, one value per look (the last one repeats). */
function fakeMac(loads: number[]) {
  let looks = 0;
  let slept = 0;
  const lines: string[] = [];
  return {
    tools: {
      load: () => loads[Math.min(looks++, loads.length - 1)]!,
      sleep: async (ms: number) => { slept += ms; },
      say: (line: string) => { lines.push(line); },
    },
    looks: () => looks,
    slept: () => slept,
    lines,
  };
}

const options = { limit: 20, pollMs: 15_000, maxWaitMs: 900_000 };

describe('waitForQuiet', () => {
  test('a quiet Mac costs no time: one look, no sleep', async () => {
    const mac = fakeMac([8.2]);
    const result = await waitForQuiet(options, mac.tools);
    expect(result).toEqual({ outcome: 'quiet', load: 8.2, waitedMs: 0 });
    expect(mac.slept()).toBe(0);
    expect(mac.looks()).toBe(1);
  });

  test('a busy Mac is polled every 15 s and the e2e starts at the first look under the limit', async () => {
    const mac = fakeMac([93, 47.5, 31, 19.9, 5]);
    const result = await waitForQuiet(options, mac.tools);
    expect(result).toEqual({ outcome: 'quiet', load: 19.9, waitedMs: 45_000 });
    expect(mac.looks()).toBe(4);
  });

  test('a load equal to the limit is not quiet: the limit itself is the first load that is too busy',async () => {
    const mac = fakeMac([20, 20, 19.99]);
    const result = await waitForQuiet(options, mac.tools);
    expect(result.waitedMs).toBe(30_000);
  });

  test('a Mac that never calms down ends the wait at the maximum, so the gate cannot hang', async () => {
    const mac = fakeMac([106]);
    const result = await waitForQuiet(options, mac.tools);
    expect(result).toEqual({ outcome: 'timeout', load: 106, waitedMs: 900_000 });
    expect(mac.looks()).toBe(61);
    expect(mac.slept()).toBe(900_000);
  });

  test('the last sleep is cut short so the wait never overshoots the maximum', async () => {
    const mac = fakeMac([50]);
    const result = await waitForQuiet({ limit: 20, pollMs: 15_000, maxWaitMs: 40_000 }, mac.tools);
    expect(result.waitedMs).toBe(40_000);
    expect(mac.slept()).toBe(40_000);
  });

  test('every poll prints the load and the wait, so the gate log shows what the e2e ran under', async () => {
    const mac = fakeMac([93, 12]);
    await waitForQuiet(options, mac.tools);
    expect(mac.lines).toEqual([
      'load 93.0, waiting for under 20 (waited 0 s of 900 s)',
      'load 12.0 is under 20 after 15 s',
    ]);
  });

  test('a timeout is reported as a WARNING line', async () => {
    const mac = fakeMac([77]);
    await waitForQuiet({ limit: 20, pollMs: 15_000, maxWaitMs: 15_000 }, mac.tools);
    expect(mac.lines.at(-1)).toBe('WARNING: load 77.0 is still not under 20 after 15 s');
  });
});

describe('quietLimit', () => {
  test('is two runnable threads per logical core: 20 on the 10-core Mac', () => {
    expect(quietLimit(10)).toBe(20);
    expect(quietLimit(8)).toBe(16);
  });
});
