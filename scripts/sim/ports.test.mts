// Two simulators running the app at once must listen on different ports, or one's test reaches the
// other's app (2026-11-10: an app left running in one pool simulator broke another agent's
// e2e-secure in the other). These hold the ranges apart.
//
//   mise run test:scripts

import { describe, expect, test } from 'bun:test';
import { portBases } from './pool.mts';
import { derivedBase, portArgs, simulatorPortBase } from './ports.mts';

describe('phone-remote ports per simulator', () => {
  test('a pool simulator has its fixed range, whatever its UDID', () => {
    expect(simulatorPortBase('11111111-1111-4111-8111-111111111111', 'WB-Pool-tv1')).toBe(portBases['WB-Pool-tv1']);
    expect(simulatorPortBase('22222222-2222-4222-8222-222222222222', 'WB-Pool-tv2')).toBe(portBases['WB-Pool-tv2']);
  });

  test('another simulator gets a range of its own from its UDID, apart from the pool and the TV default', () => {
    const pool = Object.values(portBases);
    for (let i = 0; i < 500; i++) {
      const udid = crypto.randomUUID().toUpperCase();
      const base = simulatorPortBase(udid, 'Some-Task-Simulator');
      expect(base).toBe(derivedBase(udid));
      expect(base % 10).toBe(0);
      expect(base).toBeGreaterThanOrEqual(48000);
      expect(base + 2).toBeLessThanOrEqual(48992);
      for (const taken of [47801, ...pool]) expect(Math.abs(base - taken)).toBeGreaterThan(2);
    }
    // The same UDID, written either way, always gets the same range.
    expect(derivedBase('abcd-1234')).toBe(derivedBase('ABCD-1234'));
  });

  // The name is given, so the test asks no simulator service: on a fresh CI runner `simctl list`
  // took over the test's 5 s, or failed (2026-12-04, the first runs on GitHub).
  test('the launch argument names the base the app reads (RemotePorts.key)', () => {
    const args = portArgs('00000000-0000-0000-0000-000000000000', 'Some-Task-Simulator');
    expect(args[0]).toBe('-WBRemotePortBase');
    expect(Number(args[1])).toBeGreaterThan(1024);
  });
});
